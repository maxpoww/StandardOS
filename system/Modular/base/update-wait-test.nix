# base/update-wait-test — when the updates wait (./update-wait.nix), proven
# on its own programs: what "busy" is taken from, and that it only delays.
#
#   nix build .#checks.x86_64-linux.update-wait
{ pkgs, lib }:

let
  cmds = import ./update-wait-commands.nix {
    inherit pkgs lib;
    owner = "nobody"; hasDesktop = true; holdDays = 14; busyMostDays = 3;
  };
  # (systemctl played by one that writes down what it is asked.)
  systemctl = pkgs.writeShellScript "systemctl" ''echo "$*" >> "$GOLEM_TEST_CALLS"'';
  yielding = (import ./update-wait-commands.nix {
    inherit pkgs lib;
    owner = "nobody"; hasDesktop = true; holdDays = 14; busyMostDays = 3;
    systemctl = "${systemctl}";
  }).yield;
  bare = import ./update-wait-commands.nix {
    inherit pkgs lib;
    owner = "nobody"; hasDesktop = false; holdDays = 14; busyMostDays = 3;
  };
in
pkgs.runCommand "golem-update-wait"
{
  nativeBuildInputs = [ cmds.busy cmds.waitBusy pkgs.coreutils ];
}
  ''
    pass=0; fail=0
    ok()  { echo "ok   $*"; pass=$((pass + 1)); }
    bad() { echo "FAIL $*"; fail=$((fail + 1)); }
    is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
    busy() { golem-busy && echo busy || echo free; }

    export GOLEM_BUSY_RUN=$PWD/run GOLEM_BUSY_STATE=$PWD/state GOLEM_BUSY_STEP=1
    mkdir -p run state elsewhere/standard

    # ── what "busy" is taken from: a plain file, touched in the last two minutes
    is "no folder: nobody is busy" "$(busy)" free
    mkdir run/standard
    is "no file: nobody is busy" "$(busy)" free
    touch run/standard/busy
    is "a file just touched: busy" "$(busy)" busy
    touch -d '5 minutes ago' run/standard/busy
    is "a file not touched for five minutes (a dock that died): not busy" "$(busy)" free
    rm run/standard/busy; touch elsewhere/fresh; ln -s ../../elsewhere/fresh run/standard/busy
    is "a link named busy, to a fresh file: not busy (no link is followed)" "$(busy)" free
    rm run/standard/busy; mkdir run/standard/busy
    is "a folder named busy: not busy" "$(busy)" free
    rmdir run/standard/busy run/standard; touch elsewhere/standard/busy; ln -s ../elsewhere/standard run/standard
    is "the folder itself a link to one that holds a fresh file: not busy" "$(busy)" free
    rm run/standard; mkdir run/standard
    is "without a desktop nobody is ever busy" "$(touch run/standard/busy; ${bare.busy}/bin/golem-busy && echo busy || echo free)" free
    rm -f run/standard/busy

    # ── the wait: it ends with the game, and it never lasts for ever ───────
    got=$(golem-wait-busy 2>&1) && rc=0 || rc=$?
    is "nobody busy: the job starts at once, and nothing is said" "$rc [$got]" "0 []"
    touch run/standard/busy; ( sleep 2.5; rm run/standard/busy ) &
    t0=$(date +%s); got=$(golem-wait-busy 2>&1) && rc=0 || rc=$?; t1=$(date +%s)
    wait
    is "busy, then over: the job waited for it" "$rc $([ $((t1 - t0)) -ge 2 ] && echo waited) $(grep -c 'waiting for it to end' <<< "$got")" "0 waited 1"
    is "…and the count of days starts again next time" "$([ -e state/busy-since ] && echo there || echo gone)" gone
    touch run/standard/busy
    echo $(( $(date +%s) - 4 * 86400 )) > state/busy-since
    got=$(golem-wait-busy 2>&1) && rc=0 || rc=$?
    is "busy for more than three days: the job goes ahead" "$rc $(grep -c 'going ahead' <<< "$got")" "0 1"
    touch run/standard/busy; : > asked
    got=$(golem-wait-busy --unless "$PWD/asked" 2>&1) && rc=0 || rc=$?
    is "a job the owner asked for does not wait" "$rc [$got]" "0 []"
    # A since that is no number, or from a clock that was ahead, counts from now.
    for junk in "soon" "$(( $(date +%s) + 99 * 86400 ))" ""; do
      echo "$junk" > state/busy-since; touch run/standard/busy; ( sleep 1.5; rm run/standard/busy ) &
      got=$(golem-wait-busy 2>&1) && rc=0 || rc=$?
      wait
      is "a count that is [$junk]: it waits (from now), and ends with the game" "$rc $(grep -c 'going ahead' <<< "$got")" "0 0"
    done

    # ── a job already under way gives way to the game, and takes its share back
    export GOLEM_TEST_CALLS=$PWD/calls; : > calls
    said() { grep -c -- "$1" calls || true; }
    rm -f run/standard/busy
    ${yielding}/bin/golem-yield update.service 20 > yield.log 2>&1 &
    y=$!
    sleep 2.5
    is "nobody busy: the job keeps its share (nothing is asked of systemd)" "$(wc -l < calls)" 0
    touch run/standard/busy; sleep 2.5
    is "a game starts: the job is put on idle processor time, once" "$(said 'set-property --runtime update.service CPUWeight=idle') $(wc -l < calls)" "1 1"
    touch run/standard/busy; sleep 2.5
    is "…and it is not asked again while the game lasts" "$(wc -l < calls)" 1
    rm run/standard/busy; sleep 2.5
    is "the game ends: the job has its own weight again" "$(said 'set-property --runtime update.service CPUWeight=20') $(wc -l < calls)" "1 2"
    touch run/standard/busy; sleep 2.5
    is "a second game: idle time again" "$(said 'CPUWeight=idle')" 2
    kill $y; wait $y 2> /dev/null || true
    is "the job ends in the middle of a game: its weight is put back all the same" "$(said 'CPUWeight=20') $(tail -n 1 calls)" "2 set-property --runtime update.service CPUWeight=20"
    rm -f run/standard/busy

    echo "update-wait: $pass passed, $fail failed" >&2
    [ "$fail" = 0 ] || exit 1
    echo "update-wait: $pass checks" > $out
  ''
