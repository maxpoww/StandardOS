# base/diary-test — Golem's diary (./diary.nix), on its own two programs:
# what a line is made of, that anything may be SAID in one and nothing in it
# is ever run, and how it reads back.
#
#   nix build .#checks.x86_64-linux.diary
{ pkgs, lib }:

let
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };
  d = import ./diary-commands.nix { inherit pkgs lib golemSay; };
in
pkgs.runCommand "golem-diary-check" { nativeBuildInputs = [ d.write d.read pkgs.jq pkgs.coreutils pkgs.gnugrep pkgs.util-linux ]; }
  ''
    pass=0; fail=0
    ok()  { echo "ok   $*"; pass=$((pass + 1)); }
    bad() { echo "FAIL $*"; fail=$((fail + 1)); }
    is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
    export GOLEM_DIARY_DIR=$PWD/diary GOLEM_DIARY_LOCK=$PWD/diary.lock HOME=$PWD LANG=C
    f=diary/diary.jsonl
    last() { tail -n 1 $f | jq -c "$1"; }

    # ── a line ─────────────────────────────────────────────────────────────
    before=$(date +%s)
    golem-diary "Installed {0}" Steam -- job=apps who=you undo=app-remove:steam && rc=0 || rc=$?
    is "a line is written, and the caller goes on" "$rc $(wc -l < $f)" "0 1"
    is "…what it says, its value, whose job, who asked, how to undo it" \
      "$(last '[.v, .job, .who, .ok, .what, .values, .undo]')" \
      '[1,"apps","you",true,"Installed {0}",["Steam"],{"kind":"app-remove","name":"steam"}]'
    is "…and when" "$(last '.at >= '"$before"' and .at <= '"$(date +%s)")" true
    is "nothing is there that was not said (no why)" "$(last 'has("why")')" false
    golem-diary "The update could not be made" -- job=update ok=no why="It tries again tomorrow"
    is "a thing that did not work is a line too, with its why" "$(last '[.ok, .why, .who, .values, has("undo")]')" '[false,"It tries again tomorrow","golem",[],false]'
    is "the diary only grows" "$(wc -l < $f)" 2

    # ── the closed lists ───────────────────────────────────────────────────
    golem-diary "x" -- job=launch-missiles who=root undo=run:reboot
    is "a job, a who and an undo that are not on their lists are written as the plainest" "$(last '[.job, .who, has("undo")]')" '["other","golem",false]'
    for name in "steam; reboot" '$(reboot)' "../../etc/passwd" "" "-rf" "a b"; do
      golem-diary "x" -- undo=app-remove:"$name"
      is "an undo whose name [$name] is no package's name is no undo" "$(last 'has("undo")')" false
    done
    golem-diary "x" -- undo=go-back:whatever
    is "an undo that takes no name keeps none" "$(last '.undo')" '{"kind":"go-back"}'

    # ── anything may be SAID; nothing in a line is run ─────────────────────
    nl=$'\n'
    golem-diary 'He said "hi" \ $(touch planted) `touch planted`' "two''${nl}lines" '-rf' '{0}' '"; rm -rf /' -- job=apps
    is "quotes, a line break, a value that starts with a dash: one line, read back as said" \
      "$(wc -l < $f) $(last '[.what, .values]')" \
      "$(( 2 + 1 + 6 + 1 + 1 )) [\"He said \\\"hi\\\" \\\\ \$(touch planted) \`touch planted\`\",[\"two\\nlines\",\"-rf\",\"{0}\",\"\\\"; rm -rf /\"]]"
    [ ! -e planted ] && ok "…and nothing of it was run" || bad "a line was run"
    is "every line of the file is one JSON object" "$(jq -c 'type' $f | sort -u)" '"object"'
    golem-diary && rc=0 || rc=$?
    is "nothing to say is a usage error, and no line" "$rc $(wc -l < $f)" "2 11"

    # ── it reads back, newest last, in the owner's language ────────────────
    said=$(diary 3)
    is "diary N: the last N" "$(grep -c '^20[0-9][0-9]-' <<< "$said")" 3
    said=$(diary all)
    is "diary all: every line, each with its day, who and what" "$(grep -c '^20[0-9][0-9]-' <<< "$said")" 11
    grep -q 'You    Installed Steam' <<< "$said" && ok "a value fills its hole; you is said" || bad "no 'You    Installed Steam' in: $(head -3 <<< "$said")"
    grep -q 'It tries again tomorrow' <<< "$said" && ok "the why is under its line" || bad "no why line"
    grep -q 'The update could not be made ✗' <<< "$said" && ok "what did not work is marked" || bad "no mark"
    said=$(LANG=es_AR.UTF-8 diary all)
    grep -q 'Tú    \|Vos    \|Tú  ' <<< "$said" && ok "in Spanish, you is said in Spanish" || bad "no Spanish you in: $(head -2 <<< "$said")"
    echo 'not json' >> $f; echo '{"what": 5}' >> $f; echo '[1,2]' >> $f
    said=$(diary all) && rc=0 || rc=$?
    is "a line that is not an entry is passed over" "$rc $(grep -c '^20[0-9][0-9]-' <<< "$said")" "0 11"
    diary soon 2> /dev/null && rc=0 || rc=$?
    is "diary with a word that is no number" "$rc" 2

    # ── it grows into one older file, never without end ────────────────────
    head -c $(( 4 * 1024 * 1024 + 10 )) /dev/zero | tr '\0' 'x' >> $f
    golem-diary "After the turn"
    is "past 4 MB the file becomes the older one, and a new one starts" \
      "$([ -s diary/diary.1.jsonl ] && echo kept) $(wc -l < $f) $(last '.what')" 'kept 1 "After the turn"'

    # ── a lock somebody holds does not stop the job that writes ────────────
    # (Review, 2026-11-25: the lock sat in the folder, where the owner may
    # open every file; held, it stopped root's jobs for ever.)
    ( flock 9; sleep 60 ) 9>> "$GOLEM_DIARY_LOCK" &
    holder=$!
    sleep 1
    start=$(date +%s)
    timeout 40 golem-diary "Written past a held lock" && rc=0 || rc=$?
    took=$(( $(date +%s) - start ))
    kill $holder 2> /dev/null || true
    is "the lock held by another: ten seconds, not for ever, and the line is written all the same" \
      "$rc $(last '.what') $( [ "$took" -ge 9 ] && [ "$took" -le 25 ] && echo in-time || echo "took $took s")" '0 "Written past a held lock" in-time'
    is "nothing of the lock is in the folder the owner may read" "$(ls -A diary | grep -c lock || true)" 0
    golem-diary "And its errors are still said" bogus -- nonsense=1 2> err && rc=0 || rc=$?
    is "a word it does not know is said aloud, after the lock as before it" "$rc $(grep -c 'not a word it knows' err)" "0 1"

    # ── somebody who may not write ─────────────────────────────────────────
    mkdir locked; chmod 555 locked
    GOLEM_DIARY_DIR=$PWD/locked/diary golem-diary "x" 2> err && rc=0 || rc=$?
    is "where it cannot write it says so and does not fail its caller" "$rc $(grep -c 'cannot be written' err)" "0 1"
    GOLEM_DIARY_DIR=$PWD/empty diary > said.txt
    grep -q "nothing in its diary yet" said.txt && ok "an empty diary says so" || bad "empty diary: $(cat said.txt)"

    echo "diary: $pass passed, $fail failed" >&2
    [ "$fail" = 0 ] || exit 1
    echo "diary: $pass checks" > $out
  ''
