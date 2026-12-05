# desktop/hyprland — the Wayland compositor, stage 1's floor (spec.md: the
# desktop stage, applied by rebuild). Ported from the fat system/configuration.nix
# desktop block: programs.hyprland (uwsm + xwayland), the xkb sinks XWayland
# clients read, uinput for the virtual gamepad, and the desktop-only groups the
# owner gains at this stage.
#
# THE SPLIT: this is the SYSTEM half of the compositor. Hyprland's own config —
# keybinds, monitors, the OPTIONS bar / plugin wiring — lives in the home layer's
# hyprland.lua (home-manager), which arrives with its own desktop leaf. Enabling
# the program here is what makes the uwsm session unit exist for greeter.nix.
{ config, lib, ... }:

{
  # Standard's patched Hyprland (square-top titlebar seam, vfr-hold, swipe-one-
  # empty, a gesture crash fix): see hyprland-overlay.nix. flake.nix builds
  # the waveview plugin against the SAME overlay, so their ABIs match.
  nixpkgs.overlays = [ (import ./hyprland-overlay.nix) ];

  programs.hyprland = {
    enable = true;
    withUWSM = true;          # greetd launches hyprland-uwsm.desktop (see greeter.nix)
    xwayland.enable = true;   # X11 clients under XWayland
  };

  # THE SESSION GUARD: a live `nixos-rebuild switch` never stops or restarts
  # uwsm's session skeleton. Each of these units embeds store paths (uwsm,
  # util-linux), so a nixpkgs bump marks them "changed", and each propagates
  # into wayland-session-shutdown.target: restarting any of them tears the
  # whole desktop down under the user (the dev box, 2026-09-07). Installs
  # switch LIVE from seam-update and from a dock install (waverunner-apply),
  # on a checkout the autoupdate may already have moved to a new lock — the
  # guard was only on the dev box until 2026-09-30 (parity P1 drift). The
  # changed unit files apply at the next logout or reboot, the one safe moment;
  # everything else still restarts live.
  systemd.user.units =
    let
      guard = {
        overrideStrategy = "asDropin";
        text = ''
          [Service]
          X-RestartIfChanged=false
        '';
      };
    in
    # (From NixOS 26.11 its uwsm module keeps these three itself — the same
    # rule, upstream's now — and a second definition collides: below.)
    lib.optionalAttrs (lib.versionOlder lib.trivial.release "26.11") {
      "wayland-session-bindpid@.service" = guard;
      # …and the compositor is the LAST thing oomd may put down: losing it is
      # the freeze oomd exists to prevent (base/nix.nix; the dock is spared
      # the same way, home/dock.nix).
      "wayland-wm@.service" = guard // {
        text = guard.text + "ManagedOOMPreference=avoid\n";
      };
      "wayland-wm-env@.service" = guard;
    } // {
      "wayland-session-waitenv.service" = guard;
      # The Hyprland portal's unit embeds the compositor package, so every
      # Hyprland rebuild restarted it mid-session and killed any screen share
      # in flight (both laptops, 2026-09-30). Same rule: the new one at login.
      "xdg-desktop-portal-hyprland.service" = guard;
    };
  # NixOS 26.11: the three session units are guarded by its uwsm module
  # (restartIfChanged = false, no default PATH); Standard adds only the
  # compositor's place with oomd.
  systemd.user.services."wayland-wm@" = lib.mkIf (lib.versionAtLeast lib.trivial.release "26.11") {
    serviceConfig.ManagedOOMPreference = "avoid";
  };

  # THE SESSION BUS cannot run out of file descriptors. dbus-broker-launch
  # keeps the user manager's soft limit of 1024, one descriptor per
  # connection plus a pidfd per peer, and when a new connection cannot be
  # accepted the broker EXITS — uwsm then takes the whole session down
  # (the dev box, 2026-10-14 06:22, three days up: "sockopt_get_peerpidfd:
  # Too many open files", greetd closed the session, the compositor went
  # with it, Max had to reboot). Raised to what the hard limit allows. (The unit
  # is reloaded, not restarted, on a live switch: NixOS's X-ReloadIfChanged.)
  systemd.user.services.dbus-broker.serviceConfig.LimitNOFILE = "65536:524288";

  # THREE keyboard sinks, not interchangeable (fat config's lesson): the TTY
  # reads console.keyMap (base/console.nix), XWayland clients read
  # services.xserver.xkb (here), and Hyprland's native input reads NEITHER — it
  # has its own block in hyprland.lua. Setting only two leaves the session on us.
  # From the installer's one keyboard answer (standard.keyboard).
  services.xserver = {
    enable = true;
    xkb = {
      layout  = lib.mkDefault config.standard.keyboard.layout;
      variant = lib.mkDefault config.standard.keyboard.variant;
      options = lib.mkDefault config.standard.keyboard.options;
      model   = lib.mkDefault config.standard.keyboard.model;
    };
  };

  # A virtual gamepad: games read evdev directly (no Wayland gamepad protocol),
  # so uinput is how a controller reaches them. The owner joins uinput + adbusers
  # at the desktop stage — extraGroups MERGES with base/users.nix's stage-0 set
  # (networkmanager/wheel/video/input); membership is picked up on a fresh login.
  hardware.uinput.enable = true;
  users.users.${config.standard.owner}.extraGroups = [ "uinput" "adbusers" ];
}
