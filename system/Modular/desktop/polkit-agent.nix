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
# graphical session. Its program is libexec/hyprpolkitagent in NixOS 26.05
# (0.1.3, Qt) and in 26.11 (0.2.0, Hyprland's own toolkit) alike.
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
