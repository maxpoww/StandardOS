# machine/first-boot — THE ONE-TIME CONVERGENCE of a machine of the
# /etc/nixos layout. (The twin of base/first-boot.nix, which says at length
# why it exists.)
#
# An installed Standard boots a system that was BAKED on the medium and copied
# as it is: generic — the broad "boots on anything" initrd, the medium's own
# account, hostname and language — because nothing is ever built on the
# target during the install (a 2 GB machine cannot). The machine's own
# answers and measured hardware are already in /etc/nixos; this builds them,
# once, online and behind the owner's first session:
#
#   update --converge     the newest Standard of the branch, merged into
#                               root's copy (/etc/nixos/standard), and this
#                               machine's own system built from the folder —
#                               even when there is no newer version
#
# `boot`, not `switch`: the new system starts at the next restart (the
# account is renamed to the owner's then, base/users.nix).
#
# Only where the INSTALLER asked for it: it leaves
# /var/lib/golem/first-boot.pending, and the run that succeeds removes it. A
# machine built any other way (a rebuild from its folder) has no such file
# and never runs this. A run that does not finish leaves the file and is never
# a dead end: a download dropped half-way is tried again in the same run once
# the network is back (three tries), and no network or three tries that did
# not finish mean another run in an hour — the next start runs it too.
# Proven on its own script: checks.first-boot-retry (machine/test).
#
# WHERE THE FIRST START'S SCREEN IS ON (machine/setup-screen.nix: the
# medium's bake), the screen builds this before any desktop and this job runs
# only when the screen hands the machine to the desktop (its timer is off
# there). Either way a finished build leaves /var/lib/golem/first-boot.built,
# and the start that is this machine's own system says so in the diary:
# golem-setup-finished, on every system of this layout (setup/finished.sh).
{ config, lib, pkgs, ... }:

let
  pending = "/var/lib/golem/first-boot.pending";
  golemWaitOnline = import ../Modular/base/wait-online.nix pkgs;
  # (Built on the machine, never in the update cache: a trivial script, its
  # copy by runCommandLocal — machine/setup-screen.nix, localOnly, says why.)
  finished = let script = pkgs.writeShellScriptBin "golem-setup-finished" ''
    export PATH=${lib.makeBinPath ([ pkgs.coreutils pkgs.gnused ] ++ lib.optional (config.standard ? diary) config.standard.diary.command)}:$PATH
    exec ${pkgs.bash}/bin/bash ${./setup/finished.sh} "$@"
  ''; in pkgs.runCommandLocal "golem-setup-finished" { } "cp -r ${script} $out";
in
{
  # THE START THAT KNOWS (setup/finished.sh): the build after an install is
  # done and this is the machine's own system (the diary's line), or the new
  # system did not come up and this is the installer's again.
  systemd.services.golem-setup-finished = {
    description = "Golem first boot: the machine's own system started (or the trial went back)";
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    before = [ "golem-setup.service" ];
    unitConfig.ConditionPathExists = "/var/lib/golem/first-boot.built";
    restartIfChanged = false;
    serviceConfig = { Type = "oneshot"; ExecStart = "${finished}/bin/golem-setup-finished"; };
  };

  systemd.timers.golem-first-boot = {
    description = "Golem first boot, shortly after the start";
    wantedBy = [ "timers.target" ];
    timerConfig.OnBootSec = "30s";
  };

  systemd.services.golem-first-boot = {
    description = "Golem first boot: build this machine's own system from /etc/nixos (once)";
    # Started by its TIMER, never by a boot target: a oneshot wanted by
    # multi-user.target holds every target after it, graphical.target too,
    # and the first session sat on a black screen for the whole rebuild
    # (2026-09-26, and again 2026-10-01).
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    unitConfig.ConditionPathExists = pending;
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "infinity";   # a whole first build on a slow disk
      # The owner is using the machine meanwhile: stay out of the way, and
      # do not start until the desktop is up (base/quiet-login).
      Nice = 19;
      IOSchedulingClass = "idle";
      # …and the processor time nobody else wants (base/update-wait.nix).
      Slice = "golem.slice";
      ExecStartPre = lib.optional (config.standard ? quietLogin) "${config.standard.quietLogin}/bin/golem-quiet-login";
      # 75 = not finished yet (no network, or three tries that did not
      # finish): again in an hour.
      RestartForceExitStatus = "75";
      RestartSec = "1h";
    };
    # (The programs by name, from the path: checks.first-boot-retry runs this
    # same script with them stood in for.)
    path = [ config.standard.machine.updateCommand golemWaitOnline finished pkgs.coreutils ];
    script = ''
      set -uo pipefail   # no -e: each try is judged below, and only a finished build removes the file
      # A download dropped half-way (the Wi-Fi gone for a moment, a cache host
      # that did not answer) is not the build failing: what came down stays in
      # the store, and the next try goes on from there. Until 2026-12-16 a drop
      # left this run failed, and the computer on the installer's system,
      # until someone restarted it.
      tries=3
      for n in $(seq 1 "$tries"); do
        golem-wait-online || exit 75   # no network for 15 minutes: again in an hour
        echo "first-boot: building this machine's own system (its answers, its measured hardware)… try $n of $tries"
        if update --converge; then
          # (What was built, for the next start to say: setup/finished.sh.)
          golem-setup-finished --built background
          rm -f ${lib.escapeShellArg pending}
          echo "first-boot: done; this machine's own system starts at the next restart."
          exit 0
        fi
        echo "first-boot: try $n of $tries did not finish" >&2
        if [ "$n" -lt "$tries" ]; then sleep 60; fi
      done
      echo "first-boot: not finished after $tries tries: again in an hour" >&2
      exit 75
    '';
  };
}
