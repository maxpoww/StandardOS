# desktop/polkit-agent — the administrator's password, asked in a window.
#
# When an app asks the system for something only an administrator may do —
# GNOME Disks formatting a stick, mounting a disk that is not removable, an
# app's own "unlock" — polkit asks the session's AGENT to get the owner's
# password. Standard had none: every such request was refused at once, and
# the app gave no word of why ("Not authorized").
#
# Max, 08-Dec-2026 (decision 5 of the six-day plan): Hyprland's own agent
# (hyprpolkitagent) now; one in the shell's own material later. Written on
# 28-Oct for the iso-ready branch and never landed.
#
# The package ships its unit in share/systemd/user, where NixOS does not
# look, so it is declared here as the package declares it: a part of the
# graphical session. The agent is the pinned family's (0.1.3, Qt: the overlay
# and desktop/hyprland-055), the same on every NixOS release: 26.11's own
# (0.2.0) crashed instead of showing its window where there is no GPU buffer.
#
# PKEXEC STAYS (2026-12-08). An app asks for the administrator in one of two
# ways: over polkit's bus (disks, the network, systemd), or by running
# `pkexec` (GParted, an editor saving a system file, many installers'
# helpers). NixOS 26.11 no longer installs pkexec's setuid wrapper unless
# asked (security.polkit.enablePkexecWrapper: the program has had its
# holes); on 26.05 it is always there. Standard keeps it on both: without it
# the second kind of app gets "pkexec: not found" where the window should
# have come, and the jump to 26.11 would have taken away what every install
# has today. It asks for the owner's password through the agent above, like
# everything else; there is no passwordless road in it.
# (The switch itself is base/security.nix's: every Standard, desktop or not.)
{ pkgs, ... }:

{
  systemd.user.services.hyprpolkitagent = {
    description = "Standard: the window that asks for the administrator's password (polkit agent)";
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
    serviceConfig = {
      ExecStart = "${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent";
      Slice = "session.slice";
      Restart = "on-failure";
      TimeoutStopSec = "5sec";
    };
  };
}
