#!/usr/bin/env bash
# test/trial.sh — A NEW VERSION ON TRIAL (boot/trial.nix, boot/trial-command.nix),
# driven on a made-up machine: three system versions, a boot menu, GRUB's
# environment (the real grub-editenv), the kept versions as links. What the
# command is handed in place of the machine's (test/trial-world.nix): its places
# under /tmp/trial-world, a desktop that is "up" while a file says so, and a
# nix-env that only moves the profile's link. GRUB's own half (the menu code)
# is the VM's to show; here GRUB is played by setting its variable by hand.
#
#   nix build .#checks.x86_64-linux.machine-trial      # the flake's check
#
# It gives itself a world as test/update.sh does: a user + mount namespace with
# a root of its own, so the command runs with its real paths.
set -u
CMD=$1 TOOLS=$2
if [ -z "${GOLEM_TRIAL_TEST_INNER:-}" ]; then
  me=$(readlink -f "$0")
  exec "$TOOLS/bin/unshare" -r -m "$TOOLS/bin/env" GOLEM_TRIAL_TEST_INNER=1 GOLEM_TRIAL_TEST_SELF="$me" "$TOOLS/bin/bash" "$me" "$@"
fi
if [ "$GOLEM_TRIAL_TEST_INNER" = 1 ]; then
  export PATH="$TOOLS/bin"
  root=$(mktemp -d)
  mount -t tmpfs tmpfs "$root"
  mkdir -p "$root"/{nix,proc,dev,tmp,run,work}
  mount --rbind /nix "$root/nix"; mount --rbind /proc "$root/proc"; mount --rbind /dev "$root/dev"
  cp "$GOLEM_TRIAL_TEST_SELF" "$root/work/trial.sh"
  exec chroot "$root" "$TOOLS/bin/env" GOLEM_TRIAL_TEST_INNER=2 "$TOOLS/bin/bash" /work/trial.sh "$CMD" "$TOOLS"
fi
export PATH="$TOOLS/bin"
W=/tmp/trial-world
trial="$CMD/bin/golem-trial"

pass=0; fail=0
is() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; echo "     got:  $2"; echo "     want: $3"; fi; }
has() { if [[ $2 == *"$3"* ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; echo "     in:   $2"; echo "     want: $3"; fi; }
env_of() { grub-editenv "$W/boot/grub/grubenv" list 2>/dev/null | sort | tr '\n' ' '; }

# ── the made-up machine ─────────────────────────────────────────────────────
# Versions A (started, good), B (new), C (newer still); each says its revision
# and writes down a `switch-to-configuration boot` into the calls.
mkdir -p "$W"/{sys,profiles,boot/grub,state,notes}
for v in A B C; do
  mkdir -p "$W/sys/$v/sw/bin" "$W/sys/$v/bin"
  rev=$(printf '%s' "$v" | sha1sum | cut -c1-40)
  printf '#!%s\n[ "$1" = --configuration-revision ] && echo %s\n' "$TOOLS/bin/bash" "$rev" > "$W/sys/$v/sw/bin/nixos-version"
  printf '#!%s\necho "boot %s" >> %s/calls\n' "$TOOLS/bin/bash" "$v" "$W" > "$W/sys/$v/bin/switch-to-configuration"
  chmod +x "$W/sys/$v/sw/bin/nixos-version" "$W/sys/$v/bin/switch-to-configuration"
  eval "rev_$v=$rev"
done
ln -s "$W/sys/A" "$W/profiles/system-1-link"
ln -s "$W/sys/B" "$W/profiles/system-2-link"
ln -s system-2-link "$W/profiles/system"
ln -s "$W/sys/A" "$W/booted"
ln -s "$W/sys/A" "$W/current"
cat > "$W/boot/grub/grub.cfg" <<'EOF'
menuentry "Start Standard" --class nixos --unrestricted {
}
submenu "Previous Versions" --class submenu {
  menuentry "Gen 2 - 2026-12-18" --class nixos --unrestricted {
  }
  menuentry "Gen 1 - 2026-12-17" --class nixos --unrestricted {
  }
}
EOF
# (A start: the version started is also the one running, until a switch.)
boot_into() { ln -sfn "$W/sys/$1" "$W/booted"; ln -sfn "$W/sys/$1" "$W/current"; }
grub_starts() { grub-editenv "$W/boot/grub/grubenv" set golem_trial=tried; }   # what GRUB's code does at a start

# ── T1: a rebuild made B the next start: it is armed ────────────────────────
out=$("$trial" arm 2>&1); rc=$?
is "T1: arm" "$rc" 0
is "T1: GRUB's environment: tried once, and the way back named as the menu does" "$(env_of)" "golem_back=Previous Versions>Gen 1 - 2026-12-17 golem_trial=new "
is "T1: the trial written down" "$(sed -n 's/^new=//p' "$W/state/trial") $(sed -n 's/^back=//p' "$W/state/trial")" "$W/sys/B $W/sys/A"
has "T1: it says what happens" "$out" "tries the new version once"

# ── T2: GRUB started B; its desktop is not up yet ───────────────────────────
grub_starts; boot_into B
out=$("$trial" check 2>&1); rc=$?
is "T2: not settled yet (2)" "$rc" 2
is "T2: …the trial still stands" "$(env_of)" "golem_back=Previous Versions>Gen 1 - 2026-12-17 golem_trial=tried "

# ── T3: B's desktop is up: B stays ──────────────────────────────────────────
touch "$W/desktop-up"
out=$("$trial" check 2>&1); rc=$?
is "T3: settled" "$rc" 0
is "T3: GRUB's environment is clean again" "$(env_of)" ""
is "T3: no trial written down" "$([ -e "$W/state/trial" ] && echo there || echo gone)" gone
has "T3: it says so" "$out" "came up: it stays"
is "T3: nothing was held, the profile not moved" "$(cat "$W/state/held-revisions" 2>/dev/null)|$(readlink "$W/profiles/system")" "|system-2-link"
rm -f "$W/desktop-up"

# ── T4: C is built; C never comes up; GRUB goes back to B ───────────────────
ln -s "$W/sys/C" "$W/profiles/system-3-link"; ln -sfn system-3-link "$W/profiles/system"
sed -i 's|^submenu "Previous Versions" --class submenu {|&\n  menuentry "Gen 3 - 2026-12-19" --class nixos --unrestricted {\n  }|' "$W/boot/grub/grub.cfg"
"$trial" arm > /dev/null 2>&1
is "T4: armed with B as the way back" "$(env_of)" "golem_back=Previous Versions>Gen 2 - 2026-12-18 golem_trial=new "
grub_starts                 # GRUB tried C…
boot_into B                 # …C hung; the next start found `tried` and booted golem_back
: > "$W/calls"
out=$("$trial" check 2>&1); rc=$?
is "T4: settled" "$rc" 0
is "T4: C is held" "$(cat "$W/state/held-revisions")" "$rev_C"
is "T4: …with the time it was held" "$([ -s "$W/state/held-at/$rev_C" ] && echo dated)" dated
is "T4: the profile goes back to B for good" "$(readlink "$W/profiles/system")" "system-2-link"
is "T4: …and B's boot menu is written" "$(cat "$W/calls")" "boot B"
is "T4: GRUB's environment is clean again" "$(env_of)" ""
is "T4: the owner is told why" "$(grep -c '^why=trial$' "$W/notes/rolled-back") $(sed -n 's/^from=//p' "$W/notes/rolled-back")" "1 $rev_C"
has "T4: it says so" "$out" "did not come up"

# ── T5: the next start is what runs: no trial ───────────────────────────────
"$trial" arm > /dev/null 2>&1
is "T5: newest = running: nothing armed" "$(env_of)|$([ -e "$W/state/trial" ] && echo there)" "|"

# ── T6: the running version is not in the menu: no trial, said ──────────────
ln -sfn system-3-link "$W/profiles/system"
sed -i '/Gen 2 - 2026-12-18/,+1d' "$W/boot/grub/grub.cfg"
out=$("$trial" arm 2>&1); rc=$?
is "T6: arm says why there is none, and is not a failure" "$rc $(env_of)" "0 "
has "T6: …in words" "$out" "is in the boot menu"
sed -i 's|^submenu "Previous Versions" --class submenu {|&\n  menuentry "Gen 2 - 2026-12-18" --class nixos --unrestricted {\n  }|' "$W/boot/grub/grub.cfg"

# ── T7: a start chosen by hand while a trial waits (GRUB never tried it) ────
"$trial" arm > /dev/null 2>&1
out=$("$trial" check 2>&1); rc=$?
is "T7: left for the next start" "$rc $(env_of)" "0 golem_back=Previous Versions>Gen 2 - 2026-12-18 golem_trial=new "
has "T7: …and said" "$out" "the trial waits"

# ── T8: the watch at a start: the new version runs, its desktop never comes ─
grub_starts; boot_into C
out=$("$trial" watch 2>&1); rc=$?
is "T8: the watch gives up without failing" "$rc" 0
has "T8: …and says the next start goes back" "$out" "the next start goes back"
is "T8: the trial stands for that next start" "$(env_of)" "golem_back=Previous Versions>Gen 2 - 2026-12-18 golem_trial=tried "

# ── T9: held once, not twice ────────────────────────────────────────────────
boot_into B
"$trial" check > /dev/null 2>&1
is "T9: C is held once" "$(grep -c "^$rev_C$" "$W/state/held-revisions")" 1

# ── T10: a trial with nothing written down: GRUB's stray variables go ───────
grub-editenv "$W/boot/grub/grubenv" set golem_trial=tried golem_back=x
rm -f "$W/state/trial"
"$trial" check > /dev/null 2>&1
is "T10: stray variables cleared" "$(env_of)" ""

# ── T11: the submenu's name is the menu's own ───────────────────────────────
# (A name that is not there would send GRUB to the first entry: the new
# version again.)
sed -i 's|^submenu "Previous Versions"|submenu "Versiones anteriores"|' "$W/boot/grub/grub.cfg"
boot_into B; ln -sfn system-3-link "$W/profiles/system"
"$trial" arm > /dev/null 2>&1
is "T11: the way back named with the submenu as written" "$(env_of)" "golem_back=Versiones anteriores>Gen 2 - 2026-12-18 golem_trial=new "
"$trial" disarm
# …and an entry that is under no submenu is not a way back.
sed -i 's|^submenu "Versiones anteriores" --class submenu {||' "$W/boot/grub/grub.cfg"
out=$("$trial" arm 2>&1)
is "T11: no submenu: no trial" "$(env_of)" ""

# ── T12: the started version fell out of the menu; the running one is in it ─
# (Three versions made in one start — app installs, switched to live.)
cat > "$W/boot/grub/grub.cfg" <<'EOF'
menuentry "Start Standard" --class nixos --unrestricted {
}
submenu "Previous Versions" --class submenu {
  menuentry "Gen 3 - 2026-12-19" --class nixos --unrestricted {
  }
  menuentry "Gen 2 - 2026-12-18" --class nixos --unrestricted {
  }
}
EOF
boot_into A; ln -sfn "$W/sys/B" "$W/current"; ln -sfn system-3-link "$W/profiles/system"
"$trial" arm > /dev/null 2>&1
is "T12: the way back is the version running now" "$(env_of)|$(sed -n 's/^back=//p' "$W/state/trial")" "golem_back=Previous Versions>Gen 2 - 2026-12-18 golem_trial=new |$W/sys/B"
# …and the started one when it is in the menu after all.
sed -i 's|^submenu "Previous Versions" --class submenu {|&\n  menuentry "Gen 1 - 2026-12-17" --class nixos --unrestricted {\n  }|' "$W/boot/grub/grub.cfg"
"$trial" arm > /dev/null 2>&1
is "T12: the started version first, when it is there" "$(sed -n 's/^back=//p' "$W/state/trial")" "$W/sys/A"
"$trial" disarm
ln -sfn "$W/sys/A" "$W/current"

echo "trial: $pass passed, $fail failed"
[ "$fail" = 0 ]
