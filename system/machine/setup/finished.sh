#!/usr/bin/env bash
# setup/finished.sh — golem-setup-finished: HOW EACH START KNOWS the first
# start's build is done (proyectos/pantalla-terminando-de-instalar.md §2.11).
# On EVERY system of the /etc/nixos layout (machine/first-boot.nix), so the
# machine's own system — which never carries the screen — still reads it.
#
#   golem-setup-finished --built <how>   after a build that finished (the
#                                        screen's worker, or the background
#                                        job): /var/lib/golem/first-boot.built
#                                        names what was built and what was
#                                        running then
#   golem-setup-finished                 at a start where that file exists:
#
#   - this start is NOT the system that was running when it was built (the
#     built one, or one newer): "Finished setting up this computer" in the
#     diary, and the setup's own files gone — a stale first-boot.pending too
#     (its removal lost to a power cut; the screen cannot show here anyway).
#   - this start IS the system that was running then (the installer's): the
#     new one never came up and the trial went back (boot/trial.nix says so
#     itself). The screen is not shown again (setup.handed-over); the desktop
#     of that system starts, and the nightly update tries the held version
#     again after its week.
set -u
VAR=${GOLEM_SETUP_VAR:-/var/lib/golem}
PROFILE=${GOLEM_SETUP_PROFILE:-/nix/var/nix/profiles/system}
BOOTED=${GOLEM_SETUP_BOOTED:-/run/booted-system}
NOTICES=${GOLEM_SETUP_NOTICES:-/var/lib/golem-notices}
built=$VAR/first-boot.built

if [ "${1:-}" = --built ]; then
  sys=$(readlink -f "$PROFILE")
  rev=$("$sys/sw/bin/nixos-version" --configuration-revision 2>/dev/null || true)
  printf 'system=%s\nrev=%s\nrung=%s\nfrom=%s\nat=%s\n' "$sys" "$rev" "${2:-}" "$(readlink -f "$BOOTED")" "$(date +%s)" > "$built.tmp" \
    && mv -f "$built.tmp" "$built"
  exit 0
fi

[ -f "$built" ] || exit 0
sys=$(sed -n 's/^system=//p' "$built" | head -n1)
from=$(sed -n 's/^from=//p' "$built" | head -n1)
now=$(readlink -f "$BOOTED")

if [ -n "$from" ] && [ "$now" = "$from" ] && [ "$now" != "$sys" ]; then
  echo "golem-setup-finished: this start is the system the build was made from: the new one did not come up, and the trial went back" >&2
  : > "$VAR/setup.handed-over"
  rm -f "$built"
  exit 0
fi

golem-diary "Finished setting up this computer" -- job=setup why="Your own system started" || true
rm -f "$built" "$VAR/first-boot.pending" "$VAR/setup.tries" "$VAR/setup.progress" "$VAR/setup.deferred" "$VAR/setup.handed-over" \
  "$NOTICES/setup-later"   # (a hand-over's notice: there is nothing left to finish)
rm -rf "$VAR/setup"
echo "golem-setup-finished: this machine's own system started ($now)" >&2
exit 0
