# test/first-boot-retry — THE FIRST BOOT'S TRIES (../first-boot.nix), proven on
# its own script.
#
#   nix build .#checks.x86_64-linux.first-boot-retry
#
# The script the unit runs is taken from a machine composed from the fixtures,
# as the image has it, and run with its programs stood in for: golem-wait-online
# (is there a network), update (the build — it fails a given number of times,
# as a download dropped half-way does), sleep (no waiting here) and golem-diary.
# What it must do (Max, 13-Dec: the first boot "no puede fallar" — no dead end):
#   a download dropped once     → the next try finishes it, in the same run: done
#   no network for its whole wait → again in an hour (75), nothing built
#   every try failing           → three tries, then again in an hour (75)
#   nothing wrong               → one build, done
# Only a finished build removes the pending file and writes the diary's line.
{ pkgs, lib, machine }:

let
  service = (machine ../fixtures/thinkpad).system.config.systemd.services.golem-first-boot;
  script = pkgs.writeText "golem-first-boot-script" service.script;
  bash = "${pkgs.bash}/bin/bash";
in
pkgs.runCommand "golem-first-boot-retry" { } ''
  pass=0; fail=0
  ok()  { echo "ok   $*"; pass=$((pass + 1)); }
  bad() { echo "FAIL $*"; fail=$((fail + 1)); }

  stubs=$PWD/stubs; mkdir -p "$stubs"
  printf '#!${bash}\n[ "$(cat "$STATE/online")" = yes ]\n' > "$stubs/golem-wait-online"
  printf '#!${bash}\nn=$(( $(cat "$STATE/builds") + 1 )); echo "$n" > "$STATE/builds"\n[ "$*" = --converge ] || exit 9\n[ "$n" -gt "$(cat "$STATE/drops")" ]\n' > "$stubs/update"
  printf '#!${bash}\necho "$*" >> "$STATE/slept"\n' > "$stubs/sleep"
  printf '#!${bash}\necho "$*" >> "$STATE/diary"\n' > "$stubs/golem-diary"
  chmod +x "$stubs"/*

  # case_ <id> <network yes|no> <tries that drop> <exit wanted> <builds wanted> <diary line yes|no> <what>
  case_() {
    export STATE=$PWD/state-$1; mkdir -p "$STATE"
    echo "$2" > "$STATE/online"; echo 0 > "$STATE/builds"; echo "$3" > "$STATE/drops"
    rc=0; PATH="$stubs:${pkgs.coreutils}/bin" ${bash} ${script} > "$STATE/out" 2>&1 || rc=$?
    builds=$(cat "$STATE/builds")
    if grep -q "^Finished setting up this computer " "$STATE/diary" 2>/dev/null; then diary=yes; else diary=no; fi
    if [ "$rc" = "$4" ] && [ "$builds" = "$5" ] && [ "$diary" = "$6" ]; then
      ok "$7: exit $rc, $builds build(s), diary line $diary"
    else
      bad "$7: exit $rc (want $4), $builds build(s) (want $5), diary line $diary (want $6)"; sed 's/^/     /' "$STATE/out"
    fi
  }

  case_ dropped yes 1  0  2 yes "a download dropped once"
  case_ offline no  0  75 0 no  "no network"
  case_ failing yes 99 75 3 no  "every try failing"
  case_ fine    yes 0  0  1 yes "nothing wrong"

  echo "$pass passed, $fail failed"
  [ "$fail" = 0 ] || exit 1
  echo "the first boot tries again after a dropped download, and never stops for good" > $out
''
