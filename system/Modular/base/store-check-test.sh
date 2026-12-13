#!/usr/bin/env bash
# base/store-check-test.sh <the service's script> — THE STORE CHECK ON A
# SPINNING DISK (checks.store-check), against made-up findmnt, lsblk, pgrep,
# loginctl, golem-unplugged and nix-store. What the machine "is" comes from
# files the test writes; the made-up nix-store reads until the test says
# it is done, and writes down every start.
set -u
script=$1
W=$(mktemp -d); mkdir -p "$W/bin" "$W/state"
stub() { printf '#!%s\n%s\n' "$BASH" "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
# The store on a device mounted as "/dev/sdx[/nix/store]" (a bind mount);
# lsblk answers only for the device itself, so a name left with its
# bracket finds nothing.
stub findmnt "echo '/dev/sdx[/nix/store]'"
stub lsblk "[ \"\${@: -1}\" = /dev/sdx ] || exit 32; printf '0\n'; cat '$W/state/rota'"
stub pgrep "[ -e '$W/state/locked' ]"
stub loginctl "case \"\$1\" in
  show-seat) cat '$W/state/seat' 2>/dev/null ;;
  show-session) echo user ;;
esac"
stub golem-unplugged "[ -e '$W/state/battery' ] && echo 80"
stub nix-store "echo start >> '$W/starts'
while [ ! -e '$W/state/finish' ]; do sleep 0.1; done
echo \"path '/nix/store/aaaa-x' was modified! expected hash 'sha256:1', got 'sha256:2'\"
exit 0"
export PATH="$W/bin:$PATH" GOLEM_CHECK_MARK="$W/mark" GOLEM_CHECK_QUIET=2 GOLEM_CHECK_STEP=1 GOLEM_CHECK_POLL=1
pass=0; fail=0
is() { if [ "$2" = "$3" ]; then echo "ok   $1"; pass=$((pass + 1)); else echo "FAIL $1 — got [$2], wanted [$3]"; fail=$((fail + 1)); fi; }
starts() { if [ -f "$W/starts" ]; then wc -l < "$W/starts" | tr -d ' '; else echo 0; fi; }
mark() { [ -e "$W/mark" ] && echo there || echo gone; }
reset() { rm -f "$W/starts" "$W/mark" "$W/state"/*; echo 2 > "$W/state/seat"; }
# Wait (8 s at most) for a condition, so a slow builder only waits longer.
until_() { for _ in $(seq 1 80); do eval "$1" && return 0; sleep 0.1; done; return 1; }

# 1. a solid-state disk: checked at once, the damage reported, no mark
reset; echo 0 > "$W/state/rota"; touch "$W/state/finish"
out=$("$BASH" -e "$script" 2>&1); rc=$?
is "a solid-state disk: checked at once" "$(starts) $rc" "1 0"
is "…the damaged path reported" "$(grep -c '1 damaged path' <<< "$out")" 1
is "…and no mark left" "$(mark)" gone

# 2. a spinning disk, the owner at the computer: it waits, reading nothing
reset; echo 1 > "$W/state/rota"
"$BASH" -e "$script" > "$W/out" 2>&1 & p=$!
sleep 3
is "a spinning disk, someone at the computer: nothing read" "$(starts)" 0
is "…its waiting mark is there (the idle sleep does not wait for it)" "$(mark)" there

# 3. the screen locks: after the quiet minute it reads, and the mark goes
touch "$W/state/locked"
until_ '[ "$(starts)" = 1 ]'
is "locked for the quiet minute: it reads" "$(starts)" 1
is "…and while it reads there is no waiting mark (the sleep waits for it)" "$(mark)" gone

# 4. the owner comes back: stopped at once, waiting again
rm -f "$W/state/locked"
until_ '[ "$(mark)" = there ]'
is "someone is back: stopped, waiting again" "$(mark)" there
is "…and it says so" "$(grep -c 'someone is back' "$W/out")" 1
sleep 2
is "…and nothing starts while they are there" "$(starts)" 1

# 5. on the battery, locked: never
touch "$W/state/battery" "$W/state/locked"; sleep 3
is "locked but on the battery: nothing read" "$(starts)" 1

# 6. on the charger again, locked: it starts over and, left alone, finishes
rm -f "$W/state/battery"
until_ '[ "$(starts)" = 2 ]'
is "on the charger, locked: it starts over" "$(starts)" 2
touch "$W/state/finish"
wait "$p"; rc=$?
is "…left alone, it finishes" "$rc" 0
is "…the damage reported" "$(grep -c '1 damaged path' "$W/out")" 1
is "…and no mark left behind" "$(mark)" gone

# 7. nobody at the seat at all (the login screen's machine): that is away too
reset; echo 1 > "$W/state/rota"; : > "$W/state/seat"; touch "$W/state/finish"
out=$("$BASH" -e "$script" 2>&1); rc=$?
is "nobody at the seat: checked" "$(starts) $rc" "1 0"

rm -rf "$W"
echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
