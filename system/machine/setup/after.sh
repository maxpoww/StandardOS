#!/usr/bin/env bash
# setup/after.sh — golem-setup.service's ExecStopPost: the screen's main
# process ENDED. Ended well (a restart asked for, a hand-over done), or the
# machine shutting down (it said so in $RUN/stopping): nothing to do. Ended
# any other way — the orchestrator itself crashed — and the build is still
# not finished: rung 3, the desktop of today and the build in the background
# (golem-first-boot.service), so the machine is never left at a black tty.
set -u
RUN=${GOLEM_SETUP_RUN:-/run/golem-setup}
VAR=${GOLEM_SETUP_VAR:-/var/lib/golem}

if [ "${SERVICE_RESULT:-success}" = success ] || [ -e "$RUN/stopping" ]; then
  rm -f "$RUN/active"
  exit 0
fi
rm -f "$RUN/active"
[ -e "$VAR/first-boot.pending" ] || exit 0
echo "golem-setup: the screen ended (${SERVICE_RESULT:-?}, ${EXIT_CODE:-?} ${EXIT_STATUS:-?}): the desktop, the build in the background" >&2
: > "$VAR/setup.handed-over"
golem-diary "Could not finish setting up this computer yet" -- job=setup ok=no why="It finishes by itself in the background" || true
systemctl start --no-block golem-first-boot.service
exit 0
