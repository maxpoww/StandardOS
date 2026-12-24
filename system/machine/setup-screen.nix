# machine/setup-screen — "FINISHING THE INSTALLATION" (proyectos/pantalla-
# terminando-de-instalar.md; Max, 13-Dec: "no puede fallar").
#
# After the installer's restart, before any desktop, a screen in the
# installer's look on tty1 builds this machine's own system (the same
# `update --converge` as ever), restarts by itself, and the first login is
# the owner's own system: their account, the computer's name, their
# language, their time, their apps. Three units, so that neither drawing nor
# a restart of the screen touches the build:
#
#   golem-setup.service        the orchestrator (setup/run.sh), root, on
#                              tty1, BEFORE greetd: the desktop waits for it.
#                              Its child is the screen (setup/screen.sh).
#   golem-setup-build.service  the build (setup/worker.sh): one try of a
#                              rung, started and stopped by the orchestrator,
#                              never by a target or a timer
#   (golem-first-boot.service  the background job of today: only when the
#                              screen hands the machine to the desktop)
#
# OFF BY DEFAULT, turned on only by the install medium's bake (flake.nix,
# mkBakedEntry): a machine's own systems (gen-2 on, built from /etc/nixos)
# never carry the screen. Only where the installer asked for the build
# (/var/lib/golem/first-boot.pending), and never again once it handed the
# machine over (setup.handed-over): with either condition false the unit is
# skipped at once and greetd starts as it always did.
#
# While the screen runs, multi-user.target and graphical.target stay
# "activating" — on purpose: the machine has not finished starting. (The
# background job of first-boot.nix avoids exactly that; here it is the
# point.) Golem's background jobs are held meanwhile (/run/golem-setup/active):
# the nightly update, Seam's lane, the store's collection and its check would
# take the rebuild lock or the disk from under the build.
{ config, lib, pkgs, ... }:

let
  cfg = config.standard.setup;
  run = "/run/golem-setup";
  pending = "/var/lib/golem/first-boot.pending";
  handedOver = "/var/lib/golem/setup.handed-over";
  active = "!${run}/active";
  desktop = config.services.greetd.enable or false;
  owner = config.standard.owner;
  golemSay = pkgs.callPackage ../i18n/golem-say.nix { };
  # BUILT ON THE MACHINE, NEVER IN THE UPDATE CACHE (max-4c, 2026-12-23: a
  # version's cache is one GitHub release, ~990 files, and 34c79c7's took
  # 941). These are the medium's systems' own small scripts. writeShellScript
  # and its kin do say allowSubstitutes = false, but they are structured-
  # attribute derivations now, and nix 2.34's `derivation show` puts those
  # attributes beside `env`, where updates/lane/select.py (the INSTALLED
  # lane's copy) does not look: it counted each script, and the source file
  # each names, as a piece to upload (measured with cache-count.sh). So the
  # script is copied once more by runCommandLocal, whose allowSubstitutes is
  # in `env`: the copy is what the system carries, the original only a build
  # input. A script is written locally in no time.
  localOnly = drv: pkgs.runCommandLocal drv.name { } "cp -r ${drv} $out";
  # The owner's language: the settings.json the installer seeded in the
  # account this system has (/etc/golem/owner), as the greeter reads it.
  ownerSettings = "${config.users.users.${owner}.home}/.config/golem/settings.json";

  screen = localOnly (pkgs.writeShellScript "golem-setup-screen" ''
    export PATH=${lib.makeBinPath [ golemSay pkgs.bash pkgs.coreutils pkgs.gnused pkgs.util-linux ]}
    export GOLEM_SETTINGS=${lib.escapeShellArg ownerSettings}
    exec ${pkgs.bash}/bin/bash ${./setup/screen.sh}
  '');
  places = {
    GOLEM_SETUP_RUN = run;
    GOLEM_SETUP_VAR = "/var/lib/golem";
  };
  plymouth = "${config.boot.plymouth.package}/bin/plymouth";
  # The code the screen shares with the installer (setup/clock.sh, net.sh,
  # power.sh, wifi.sh): run.sh is in the store as a file of its own, so it
  # is told where they are.
  setupLib = localOnly (pkgs.linkFarm "golem-setup-lib"
    (map (n: { name = "${n}.sh"; path = ./setup + "/${n}.sh"; }) [ "clock" "net" "power" "wifi" ]));

  # THE BUILD, ONE ENTRY FOR TWO CALLERS: golem-setup-build.service at the
  # first start, and the installer, which runs it inside the new system
  # before its one restart (Installer/preinstall/install.nix, 5d;
  # setup/install-build.sh). The same program and the same PATH either way.
  buildCommand = localOnly (pkgs.writeShellScriptBin "golem-setup-build" ''
    # (The unit's PATH as it was: its own entries and what NixOS adds to
    # every unit — findutils, systemd.)
    export PATH=${lib.makeBinPath [ config.standard.machine.updateCommand pkgs.jq pkgs.coreutils pkgs.findutils pkgs.gnugrep pkgs.gnused config.systemd.package ]}
    exec ${pkgs.bash}/bin/bash ${./setup/worker.sh} "$@"
  '');

  # R3'S NOTICE (the design's "a diary line and a notice"): the screen handed
  # the machine to the desktop (setup/run.sh later_notice, setup/after.sh);
  # the owner's session says so once, in the diary's own words. The
  # notification server's id of it is kept as "seen" (checks.setup-vm, ladder).
  # Said once someone is there to show it: the dock's notification server
  # comes up after the session does (greeter.nix's return notice).
  laterNote = "/var/lib/golem-notices/setup-later";
  laterNotice = localOnly (pkgs.writeShellScript "golem-setup-later-notice" ''
    [ -f ${laterNote} ] || exit 0
    seen="''${XDG_STATE_HOME:-$HOME/.local/state}/golem/setup-later-seen"
    if [ -f "$seen" ] && [ "$seen" -nt ${laterNote} ]; then exit 0; fi
    for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
      ${config.systemd.package}/bin/busctl --user status org.freedesktop.Notifications >/dev/null 2>&1 && break
      ${pkgs.coreutils}/bin/sleep 1
    done
    id=$(${pkgs.libnotify}/bin/notify-send -p -a Golem "$(${golemSay}/bin/golem-say "Could not finish setting up this computer yet")" \
      "$(${golemSay}/bin/golem-say "It finishes by itself in the background")") || exit 1
    ${pkgs.coreutils}/bin/mkdir -p "''${seen%/*}"
    printf '%s\n' "$id" > "$seen"
  '');
in
{
  options.standard.setup = {
    screen.enable = lib.mkEnableOption ''
      the "Finishing the installation" screen: at the first start after an
      install, this machine's own system is built on tty1, before any
      desktop, and the machine restarts into it (the medium's bake turns it
      on; a machine's own systems never carry it)'';
    buildCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = buildCommand;
      description = "golem-setup-build: one try of the first start's build (setup/worker.sh), as the unit and the installer run it.";
    };
    notBefore = lib.mkOption {
      type = lib.types.int;
      default = 0;
      description = ''
        A clock earlier than this (seconds since 1970) is wrong: the time
        the medium's Standard was committed. The screen sets a clock that
        is behind it forward (NTP, or a plain HTTP Date), never earlier.
      '';
    };
  };

  config = lib.mkIf cfg.screen.enable (lib.mkMerge [
    {
      systemd.services.golem-setup = {
        description = "Standard: finishing the installation (the screen on tty1)";
        wantedBy = [ "multi-user.target" ];
        before = [ "greetd.service" ];
        # NOT after network-online.target (NetworkManager-wait-online) nor
        # time-sync.target (up to 5 min, base/clock.nix): the screen shows
        # those waits itself, with their cause and their action.
        after = [ "systemd-vconsole-setup.service" "NetworkManager.service" "local-fs.target"
                  "plymouth-start.service" "systemd-user-sessions.service" ];
        conflicts = [ "getty@tty1.service" ];
        unitConfig.ConditionPathExists = [ pending "!${handedOver}" ];
        restartIfChanged = false;
        path = [
          config.systemd.package config.networking.networkmanager.package config.nix.package
          pkgs.curl pkgs.jq pkgs.bash pkgs.coreutils pkgs.gnugrep
          pkgs.gnused pkgs.gawk pkgs.util-linux pkgs.findutils pkgs.procps
        ] ++ lib.optional (config.standard ? diary) config.standard.diary.command
          ++ lib.optional (config.standard.trialBoot.enable or false) config.standard.trialBoot.command;
        environment = places // {
          GOLEM_SETUP_SCREEN = "${screen}";
          GOLEM_SETUP_PROGRESS = "${./setup/progress.jq}";
          GOLEM_SETUP_NOT_BEFORE = toString cfg.notBefore;
          GOLEM_SETUP_LIB = "${setupLib}";
          TERM = "linux";
        };
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "infinity";
          # The console made black (the menu that came back, boot/plymouth),
          # then Plymouth leaves — nothing else quits it where greetd runs —
          # and the first console is shown. ("-": none of it keeps the screen
          # from starting.)
          ExecStartPre =
            lib.optional (config.standard ? plymouth) "-${config.standard.plymouth.blankConsoles}"
            ++ lib.optional config.boot.plymouth.enable "-${plymouth} quit --retain-splash"
            ++ [ "-${pkgs.kbd}/bin/chvt 1" ];
          ExecStart = "${pkgs.bash}/bin/bash ${./setup/run.sh}";
          # Ended any other way than well: the desktop, the build in the
          # background (setup/after.sh).
          ExecStopPost = "${pkgs.bash}/bin/bash ${./setup/after.sh}";
          StandardInput = "tty-force";
          StandardOutput = "tty";
          StandardError = "journal";
          TTYPath = "/dev/tty1";
          TTYReset = true;
          TTYVHangup = true;
          TTYVTDisallocate = true;
          # The screen is never what the memory runs out on: the build is.
          OOMScoreAdjust = -900;
          ManagedOOMPreference = "omit";
        };
      };

      systemd.services.golem-setup-build = {
        description = "Standard: finishing the installation (the build)";
        unitConfig.ConditionPathExists = pending;
        restartIfChanged = false;
        environment = places;
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "infinity";
          TimeoutStopSec = "90s";
          KillMode = "control-group";
          # No desktop to stay out of the way of (first-boot.nix's Nice 19
          # and idle I/O protected the owner's session): with bfq on a
          # spinning disk the idle class starves behind any reader.
          Nice = 0;
          IOSchedulingClass = "best-effort";
          # An out-of-memory kill in the build ends the unit as one
          # (Result=oom-kill): the orchestrator tries once more, one build at
          # a time.
          OOMPolicy = "stop";
          ExecStart = "${buildCommand}/bin/golem-setup-build";
        };
      };

      # The installer finds it here, in the system it just installed.
      environment.systemPackages = [ buildCommand ];

      # The background job of today is only the hand-over's (run.sh starts
      # it): no timer.
      systemd.timers.golem-first-boot.enable = false;

      # GOLEM'S BACKGROUND JOBS ARE HELD while the screen runs: the nightly
      # update would take the rebuild lock for up to 2 h, the collection
      # would take the paths an interrupted try downloaded.
      systemd.services.golem-autoupdate.unitConfig.ConditionPathExists = [ active ];
      systemd.services.nix-gc.unitConfig.ConditionPathExists = [ active ];
      systemd.services.golem-store-check.unitConfig.ConditionPathExists = [ active ];
    }
    (lib.mkIf desktop {
      # The desktop waits for the screen (a screen that was skipped is no wait).
      systemd.services.greetd.after = [ "golem-setup.service" ];
      # Seam's lane rebuilds and switches, 10 min after the start.
      systemd.services.seam-update.unitConfig.ConditionPathExists = [ active ];
      # The hand-over's notice, in the owner's session.
      systemd.user.services.golem-setup-later-notice = {
        description = "Standard: say that the installation finishes in the background";
        wantedBy = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        serviceConfig = { Type = "oneshot"; ExecStartPre = "${pkgs.coreutils}/bin/sleep 15"; ExecStart = "${laterNotice}"; };
      };
    })
  ]);
}
