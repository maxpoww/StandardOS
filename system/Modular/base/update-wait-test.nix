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
  bare = import ./update-wait-commands.nix {
    inherit pkgs lib;
    owner = "nobody"; hasDesktop = false; holdDays = 14; busyMostDays = 3;
  };
in
pkgs.runCommand "golem-update-wait"
{
  nativeBuildInputs = [ cmds.busy cmds.waitBusy cmds.unplugged pkgs.coreutils ];
}
  ''
    pass=0; fail=0
    ok()  { echo "ok   $*"; pass=$((pass + 1)); }
    bad() { echo "FAIL $*"; fail=$((fail + 1)); }
    is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
    busy() { golem-busy && echo busy || echo free; }

    export GOLEM_BUSY_RUN=$PWD/run GOLEM_BUSY_STEP=1
    mkdir -p run elsewhere/standard

    # ── what "busy" is taken from: a plain file, touched in the last two minutes
    is "no folder: nobody is busy" "$(busy)" free
    mkdir run/standard
    is "no file: nobody is busy" "$(busy)" free
    touch run/standard/busy
    is "a file just touched: busy" "$(busy)" busy
    touch -d '5 minutes ago' run/standard/busy
    is "a file not touched for five minutes (a dock that died): not busy" "$(busy)" free
    touch -d '3 days' run/standard/busy
    is "a file dated in the future is not 'touched just now' for as long as that future lasts" "$(busy)" free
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
    # THE THREE DAYS (played here as three seconds: GOLEM_BUSY_MOST).
    touch run/standard/busy
    t0=$(date +%s); got=$(GOLEM_BUSY_MOST=3 golem-wait-busy 2>&1) && rc=0 || rc=$?; t1=$(date +%s)
    is "busy without end: the job goes ahead when its own wait has lasted long enough" "$rc $(grep -c 'going ahead' <<< "$got") $([ $((t1 - t0)) -ge 3 ] && [ $((t1 - t0)) -le 8 ] && echo in-time)" "0 1 in-time"
    # (Review, 2026-11-25: the count lived in one file for every waiter,
    # cleared by any of them that found the owner free. A second waiter
    # looking in at a free second started the first one's days over.)
    touch run/standard/busy
    ( GOLEM_BUSY_MOST=6 golem-wait-busy > first.log 2>&1; date +%s > first.end ) &
    first=$!
    t0=$(date +%s)
    sleep 2; rm run/standard/busy; golem-wait-busy > /dev/null 2>&1; touch run/standard/busy
    # (the first looks every second: it may or may not have seen the free
    # moment; if it did it has gone ahead already, which is fine too)
    wait $first
    is "another waiter passing through at a free second does not start this one's count over" \
      "$([ $(( $(cat first.end) - t0 )) -le 9 ] && echo within-its-own-wait || echo "ended after $(( $(cat first.end) - t0 )) s")" within-its-own-wait
    is "nothing of the count is kept anywhere" "$(ls | grep -c busy-since || true)" 0
    rm -f run/standard/busy

    # ── a job the owner asked for does not wait ────────────────────────────
    touch run/standard/busy; : > asked
    got=$(golem-wait-busy --unless "$PWD/asked" 2>&1) && rc=0 || rc=$?
    is "asked for before the wait: it does not wait" "$rc [$got]" "0 []"
    rm asked; ( sleep 2.5; : > asked ) &
    t0=$(date +%s); got=$(golem-wait-busy --unless "$PWD/asked" 2>&1) && rc=0 || rc=$?; t1=$(date +%s)
    wait
    is "asked for WHILE it waits (Update now, in the middle of a film): it goes ahead then" \
      "$rc $([ $((t1 - t0)) -ge 2 ] && [ $((t1 - t0)) -le 8 ] && echo then) $(grep -c 'going ahead' <<< "$got")" "0 then 0"
    rm -f run/standard/busy asked

    # ── on the battery: the nightly update waits for the charger (--charger) ─
    # (2026-12-04; 28-Nov the nightly jobs drained the dev box flat.) A made-up
    # /sys/class/power_supply: GOLEM_POWER_SUPPLY.
    export GOLEM_POWER_SUPPLY=$PWD/ps GOLEM_WAIT_MARK=$PWD/waits
    supply() {  # supply NAME TYPE [online|capacity] [scope]
      mkdir -p "ps/$1"; echo "$2" > "ps/$1/type"
      case "$2" in Battery) echo "$3" > "ps/$1/capacity"; echo "''${4:-System}" > "ps/$1/scope" ;; *) echo "$3" > "ps/$1/online" ;; esac
    }
    unplugged() { golem-unplugged 2>/dev/null || echo plugged; }
    mkdir ps
    is "no power supply at all (a desktop, a VM): never unplugged" "$(unplugged)" plugged
    supply BAT1 Battery 80; supply ADP1 Mains 1
    is "a battery and the charger in: plugged" "$(unplugged)" plugged
    echo 0 > ps/ADP1/online
    is "the charger out: unplugged, and the charge is said" "$(unplugged)" 80
    supply ucsi-source-psy-USBC000:001 USB 1
    is "fed through a USB-C port: plugged" "$(unplugged)" plugged
    echo 0 > ps/ucsi-source-psy-USBC000:001/online
    rm -r ps/BAT1; supply hidpp_battery_0 Battery 40 Device
    is "only a mouse's battery: a desktop, never unplugged" "$(unplugged)" plugged
    supply BAT1 Battery 80
    got=$(golem-wait-busy --unless "$PWD/asked" 2>&1) && rc=0 || rc=$?
    is "on the battery, without --charger (the browser's lane): no wait" "$rc [$got]" "0 []"
    ( sleep 2.5; echo 1 > ps/ADP1/online ) &
    t0=$(date +%s); got=$(golem-wait-busy --unless "$PWD/asked" --charger 2>&1) && rc=0 || rc=$?; t1=$(date +%s)
    wait
    is "on the battery with --charger: it waits for the charger, then goes" \
      "$rc $([ $((t1 - t0)) -ge 2 ] && echo waited) $(grep -c 'waiting for the charger' <<< "$got")" "0 waited 1"
    is "…and its mark (waiting, not working) is gone after" "$([ -e waits ] && echo there || echo gone)" gone
    echo 0 > ps/ADP1/online
    ( golem-wait-busy --charger > /dev/null 2>&1 ) & w=$!
    sleep 1.5
    is "while it waits for the charger, its mark is there (the idle sleep goes ahead)" "$([ -e waits ] && echo there || echo gone)" there
    echo 1 > ps/ADP1/online; wait $w; echo 0 > ps/ADP1/online
    : > asked
    got=$(golem-wait-busy --unless "$PWD/asked" --charger 2>&1) && rc=0 || rc=$?
    is "Update now (asked for) on the battery: no wait" "$rc [$got]" "0 []"
    rm asked
    # THE DAYS UP (three seconds here): a battery at least half full goes ahead…
    t0=$(date +%s); got=$(GOLEM_BUSY_MOST=2 golem-wait-busy --charger 2>&1) && rc=0 || rc=$?; t1=$(date +%s)
    is "the days up on a battery at 80 %: it goes ahead" "$rc $(grep -c 'going ahead' <<< "$got") $([ $((t1 - t0)) -le 7 ] && echo in-time)" "0 1 in-time"
    # …one below half never does: it waits on, for the charger.
    echo 30 > ps/BAT1/capacity
    ( GOLEM_BUSY_MOST=1 golem-wait-busy --charger > low.log 2>&1; date +%s > low.end ) & w=$!
    sleep 4
    is "the days up on a battery at 30 %: still waiting" "$([ -e low.end ] && echo ended || echo waiting)" waiting
    echo 1 > ps/ADP1/online; wait $w
    is "…until the charger comes" "$([ -e low.end ] && echo ended || echo waiting) $(grep -c 'going ahead' low.log)" "ended 0"
    unset GOLEM_POWER_SUPPLY GOLEM_WAIT_MARK

    echo "update-wait: $pass passed, $fail failed" >&2
    [ "$fail" = 0 ] || exit 1
    echo "update-wait: $pass checks" > $out
  ''
