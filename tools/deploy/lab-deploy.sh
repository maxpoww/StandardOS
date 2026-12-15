#!/usr/bin/env bash
# lab-deploy.sh — put a newer Standard on an INSTALLED lab laptop, without
# compiling on it. For machines of the /etc/nixos layout (every install from
# the 26.12 USB on): root's checkout of Standard in /etc/nixos/standard, its
# git data in /var/lib/golem/golem.git. Run ON THE DEV BOX:
#
#     tools/deploy/lab-deploy.sh root@192.168.1.85            # GitHub's main
#     tools/deploy/lab-deploy.sh root@192.168.1.85 37bd631    # a commit on main
#
# The recipe that put 37bd631 on the ASUS and the MacBook Air on 2026-12-13,
# about two minutes each, written down:
#
#   1. HERE: the laptop's /etc/nixos as it is (all but standard/), Standard at
#      the commit beside it (git archive) with its .golem-rev, and that
#      folder's system built on the dev box — what the laptop would build
#      itself, only fast.
#   2. The system copied to the laptop (`nix copy --no-check-sigs`: the dev
#      box's build is signed by no key the laptop trusts; root takes it).
#   3. On the laptop, root's checkout fast-forwarded to the commit (fetched
#      from GitHub's main) and .golem-rev written. FIRST, before the running
#      system is touched: a checkout that cannot move stops the deploy here,
#      instead of leaving a new system over an old folder (the nightly update
#      would then build the folder's version back).
#   4. The copied system made current: `nix-env --set` on the system profile
#      and `switch-to-configuration switch`.
#   5. `rebuild switch`: the laptop's own build of its own folder. It differs
#      from step 1's only in the source's store path, so nothing compiles.
#   Steps 4 and 5 run under systemd-run: a dropped SSH must not stop a
#   switch half way. In a first session whose account is still to be renamed
#   (base/users.nix) a switch is refused: the system is staged for the next
#   start instead, and the laptop says so.
#
# NO golem-bless. That was the old layout's seal (lab-pull.sh, 2026-10-01: a
# pull without it and every dock install was refused). This layout has no
# seal: machine/apps.nix installs without one, and machine/check.nix checks
# that no golem-bless is there. If a machine has one anyway, it is run.
#
# After it: the laptop's nightly update says it is ahead of stable, nothing to
# take, until stable catches up. The dock restarts (home-manager); Hyprland's
# plugin is loaded at session start, so a new waveview needs a new session or
# `hyprctl plugin unload/load`, as the owner. Look first whether someone is at
# the laptop (the script shows who is logged in) or another session is
# deploying to it.
#
#   GOLEM_REPO=…        the Golem repository the commit is read from
#                       (default ~/Golem; only read: fetch and archive)
#   GOLEM_SSH_CONFIG=…  an ssh config (-F) for the laptop, e.g. one with its
#                       own known_hosts: a reinstalled laptop has a new key
#   NIX=…               the nix to use (default: nix on PATH)
#
# The machines of the OLD layout (Standard in /home/<owner>/Golem) are
# refused: lab-pull.sh is theirs.
set -euo pipefail

usage() { echo "usage: lab-deploy.sh [user@]host [commit]   (from the dev box; commit: default GitHub's main)" >&2; exit 2; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
case $1 in -h | --help) usage ;; esac
target=$1
want=${2:-origin/main}
repo=${GOLEM_REPO:-$HOME/Golem}
nix=${NIX:-nix}
say() { printf 'lab-deploy: %s\n' "$*"; }
die() { printf 'lab-deploy: %s\n' "$*" >&2; exit 1; }

ssh_opts=(-o BatchMode=yes -o ConnectTimeout=10)
[ -z "${GOLEM_SSH_CONFIG:-}" ] || ssh_opts=(-F "$GOLEM_SSH_CONFIG" "${ssh_opts[@]}")
# shellcheck disable=SC2029  # (the command line is the laptop's to run)
on() { ssh "${ssh_opts[@]}" "$target" "$@"; }
nixc() { "$nix" --extra-experimental-features 'nix-command flakes' "$@"; }

# ── the commit: on GitHub's main, for the laptop fetches it from there ──────
[ -d "$repo" ] || die "no Golem repository at $repo (GOLEM_REPO)"
git -C "$repo" fetch -q origin main || die "could not fetch main from GitHub into $repo"
commit=$(git -C "$repo" rev-parse --verify -q "$want^{commit}") || die "$repo has no commit '$want'"
git -C "$repo" merge-base --is-ancestor "$commit" origin/main \
  || die "${commit:0:12} is not on GitHub's main: the laptop fetches the commit from there — push it first"

# ── the laptop: of this layout, and not busy ───────────────────────────────
# (One question over SSH; its answer is one word, then what the laptop is.)
probe=$(on 'bash -s' <<'EOS'
if [ "$(id -u)" != 0 ]; then echo not-root; exit 0; fi
if [ -f /etc/nixos/standard/flake.nix ] && [ -d /var/lib/golem/golem.git ] && [ -f /etc/nixos/flake.nix ]; then
  if pgrep -f 'nixos-rebuild|golem-rebuild|switch-to-configuration|/bin/update( |$)' >/dev/null 2>&1; then echo busy; else echo etc-nixos; fi
elif ls -d /home/*/Golem >/dev/null 2>&1; then echo home-golem
else echo none
fi
cat /etc/machine-id
echo "$(cat /proc/sys/kernel/hostname): its folder says Standard $(cut -c1-12 /etc/nixos/standard/.golem-rev 2>/dev/null), it runs $(nixos-version --configuration-revision 2>/dev/null | cut -c1-12)"
who | awk '{print "  logged in: " $1 " " $2 " since " $3 " " $4}'
EOS
) || die "$target did not answer over SSH (ssh ${ssh_opts[*]} $target)"
layout=$(sed -n 1p <<< "$probe")
case $layout in
  etc-nixos) ;;
  home-golem) die "$target is of the OLD layout (Standard in /home/<owner>/Golem): tools/deploy/lab-pull.sh is for it" ;;
  not-root) die "$target: log in as root (root@host), the deploy is root's work" ;;
  busy) die "$target is rebuilding or updating right now — not on top of it" ;;
  *) die "$target has no /etc/nixos/standard (and no /home/*/Golem): not a Standard of either layout" ;;
esac
[ "$(sed -n 2p <<< "$probe")" != "$(cat /etc/machine-id 2>/dev/null)" ] \
  || die "$target is this machine — the dev box is not a lab laptop"
say "$(sed -n '3,$p' <<< "$probe")"
say "deploying Standard ${commit:0:12} ($(git -C "$repo" log -1 --format=%s "$commit"))"

# ── 1. its folder, here, with Standard at the commit, built ─────────────────
work=$(mktemp -d "${TMPDIR:-/tmp}/lab-deploy.XXXXXX")
trap 'rm -rf "$work"' EXIT
on 'tar -C /etc/nixos --exclude=./standard -cf - .' | tar -C "$work" -xf - \
  || die "could not read $target's /etc/nixos"
mkdir "$work/standard"
git -C "$repo" archive "$commit" | tar -C "$work/standard" -xf -
printf '%s\n' "$commit" > "$work/standard/.golem-rev"
say "building its system here…"
# (path: on this small folder, never on a checkout: see README.)
top=$(nixc build --no-link --print-out-paths \
  "path:$work#nixosConfigurations.default.config.system.build.toplevel") \
  || die "its folder with Standard ${commit:0:12} does not build here — nothing was changed on $target"
say "built $top"

# ── 2. the system, copied ──────────────────────────────────────────────────
NIX_SSHOPTS="${ssh_opts[*]}" nixc copy --no-check-sigs --to "ssh-ng://$target" "$top" \
  || die "could not copy the system to $target — nothing was changed there"
say "copied"

# ── 3–5. on the laptop, as root ────────────────────────────────────────────
on "bash -s -- $commit $top" <<'EOS'
set -euo pipefail
commit=$1 top=$2
export PATH=/run/wrappers/bin:/run/current-system/sw/bin:$PATH
host=$(cat /proc/sys/kernel/hostname)
say() { printf 'lab-deploy (%s): %s\n' "$host" "$*"; }
die() { printf 'lab-deploy (%s): %s\n' "$host" "$*" >&2; exit 1; }
g() { git --git-dir=/var/lib/golem/golem.git --work-tree=/etc/nixos/standard "$@"; }
unit=golem-lab-deploy-$(date +%s)
# A unit's last lines, when it failed.
told() { journalctl -u "$1" -o cat --no-pager -n 30 >&2 || true; }

# 3. root's checkout at the commit, first.
g rev-parse -q --verify HEAD >/dev/null \
  || die "root's checkout has no history yet (the first update brings it: run 'update' here first) — nothing was changed"
g fetch -q origin main || die "could not fetch main from GitHub — nothing was changed"
# (The commit itself, not FETCH_HEAD: main may have moved since the build.)
g merge --ff-only -q "$commit" \
  || die "root's checkout cannot fast-forward to ${commit:0:12} (an edit of root's, or another branch): see 'git -C /etc/nixos/standard status' — nothing was changed"
[ "$(g rev-parse HEAD)" = "$commit" ] || die "root's checkout is at $(g rev-parse HEAD), not $commit"
printf '%s\n' "$commit" > /etc/nixos/standard/.golem-rev
say "root's checkout is at ${commit:0:12}"

# 4. the system built on the dev box, current now.
nix-env -p /nix/var/nix/profiles/system --set "$top"
rm -f /run/golem-owner-waits
if systemd-run --unit="$unit-switch" --collect --no-ask-password --quiet --service-type=exec --wait \
     "$top/bin/switch-to-configuration" switch; then
  say "switched to $top"
elif [ -e /run/golem-owner-waits ]; then
  rm -f /run/golem-owner-waits
  "$top/bin/switch-to-configuration" boot
  say "the account is renamed at a restart (first session): the system is staged for the next start"
else
  told "$unit-switch"
  die "the switch failed (journalctl -u $unit-switch); its folder already says ${commit:0:12}: 'rebuild switch' tries again"
fi

# 5. its own build of its own folder.
if ! systemd-run --unit="$unit-rebuild" --collect --no-ask-password --quiet --service-type=exec --wait \
     --setenv=PATH=/run/wrappers/bin:/run/current-system/sw/bin rebuild switch; then
  told "$unit-rebuild"
  die "rebuild switch failed (journalctl -u $unit-rebuild); the system from the dev box stays"
fi
say "rebuilt from its own folder"

# The old layout's seal, where a machine still has it (this layout has none).
if command -v golem-bless >/dev/null 2>&1; then golem-bless; fi

say "now: $(readlink /run/current-system) · Standard $(cut -c1-12 /etc/nixos/standard/.golem-rev) · $(systemctl --failed --no-legend 2>/dev/null | wc -l) failed units"
EOS
say "done: $target is on Standard ${commit:0:12}. (The plugin: a new session, or hyprctl plugin unload/load as the owner.)"
