#!/usr/bin/env bash
# setup/worker.sh — THE BUILD of the "Finishing the installation" screen
# (golem-setup-build.service): ONE try of the rung the orchestrator chose
# (run.sh writes $RUN/rung, and $RUN/options), never started by a target or
# a timer. Its progress goes to $VAR/setup/nix.log (golem-rebuild's
# GOLEM_REBUILD_LOG), its exit code to $RUN/worker.rc.
#
#   r1  update --converge, from the newest version's published pieces only
#   r2  update --as-installed
#
# Only a finished build removes the pending file (first-boot.nix's rule), and
# it leaves first-boot.built: what was built, and what was running then, which
# the next start reads (finished.sh, the same file golem-setup-finished
# --built writes for the background job).
set -u
RUN=${GOLEM_SETUP_RUN:-/run/golem-setup}
VAR=${GOLEM_SETUP_VAR:-/var/lib/golem}
PROFILE=${GOLEM_SETUP_PROFILE:-/nix/var/nix/profiles/system}
BOOTED=${GOLEM_SETUP_BOOTED:-/run/booted-system}
log=$VAR/setup/nix.log
rcf=$RUN/worker.rc
rm -f "$rcf"
done_() { local rc=$?; printf '%s\n' "$rc" > "$rcf.tmp" && mv -f "$rcf.tmp" "$rcf"; }
trap done_ EXIT
trap 'exit 143' TERM

rung=$(cat "$RUN/rung" 2>/dev/null || echo r1)
# nix's settings for this build alone (nixos-rebuild runs nix with this
# environment): a download that hangs is a retry after 90 s, not 300; after
# an out-of-memory kill, one build at a time on one core. Never --fallback:
# a failed download is not answered by compiling.
conf="stalled-download-timeout = 90"
if grep -qx lowmem "$RUN/options" 2>/dev/null; then conf+=$'\nmax-jobs = 1\ncores = 1'; fi
export NIX_CONFIG="$conf${NIX_CONFIG:+$'\n'$NIX_CONFIG}"
install -d -m 700 "$VAR/setup"
[ -f "$log" ] || : > "$log"
export GOLEM_REBUILD_LOG=$log

rc=0
case $rung in
  r2) echo "setup: building this machine's own system as it was installed" >&2
      update --as-installed || rc=$? ;;
  *)  echo "setup: building this machine's own system, the newest version" >&2
      GOLEM_REBUILD_NEED_CACHE=published update --converge || rc=$? ;;
esac

# nix's own errors, for the journal (the log holds the events too).
if [ "$rc" != 0 ]; then
  { grep -v '^@nix ' "$log" | tail -n 20
    grep '^@nix {"action":"msg","level":0' "$log" | tail -n 5 | sed 's/^@nix //' | jq -r '.msg' 2>/dev/null
  } >&2
fi

if [ "$rc" = 0 ]; then
  sys=$(readlink -f "$PROFILE")
  rev=$("$sys/sw/bin/nixos-version" --configuration-revision 2>/dev/null || true)
  printf 'system=%s\nrev=%s\nrung=%s\nfrom=%s\nat=%s\n' "$sys" "$rev" "$rung" "$(readlink -f "$BOOTED")" "$(date +%s)" > "$VAR/first-boot.built.tmp"
  mv -f "$VAR/first-boot.built.tmp" "$VAR/first-boot.built"
  rm -f "$VAR/first-boot.pending"
  echo "setup: built $sys; it starts at the restart" >&2
fi
exit "$rc"
