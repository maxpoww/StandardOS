#!/usr/bin/env bash
# test/rebuild.sh — GOLEM-REBUILD'S TWO ASKS of the first start's screen
# (system/golem-seal.nix; machine/setup): a progress log, and the published-
# cache rule. The real golem-rebuild of a machine, with its two programs
# stood in for — nixos-rebuild (writes down what it was asked, writes to
# stderr as nix does, answers $T/rc) and golem-cache-args (the cache's three
# answers: $T/cache is args, none or 75).
#
#   bash system/machine/test/rebuild.sh <golem-rebuild under test> <stubs dir>
#   (the flake's machine-update runs it after update.sh)
set -u
REBUILD=$1
T=$(mktemp -d); export T
trap 'rm -rf "$T"' EXIT
export GOLEM_REBUILD_LOCK_HELD=1   # (the lock is /run's; nothing else runs here)

pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
has() { if grep -qF -- "$3" <<< "$2"; then ok "$1"; else bad "$1 — [$3] not in: $(head -c 300 <<< "$2")"; fi; }
hasnt() { if grep -qF -- "$3" <<< "$2"; then bad "$1 — [$3] is in: $(head -c 300 <<< "$2")"; else ok "$1"; fi; }

# run <cache answer> <nixos-rebuild's exit> [VAR=value …]: golem-rebuild boot
# --flake path:/x#default, its exit in $rc, its stderr in $err.
run() {
  echo "$1" > "$T/cache"; echo "$2" > "$T/rc"; shift 2
  : > "$T/calls"
  rc=0
  err=$(env "$@" "$REBUILD" boot --flake 'path:/x#default' 2>&1 >/dev/null) || rc=$?
  calls=$(cat "$T/calls")
}

# ── the progress log ───────────────────────────────────────────────────────
run args 0 GOLEM_REBUILD_LOG="$T/nix.log"
is "log: the build works" "$rc" 0
has "log: nix is asked for its machine-readable log" "$calls" "--log-format internal-json"
has "log: nix's stderr is in the file" "$(cat "$T/nix.log")" '@nix {"action":"start"'
hasnt "log: …and not in the caller's" "$err" '@nix'
has "log: the cache's arguments still reach the build" "$calls" "--option extra-substituters https://cache.example"
run args 0
hasnt "no log asked for: no --log-format" "$calls" "--log-format"
has "no log asked for: nix's stderr is the caller's, as before" "$err" '@nix {"action":"start"'
: > "$T/nix.log"
run args 1 GOLEM_REBUILD_LOG="$T/nix.log"
is "log: a build that fails fails golem-rebuild" "$rc" 1
has "log: …and its error is in the file, for the caller to say" "$(cat "$T/nix.log")" "error: the stand-in failed"

# ── GOLEM_REBUILD_NEED_CACHE=published: the first start's newest version ──
run none 0 GOLEM_REBUILD_NEED_CACHE=published
is "published, none published: 76, nothing built" "$rc $calls" "76 "
has "published, none published: it says why" "$err" "no published cache"
run 75 0 GOLEM_REBUILD_NEED_CACHE=published
is "published, GitHub not answering: 75 (the network), nothing built" "$rc $calls" "75 "
run args 0 GOLEM_REBUILD_NEED_CACHE=published
is "published, published: built, from the cache" "$rc" 0
has "published, published: …with the cache's arguments" "$calls" "--option extra-substituters https://cache.example"

# ── the rules from before, unchanged ───────────────────────────────────────
run none 0 GOLEM_REBUILD_NEED_CACHE=1
is "NEED_CACHE=1 (the nightly), none published: it builds, as before" "$rc" 0
has "NEED_CACHE=1, none published: …nixos-rebuild was asked" "$calls" "boot --flake path:/x#default"
run 75 0 GOLEM_REBUILD_NEED_CACHE=1
is "NEED_CACHE=1, GitHub not answering: 75, as before" "$rc $calls" "75 "
run 75 0
is "no rule (a dock install), GitHub not answering: it builds without the cache, as before" "$rc" 0
hasnt "…with no cache argument" "$calls" "extra-substituters"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
