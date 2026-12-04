# desktop/idle — the system half of "something happens on idle" (parity P11).
#
# The idle daemon (hypridle) and the lock screen (hyprlock) are the owner's,
# in the home layer (system/home/idle.nix): lock at 5 min, screen off at 6,
# suspend at 15, lock before any sleep. hyprlock authenticates the owner's
# password through PAM, so the system must know it as a PAM service — without
# this entry the lock screen can never be unlocked.
#
# THE POWER KEY (Max, 2026-11-03): a short press is the desktop's — the
# compositor binds it to the banner's power pills (hibernate, sleep, restart;
# system/home/hyprland.lua) — and logind leaves it alone; a long press (logind
# counts five seconds) powers off. logind's own short press was "poweroff": a
# brush of the Lenovo's key, which sits in the keyboard's top row, turned the dev
# box off on 2026-11-03 with nothing said. Where the firmware cuts the power
# itself sooner than five seconds, a long press is still off, only not clean.
#
# Two kernel drivers want the key, and whichever binds first owns it:
#   button             a "Power Button" keyboard: logind and the compositor
#                      above see the key go down and up.
#   tiny_power_button  sends a signal straight to systemd, nobody else sees it.
#                      Its signal was "power off now": on the test VM and the
#                      ASUS (6.18.57: `button` cannot take a fixed-feature button
#                      there, only tiny can) any press turned the machine off.
# So tiny's signal is SIGWINCH instead, which systemd turns into kbrequest.target
# (the console's Alt+↑ does the same), and that asks the owner's banner for the
# same pills. Tiny sees no release, so there a long press is the firmware's own.
{ config, lib, pkgs, ... }:

let
  owner = config.standard.owner;

  # kbrequest.target → the owner's banner shows the power pills. Not while the
  # screen is locked: the lock covers the banner, as the compositor's bind
  # does nothing then either.
  powerKey = pkgs.writeShellApplication {
    name = "golem-power-key";
    runtimeInputs = [ pkgs.procps pkgs.util-linux pkgs.coreutils ];
    text = ''
      uid=$(id -u ${owner}) || exit 0
      [ -S "/run/user/$uid/bus" ] || exit 0
      # (comm is cut at 15: a wrapped hyprlock is ".hyprlock-wrapp".)
      if pgrep -u "$uid" -x 'hyprlock|\.hyprlock-wrapp' >/dev/null; then exit 0; fi
      for ctl in /etc/profiles/per-user/${owner}/bin/waverunner-ctl /home/${owner}/launcher/target/debug/waverunner-ctl; do
        if [ -x "$ctl" ]; then
          exec runuser -u ${owner} -- env XDG_RUNTIME_DIR="/run/user/$uid" "$ctl" power
        fi
      done
    '';
  };

  # A HIBERNATION FORGETS THE PASSWORD TYPED SINCE THE START (2026-12-03, the
  # lock's security review of 2026-11-29, (a)). The phone ("Unlock this
  # computer") and a finger open the lock screen only once the password has
  # been typed since the computer started: the owner's mark for it lives in
  # the runtime dir, which a restart empties and a hibernation KEEPS. A laptop
  # taken hibernated is a laptop taken switched off: the password first.
  # Only the hibernation itself: a closed lid on an install is
  # suspend-then-hibernate (power/laptop.nix), and its suspend leg keeps the
  # mark (the owner's phone still opens a lid closed for lunch); systemd-sleep
  # runs this hook again for the leg that goes to disk, its
  # SYSTEMD_SLEEP_ACTION saying "hibernate". The lock screen up through it
  # loses the fingerprint at the wake (`lock --after-sleep`, home/idle.nix).
  lockForget = pkgs.writeShellScript "golem-lock-forget" ''
    [ "''${1:-}" = pre ] || exit 0
    case "''${SYSTEMD_SLEEP_ACTION:-''${2:-}}" in
      hibernate | hybrid-sleep)
        for f in /run/user/*/golem/password-since-start; do
          [ -e "$f" ] || continue
          ${pkgs.coreutils}/bin/rm -f -- "$f"
          echo "golem-lock-forget: a hibernation — $f forgotten (the password first at the wake)"
        done ;;
    esac
    exit 0
  '';
in
{
  security.pam.services.hyprlock = { };

  services.logind.settings.Login = {
    HandlePowerKey = lib.mkDefault "ignore";
    HandlePowerKeyLongPress = lib.mkDefault "poweroff";
    # Every sleep waits for the lock to be on the screen (hypridle's delay
    # inhibitor, home/idle.nix), but logind waits only this long: its 5 s
    # were less than a slow machine's lock start (the pictures, a moving
    # background), and the sleep came first — the wake showed the desktop
    # until the lock came (2026-12-03, the review's (d)). 15 s, at most:
    # hypridle lets go the moment the session is locked.
    InhibitDelayMaxSec = lib.mkDefault 15;
  };

  environment.etc."systemd/system-sleep/golem-lock-forget".source = lockForget;

  # 28 = SIGWINCH.
  boot.extraModprobeConfig = ''
    options tiny_power_button power_signal=28
  '';
  # Up for as long as its one service runs, so every press starts it again.
  systemd.targets.kbrequest = {
    description = "Golem: the power key, through the kernel's tiny power button driver";
    wants = [ "golem-power-key.service" ];
    unitConfig.StopWhenUnneeded = true;
  };
  systemd.services.golem-power-key = {
    description = "Golem: the power key asks the banner for its pills";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${powerKey}/bin/golem-power-key";
    };
  };
}
