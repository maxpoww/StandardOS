#!/usr/bin/env bash
# test/finished-test.sh — HOW EACH START KNOWS (../finished.sh, golem-setup-
# finished): on made-up systems (directories standing for the installer's
# system and the built one, links for the profile and the booted system) with
# golem-diary stood in for.
#
#   bash system/machine/setup/test/finished-test.sh
#   (checks.setup-orchestrator runs it after orchestrator-test.sh)
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
fin=$here/../finished.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/gen1" "$T/gen2/sw/bin" "$T/gen3"
printf '#!%s\necho "$*" >> "$T/diary"\n' "$BASH" > "$T/bin/golem-diary"
printf '#!%s\necho 2222222222222222222222222222222222222222\n' "$BASH" > "$T/gen2/sw/bin/nixos-version"
chmod +x "$T/bin"/* "$T/gen2/sw/bin/nixos-version"
export T PATH="$T/bin:$PATH" GOLEM_SETUP_VAR=$T/var GOLEM_SETUP_PROFILE=$T/profile GOLEM_SETUP_BOOTED=$T/booted \
  GOLEM_SETUP_NOTICES=$T/notices

pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
there() { if [ -e "$1" ]; then echo there; else echo gone; fi; }
world() {   # world <booted> <profile>: a fresh /var/lib/golem
  rm -rf "$T/var" "$T/diary"; mkdir -p "$T/var/setup"
  ln -sfn "$T/$1" "$T/booted"; ln -sfn "$T/$2" "$T/profile"
}

# ── a build that finished, from the installer's system ─────────────────────
world gen1 gen2
: > "$T/var/first-boot.pending"
bash "$fin" --built r1
f=$(cat "$T/var/first-boot.built")
is "--built: names the built system, its version, how, and what was running" \
  "$(sed -n 's/^\(system\|rev\|rung\|from\)=//p' "$T/var/first-boot.built" | tr '\n' ' ')" \
  "$T/gen2 2222222222222222222222222222222222222222 r1 $T/gen1 "

# ── the next start is the built system ─────────────────────────────────────
ln -sfn "$T/gen2" "$T/booted"; echo 3 > "$T/var/setup.tries"; echo x > "$T/var/setup/nix.log"
mkdir -p "$T/notices"; date +%s > "$T/notices/setup-later"   # (a hand-over's notice, before it finished)
: > "$T/var/first-boot.pending"   # (its removal lost to a power cut)
bash "$fin"
is "the machine's own system started: the diary's line" "$(cat "$T/diary" 2>/dev/null)" \
  "Finished setting up this computer -- job=setup why=Your own system started"
is "…the build's note, a stale pending file and the setup's own files gone" \
  "$(there "$T/var/first-boot.built") $(there "$T/var/first-boot.pending") $(there "$T/var/setup.tries") $(there "$T/var/setup")" "gone gone gone gone"
is "…and the hand-over's notice gone: nothing is left to finish" "$(there "$T/notices/setup-later")" gone
bash "$fin"
is "…and a start after it says nothing more" "$(wc -l < "$T/diary")" 1

# ── a newer system than the built one (the nightly update came first) ──────
world gen1 gen2; bash "$fin" --built background; ln -sfn "$T/gen3" "$T/booted"
bash "$fin"
is "a start of a newer system: the same line" "$(grep -c 'Finished setting up' "$T/diary" 2>/dev/null)" 1

# ── the new system never came up: the trial started the installer's again ──
world gen1 gen2; bash "$fin" --built r1
bash "$fin"   # (booted is still gen1)
is "back on the installer's system: no diary line" "$(there "$T/diary")" gone
is "…the screen is not shown again, the note is gone" "$(there "$T/var/setup.handed-over") $(there "$T/var/first-boot.built")" "there gone"

# ── nothing was built: nothing to say ──────────────────────────────────────
world gen1 gen1
bash "$fin"
is "no first-boot.built: nothing" "$(there "$T/diary") $(ls "$T/var")" "gone setup"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
