#!/usr/bin/env bash
# test/screen-test.sh — THE SCREEN (../screen.sh) in every state the
# orchestrator writes, in every language Standard speaks (en, es, es_ES, pt,
# pt_PT, fr, de, it), at three console sizes (80×25, 100×37, 240×67): each
# frame from `screen.sh --dump`, with the system's own catalogues
# (system/i18n) through the repo's golem-say.
#
#   bash system/machine/setup/test/screen-test.sh       (jq on PATH)
#   GOLDEN=write bash …/screen-test.sh                  write the golden files again
#   nix build .#checks.x86_64-linux.setup-screen-states
#
# What must hold: every line fits its screen, and every frame its rows; the
# bar is the installer's 42 cells; no English is left in a translated frame;
# every cause the orchestrator writes has its words in every language; on the
# console (--console) every letter is one the console font draws; and the
# 80×25 frames are the committed golden files (test/golden/<lang>.txt), so
# every change to what a person reads is seen in review.
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
setup=$here/..
i18n=$(cd "$here/../../../i18n" && pwd)
command -v jq >/dev/null || { echo "screen-test: needs jq on PATH" >&2; exit 2; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/st" "$T/out"
printf '#!%s\nGOLEM_SAY_DIR=%s exec %s %s "$@"\n' "$BASH" "$i18n" "$BASH" "$i18n/golem-say.sh" > "$T/bin/golem-say"
chmod +x "$T/bin/golem-say"
export PATH="$T/bin:$PATH" GOLEM_SETUP_NOW=1000000 LC_ALL=C.UTF-8

pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }

# ── the states (what run.sh writes; a list of Wi-Fi networks beside them) ──
mk() { local n=$1; shift; printf '%s\n' "$@" > "$T/st/$n"; }
printf ' :Casa:72:WPA2\n*:Vecino del quinto piso, el de la izquierda:40:WPA1 WPA2\n :Biblioteca:15:\n :Oficina:55:WPA2 802.1X\n' > "$T/st/wifi"
mk 01-checking    state=connect cause=checking step=1 pct=0
mk 02-no-device   state=connect cause=no-device step=1 pct=0
mk 03-offer       state=connect cause=no-device step=1 pct=0 offer=1
mk 04-hardblock   state=connect cause=hardblock step=1 pct=0
mk 05-wifi        state=wifi cause=choose step=1 pct=0
mk 06-no-internet state=wifi cause=no-internet arg=Casa step=1 pct=0
mk 07-portal      state=wifi cause=portal arg=Hotel step=1 pct=0
mk 08-enterprise  state=wifi cause=choose step=1 pct=0 wifi_err=enterprise
mk 09-password    state=wifi cause=choose step=1 pct=0 dump_mode=password dump_ssid=Casa dump_field=secreto
mk 10-wrong       state=wifi cause=choose step=1 pct=0 dump_mode=password dump_ssid=Casa dump_err=1
mk 11-hidden      state=wifi cause=choose step=1 pct=0 dump_mode=name dump_field=Escondida
mk 12-connecting  state=wifi cause=choose step=1 pct=0 dump_mode=connecting dump_ssid=Casa
mk 13-clock       state=clock cause=clock step=1 pct=0
mk 14-prepare     state=prepare cause=prepare step=2 pct=5 net=Casa prep_since=999910
mk 15-download    state=download cause=download arg=312 arg2=840 step=2 pct=41 dl_done=312 dl_total=840 net=Casa power=battery battery=41 resumed=1
mk 16-stall       state=download cause=download arg=312 arg2=840 step=2 pct=41 dl_done=312 dl_total=840 stall=1
mk 17-build       state=build cause=build step=3 pct=91 dl_done=840 dl_total=840 net=Casa long=1 power=low battery=6
mk 18-lock        state=waiting-lock cause=lock arg=seam-update step=2 pct=5
mk 19-battery     state=battery-pause cause=battery-low arg=6 step=2 pct=41 power=low battery=6 dl_done=312 dl_total=840
mk 20-wait-net    state=wait-net cause=waiting-net step=2 pct=41 dl_done=312 dl_total=840 offer=1
mk 21-finish      state=finish cause=finish step=4 pct=100 dl_done=840 dl_total=840 usb=1 crypt=1
mk 22-reboot      state=reboot cause=finish step=4 pct=100 dl_done=840 dl_total=840 crypt=1
mk 23-handover    state=handover cause=handover step=2 pct=41
mk 24-deferred    state=handover cause=deferred step=1 pct=0
mk 25-shutdown    state=shutdown cause=shutdown step=3 pct=88
mk 26-poweroff    state=poweroff cause=poweroff step=3 pct=88 power=critical battery=5
# A cable with no internet behind it: named as a cable (never «»), with the
# Wi-Fi list only where there is a card to use it.
mk 27-cable-wifi  state=wifi cause=cable-wifi step=1 pct=0
mk 28-cable       state=connect cause=cable step=1 pct=0
mk 29-cable-portal-wifi state=wifi cause=cable-portal-wifi step=1 pct=0
mk 30-cable-portal state=connect cause=cable-portal step=1 pct=0 offer=1
states=("$T"/st/[0-9]*)
dumps=(); for s in "${states[@]}"; do dumps+=(--dump "$s"); done

LANGS="en:en_US es:es_MX es_ES:es_ES pt:pt_BR pt_PT:pt_PT fr:fr_FR de:de_DE it:it_IT"
CAUSES="checking no-device choose no-internet portal enterprise hardblock waiting-net clock prepare download build finish battery-low lock handover deferred shutdown poweroff cable-wifi cable cable-portal-wifi cable-portal"
for lt in $LANGS; do
  lang=${lt%%:*}; loc=${lt#*:}
  printf '{ "language": "%s.UTF-8" }\n' "$loc" > "$T/$lang.json"
  export GOLEM_SETTINGS=$T/$lang.json
  bash "$setup/screen.sh" "${dumps[@]}" --sizes "80x25 100x37 240x67" > "$T/out/$lang" 2>"$T/out/$lang.err"
  bash "$setup/screen.sh" "${dumps[@]}" --sizes "80x25" --console > "$T/out/$lang.console" 2>>"$T/out/$lang.err"
  bash "$setup/screen.sh" --words > "$T/out/$lang.words" 2>>"$T/out/$lang.err"
done

for lt in $LANGS; do
  lang=${lt%%:*}
  o=$T/out/$lang
  [ ! -s "$o.err" ] && ok "$lang: no error drawing any frame" || bad "$lang: errors: $(head -c 300 "$o.err")"
  n=$(grep -c '^=== ' "$o")
  [ "$n" = $(( ${#states[@]} * 3 )) ] && ok "$lang: ${#states[@]} states × 3 sizes drawn" || bad "$lang: $n frames"

  # Every line fits its screen; every frame its rows.
  over=$(awk '/^=== / { split($3, s, "x"); w = s[1]; h = s[2]; name = $2 " " $3; rows = 0; next }
              { rows++; if (length($0) > w) { print name ": " length($0) " > " w ": " $0; exit }
                if (rows > h - 1) { print name ": " rows " rows > " h - 1; exit } }' "$o")
  [ -z "$over" ] && ok "$lang: every line fits, every frame fits" || bad "$lang: $over"

  # The installer's bar: 42 cells.
  cells=$(grep -E '[█░]+ +[0-9]+%' "$o" | sed 's/[^█░]//g' | awk '{ print length($0) }' | sort -u | tr '\n' ' ')
  [ "$cells" = "42 " ] && ok "$lang: the bar is 42 cells" || bad "$lang: the bar is [$cells] cells"

  # Every cause the orchestrator writes has words.
  missing=""
  for c in $CAUSES; do
    v=$(awk -F'\t' -v k="$c" '$1 == k { print $2 }' "$o.words")
    [ -n "$v" ] || missing+=" $c"
  done
  [ -z "$missing" ] && ok "$lang: every cause has its words" || bad "$lang: no words for:$missing"

  # A name in quotes is never empty (a cable has none: it is said to be one).
  empty=$(grep -m1 -e '«»' -e '»«' -e '«  »' "$o")
  [ -z "$empty" ] && ok "$lang: no empty «» name" || bad "$lang: an empty name: $empty"

  # On the console: only letters its font draws.
  undrawable=$(sed '/^=== /d; s/[ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜáíóúñÑßªº¿¡«»°±²·█░▒▓›]//g' "$o.console" | LC_ALL=C grep -m1 '[^ -~]')
  [ -z "$undrawable" ] && ok "$lang: on the console every letter is the console font's" || bad "$lang: the console cannot draw: $undrawable"

  # No English left in a translated frame (a word the same in both is no leak).
  if [ "$lang" != en ]; then
    leak=""
    while IFS=$'\t' read -r id en_text; do
      tr_text=$(awk -F'\t' -v k="$id" '$1 == k { print $2 }' "$o.words")
      [ "$tr_text" != "$en_text" ] || continue
      # (The English cut at its holes; pieces of ten letters or more.)
      while IFS= read -r piece; do
        piece=$(sed 's/^ *//; s/ *$//' <<< "$piece")
        [ "${#piece}" -ge 10 ] || continue
        if grep -qF -- "$piece" "$o"; then leak+=" [$id: $piece]"; fi
      done < <(sed 's/{[0-9]}/\n/g' <<< "$en_text")
    done < "$T/out/en.words"
    [ -z "$leak" ] && ok "$lang: no English left in a frame" || bad "$lang: English in a frame:$leak"
  fi

  # The 80×25 frames, against the committed golden file.
  g=$here/golden/$lang.txt
  awk '/^=== / { keep = ($3 == "80x25") } keep' "$o" > "$T/out/$lang.80"
  if [ "${GOLDEN:-}" = write ]; then
    mkdir -p "$here/golden"; cp "$T/out/$lang.80" "$g"; ok "$lang: golden file written"
  elif cmp -s "$T/out/$lang.80" "$g"; then
    ok "$lang: the 80×25 frames are the golden file's"
  else
    bad "$lang: the 80×25 frames differ from test/golden/$lang.txt:"; diff "$g" "$T/out/$lang.80" | head -20
  fi
done

# The words the screen says are the words the catalogues hold for it (not
# English by accident: a key the screen asks for that a catalogue lacks).
same=$(paste "$T/out/en.words" "$T/out/es.words" | awk -F'\t' '$2 == $4 && $2 ~ /[a-z]{4}/ { print $1 }' | tr '\n' ' ')
[ -z "$same" ] && ok "es: every sentence is Spanish" || bad "es: still English: $same"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
