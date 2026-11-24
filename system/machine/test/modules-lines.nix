# test/modules-lines — the dock's Modules, from the owner's file to the
# folder's list (../modules-lines.nix), on good lines and hostile ones.
#
#   nix build .#checks.x86_64-linux.machine-modules-lines
#
# What it proves: a line reaches machine/modules.list only as the id of a
# module Standard has, followed by `:chosen`; whatever else an owner's
# program writes in that file is left out; what an owner wrote by hand in
# the folder's list stays; a file cut off changes nothing.
{ pkgs, lib }:

let
  cmd = import ../modules-lines.nix { inherit pkgs lib; };
in
pkgs.runCommand "golem-machine-modules-lines"
{
  nativeBuildInputs = [ cmd pkgs.diffutils ];
}
  ''
    pass=0; fail=0
    ok()  { echo "ok   $*"; pass=$((pass + 1)); }
    bad() { echo "FAIL $*"; fail=$((fail + 1)); }
    same() { if diff -u "$3" "$2" > d.out 2>&1; then ok "$1"; else bad "$1"; cat d.out; fi; }
    mark="# --- Modules switched on in the dock (written by waverunner-apply: the lines below are replaced) ---"

    # ── good lines ─────────────────────────────────────────────────────────
    printf '%s\n' "# waverunner modules — the modules switched on, one name per line." \
      "Gaming" "Music Production" "3D & Printing" "Gaming" "  Office  # as the dock writes it" "" > theirs
    standard-modules-lines theirs /nonexistent > new 2> err && rc=0 || rc=$?
    printf '%s\n' "# The app modules that are on: <module> or <module>.<program> a line." \
      "# By hand: above the dock's block. Data, never code." "$mark" \
      "3d-printing:chosen" "gaming:chosen" "music-production:chosen" "office:chosen" > want
    [ "$rc" = 0 ] && ok "good lines: exit 0" || bad "good lines: exit $rc"
    same "good lines: each module's id with :chosen, once, sorted; a new list gets its two heading lines" new want
    [ -s err ] && bad "good lines: nothing is said ($(cat err))" || ok "good lines: nothing is said"

    # ── what was written by hand stays, the dock's old block goes ──────────
    printf '%s\n' "# mine" "gaming              # with its recommended programs" "development.docker" "" \
      "$mark" "kids:chosen" "office:chosen" > ours
    printf '%s\n' "# waverunner modules" "Writing" > theirs
    standard-modules-lines theirs ours > new 2> err || true
    printf '%s\n' "# mine" "gaming              # with its recommended programs" "development.docker" "" \
      "$mark" "writing:chosen" > want
    same "by hand: the lines above the dock's block stay as written, its old block is replaced" new want

    # ── every module switched off: the block is empty, the hand's lines stay
    printf '%s\n' "# waverunner modules" > theirs
    standard-modules-lines theirs ours > new 2> err && rc=0 || rc=$?
    printf '%s\n' "# mine" "gaming              # with its recommended programs" "development.docker" "" "$mark" > want
    [ "$rc" = 0 ] && ok "all off: exit 0" || bad "all off: exit $rc"
    same "all off: an empty block" new want

    # ── hostile lines: none of them reaches the list ───────────────────────
    {
      printf '%s\n' "# waverunner modules"
      printf '%s\n' 'gaming'                                   # an id, not a name
      printf '%s\n' 'Gaming:all'
      printf '%s\n' 'Gaming.steam'
      printf '%s\n' 'Gaming; boot.kernelParams = [ "planted" ];'
      printf '%s\n' '{ users.users.root.password = "planted"; }'
      printf '%s\n' '$(touch /tmp/planted)'
      printf '%s\n' '`touch /tmp/planted`'
      printf '%s\n' '../../etc/passwd'
      printf '%s\n' 'Gaming*' '*' '[Gg]aming' 'Gam?ng'
      printf '%s\n' "$mark"
      printf '%s\n' 'root:chosen'
      printf 'Gaming\tOffice\n'
      printf 'Kids\r\n'                                        # a line ending from elsewhere: still Kids
      printf '%s\n' "$(printf 'x%.0s' $(seq 1 5000))"
      printf '%s\n' 'Office'
    } > theirs
    standard-modules-lines theirs /nonexistent > new 2> err && rc=0 || rc=$?
    printf '%s\n' "# The app modules that are on: <module> or <module>.<program> a line." \
      "# By hand: above the dock's block. Data, never code." "$mark" "kids:chosen" "office:chosen" > want
    [ "$rc" = 0 ] && ok "hostile: exit 0" || bad "hostile: exit $rc"
    same "hostile: only the two real names reach the list" new want
    [ "$(grep -c 'left out' err)" = 15 ] && ok "hostile: each line left out is said, once" \
      || bad "hostile: $(grep -c 'left out' err) lines said left out, wanted 15: $(cat err | cut -c1-200)"
    [ ! -e /tmp/planted ] && ok "hostile: nothing was run" || bad "hostile: a line was run"

    # ── a file cut off changes nothing ─────────────────────────────────────
    printf 'Gaming\n' > theirs
    standard-modules-lines theirs ours > new 2> err && rc=0 || rc=$?
    [ "$rc" = 3 ] && ok "cut off: no header is exit 3" || bad "cut off: no header is exit $rc"
    printf '# waverunner modules\nGaming' > theirs
    standard-modules-lines theirs ours > new 2> err && rc=0 || rc=$?
    [ "$rc" = 3 ] && ok "cut off: no final newline is exit 3" || bad "cut off: no final newline is exit $rc"
    : > theirs
    standard-modules-lines theirs ours > new 2> err && rc=0 || rc=$?
    [ "$rc" = 3 ] && ok "cut off: an empty file is exit 3" || bad "cut off: an empty file is exit $rc"

    echo "machine-modules-lines: $pass passed, $fail failed" >&2
    [ "$fail" = 0 ] || exit 1
    echo "machine-modules-lines: $pass checks" > $out
  ''
