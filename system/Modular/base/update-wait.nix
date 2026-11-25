# base/update-wait — WHEN THE UPDATES WAIT.
#
# Two reasons an update that runs by itself does not start. Both are the
# owner's, and neither can keep a computer from its updates for good.
#
#   A HOLD. `update hold` (Controls → Updates → Hold updates): for two weeks
#   nothing updates by itself — not Standard at night, not the browser
#   between Standard's versions. For the days when nothing may change: a
#   tournament, a show, a thesis due on Friday. It ENDS BY ITSELF, so a hold
#   that was forgotten never leaves a computer behind; `update hold off` ends
#   it sooner; and an update the owner ASKS for (`update`, Update now) goes
#   ahead all the same. One length, no dial: a hold is a yes or a no.
#
#   THE OWNER IS BUSY. A game or a film fills the screen. The dock says so —
#   a file in the session's runtime folder, touched every half minute while
#   it lasts and the screen is on — and a job that has not started waits for
#   it to end. (A build is niced and idle-class already; on a small computer,
#   in the middle of a game, even that is felt.) BOUNDED: a job that has
#   waited three days goes ahead anyway, so a program in the session that
#   says "busy" for ever delays an update and never prevents it.
#
# What root reads of the session is one fact — a plain file is there and was
# touched in the last two minutes. Nothing in it is read, no link is
# followed, and the worst a program can do with it is the three days.
#
#   AND A JOB ALREADY UNDER WAY when the game starts gives way to it:
#   `golem-yield`, started by the job beside itself, puts it on idle
#   processor time for as long as the owner is busy. Never frozen: systemd
#   will not freeze a running one-shot, and a frozen build would keep its
#   locks for the whole game.
{ config, pkgs, lib, ... }:

let
  hasDesktop = config.services.greetd.enable or false;
  owner = config.standard.owner;
  holdDays = 14;
  busyMostDays = 3;
  inherit (import ./update-wait-commands.nix {
    inherit pkgs lib owner hasDesktop holdDays busyMostDays;
    # (A machine that imports this without the diary keeps none.)
    diary = if config.standard ? diary then config.standard.diary.command else null;
  })
    hold held busy waitBusy yield;
in
{
  options.standard.update = {
    holdCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = hold;
      description = "golem-update-hold on|off: root's half of `update hold`.";
    };
    heldCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = held;
      description = "golem-update-held: answers 0 (and prints the hold's end) while the owner holds the updates.";
    };
    waitBusyCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = waitBusy;
      description = "golem-wait-busy: waits while a game or a film fills the owner's screen (three days at most).";
    };
    yieldCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = yield;
      description = "golem-yield UNIT [WEIGHT]: while it runs, UNIT works on idle processor time whenever the owner is busy.";
    };
    holdDays = lib.mkOption {
      type = lib.types.int;
      internal = true;
      readOnly = true;
      default = holdDays;
      description = "How long `update hold` holds the updates, in days.";
    };
  };

  config = {
    # On the system PATH: the browser's lane and `update` call them by name.
    environment.systemPackages = [ hold held busy waitBusy yield ];

    # `update hold` / `update hold off`. Two jobs with nothing to say but
    # their name, so the owner may start them without a password where
    # there is a desktop (desktop/care.nix), as Update now is.
    systemd.services.golem-update-hold = {
      description = "Hold Standard's own updates for two weeks (update hold)";
      restartIfChanged = false;
      serviceConfig = { Type = "oneshot"; ExecStart = "${hold}/bin/golem-update-hold on"; };
    };
    systemd.services.golem-update-release = {
      description = "End the hold on Standard's updates (update hold off)";
      restartIfChanged = false;
      serviceConfig = { Type = "oneshot"; ExecStart = "${hold}/bin/golem-update-hold off"; };
    };
  };
}
