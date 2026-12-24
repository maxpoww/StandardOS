#!/usr/bin/env bash
# test/progress-test.sh — NIX'S PROGRESS, READ (../progress.jq), on a log nix
# really wrote: nix-internal.log, recorded on the dev box on 2026-12-22 (nix
# 2.34.9, `nix build --log-format internal-json` of two trivial derivations
# over two paths from cache.nixos.org — figlet and toilet, 1.9 MiB on the
# wire — with all but three of the evaluation's "copying … to the store"
# events left out).
#
#   bash system/machine/setup/test/progress-test.sh     (jq on PATH)
#   nix build .#checks.x86_64-linux.setup-progress
#
# What the screen needs from it: the bytes expected and downloaded, the
# builds, and a bar that never goes back — across a retry too, where what is
# already in the store is no longer expected and the total must stay stable.
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
pj=$here/../progress.jq
log=$here/nix-internal.log
command -v jq >/dev/null || { echo "progress-test: needs jq on PATH" >&2; exit 2; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT

pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }

read_log() {   # read_log <file> [carried] [floor] → the summary lines
  jq -nrR --argjson carried "${2:-0}" --argjson floor "${3:-0}" -f "$pj" < "$1"
}
# never_back <file> <field>: that field never goes down from one line to the next
never_back() { awk -v f="$2" 'NR > 1 && $f + 0 < prev { bad = 1 } { prev = $f + 0 } END { exit bad }' "$1"; }
field() { awk -v f="$2" '{ v = $f } END { print v }' "$1"; }

# ── the whole log ──────────────────────────────────────────────────────────
read_log "$log" > "$t/all"
is "the last line: the bar at 97, every byte down, both builds, nix done" "$(tail -n1 "$t/all")" "97 1979683 1979683 2 3 done 1979683"
said=$(sed -n 's/.*these 2 paths will be fetched (\([0-9.]*\) MiB download.*/\1/p' "$log")
mib=$(awk -v b="$(field "$t/all" 3)" 'BEGIN { printf "%.1f", b / 1048576 }')
is "the bytes expected are what nix itself announced (${said} MiB on the wire)" "$mib" "$said"
if never_back "$t/all" 1; then ok "the bar never goes back"; else bad "the bar went back"; fi
if never_back "$t/all" 2; then ok "the bytes downloaded never go back"; else bad "the bytes downloaded went back"; fi
phases=$(awk '{ print $6 }' "$t/all" | uniq | tr '\n' ' ')
is "the phases, in order and never back" "$phases" "prepare download build done "
first_dl=$(awk '$6 == "download" { print $1; exit }' "$t/all")
is "the download starts the bar at 10 (0–10 is the connection and the preparation)" "$first_dl" 10
last_dl=$(awk '$6 == "download" { v = $1 } END { print v }' "$t/all")
is "every byte down: 85 (the download is 10–85)" "$last_dl" 85
grep -q ' 1 [0-9]* build' "$t/all" && ok "the builds are counted one by one" || bad "no line with one build done"

# ── a retry: the first try cut half-way through the second download ────────
# (Try 1: toilet whole, figlet cut at 1064951 of 1260416 bytes — the network
# went. Try 2: what nix then does: figlet alone is expected, toilet is in the
# store; made from the same recorded events, toilet's taken out.)
n=$(grep -n '"fields":\[1064951,1260416,0,0\]' "$log" | head -1 | cut -d: -f1)
head -n "$n" "$log" > "$t/try1.log"
read_log "$t/try1.log" > "$t/try1"
last1=$(tail -n1 "$t/try1")
is "try 1, cut: both downloads counted as they stood, the whole one kept" "$(cut -d' ' -f2,3,7 <<< "$last1")" "1784218 1979683 719267"
toilet=$(grep -o '"id":[0-9]*,"level":0,"parent":0,"text":"","type":108' "$log" | head -1 | sed 's/"id":\([0-9]*\).*/\1/')
ids=$(grep -F "\"fields\":[\"/nix/store/16q35h3nisi5059ixnrjxmgyrbj8akr3-toilet-0.3\"" "$log" | grep -o '"id":[0-9]*' | cut -d: -f2 | sort -u)
nar=$(grep -F '1jfrirl7d4clia1p040xmxjgacfchf7kppdcghfpicpv9lcgzpgh' "$log" | grep -o '"id":[0-9]*' | cut -d: -f2 | sort -u)
pat=$(printf '"id":%s[,}]\n' $ids $nar $toilet | sort -u)
grep -v -E -f <(printf '%s\n' "$pat") "$log" \
  | sed -e 's/"fields":\[101,1979683\]/"fields":[101,1260416]/' -e 's/"fields":\[101,719267\]/"fields":[101,0]/' > "$t/try2.log"
carried=$(cut -d' ' -f7 <<< "$last1"); floor=$(cut -d' ' -f1 <<< "$last1")
read_log "$t/try2.log" "$carried" "$floor" > "$t/try2"
# (The MB are shown from the download on; before it, "Preparing".)
is "try 2: the total shown is the same as try 1's (what is in the store is carried, not expected again)" \
  "$(awk '$6 != "prepare" { print $3 }' "$t/try2" | sort -u | tr '\n' ' ')" "1979683 "
low=$(awk -v f="$floor" '$1 + 0 < f { print; exit }' "$t/try2")
is "try 2: the bar never shows less than try 1 reached ($floor)" "$low" ""
if never_back "$t/try2" 1; then ok "try 2: the bar never goes back"; else bad "try 2: the bar went back"; fi
is "try 2: done, every byte" "$(tail -n1 "$t/try2" | cut -d' ' -f1-3,6)" "97 1979683 1979683 done"

# ── what is not an event is nothing ────────────────────────────────────────
{ echo "update: ab12 → cd34"; echo '@nix {"action":"start","id":1,'; echo '@nix [1,2]'; echo '@nix "x"'
  echo 'warning: Git tree is dirty'; head -c 300 "$log"; echo; } > "$t/noise.log"
cat "$t/noise.log" "$log" > "$t/noisy.log"
read_log "$t/noisy.log" > "$t/noisy"
is "lines that are not nix's events, and broken ones, change nothing" "$(tail -n1 "$t/noisy")" "$(tail -n1 "$t/all")"

# ── nothing to download: the bar moves on the builds alone ──────────────────
grep -v -E '"type":(100|101|108)[,}]' "$log" | grep -v '"type":106' > "$t/builds.log"
read_log "$t/builds.log" > "$t/builds"
is "builds only: nothing expected on the wire, the bar still ends at 97" "$(tail -n1 "$t/builds" | cut -d' ' -f1,3,6)" "97 0 done"
if never_back "$t/builds" 1; then ok "builds only: the bar never goes back"; else bad "builds only: the bar went back"; fi

# ── a whole system, as the first start's r2 builds it ───────────────────────
# nix-r2.log: the candidate ISO's step 5d (2026-12-24, row u2: BIOS, 4 GB, the
# floor; `update --as-installed` under nixos-rebuild), its events thinned to
# what this reader reads (text left out; a result repeated as it was, and the
# copyPath byte counts it never reads, dropped). nixos-rebuild's evaluation
# realises FIRST — nothing to download, nothing built — and that stop pinned
# the bar at 97 "done" for the whole build after it: 28 MB and 377 builds,
# 6 minutes at 97 %.
read_log "$here/nix-r2.log" > "$t/r2"
first_done=$(awk '$6 == "done" { print NR; exit }' "$t/r2")
is "r2: \"done\" only once the build's own realise ends (the last line)" "$first_done" "$(wc -l < "$t/r2")"
is "r2: the last line: 97, its 28 MB down, its builds, done" "$(tail -n1 "$t/r2")" "97 28886036 28886036 376 377 done 28886036"
moves=$(awk '$6 == "download" || $6 == "build" { print $1 }' "$t/r2" | sort -un | wc -l)
[ "$moves" -ge 50 ] && ok "r2: the bar moves through the download and the builds ($moves steps)" || bad "r2: the bar barely moves ($moves steps)"
early=$(awk 'NR <= 5 { print $1 }' "$t/r2" | sort -un | tail -n1)
is "r2: the evaluation's empty realise leaves the bar at its start" "$early" 10
if never_back "$t/r2" 1; then ok "r2: the bar never goes back"; else bad "r2: the bar went back"; fi

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
