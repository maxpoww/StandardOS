# airplane-key — the airplane key's command, and the Wi-Fi key's
# (`airplane-key wifi`; airplane-key.sh says what they do; hypr
# binds/keys.lua binds XF86RFKill and XF86WLAN to them). Before it nothing
# bound either key.
#
# Its own small tools come with it (runtimeInputs). nmcli and bluetoothctl stay
# the session's: they speak to the daemons this system runs, and a machine
# without Bluetooth has neither the radio nor the tool. The dock's command is
# the Hyprland binds' own (hyprland.nix's `ctl`): on the PATH on an install,
# the live checkout's on the dev box.
{ config, pkgs, lib, ... }:

let
  dockCtl =
    if config.standard.home.devCheckout then "/home/max/launcher/target/debug/waverunner-ctl" else "waverunner-ctl";
  airplaneKey = pkgs.writeShellApplication {
    name = "airplane-key";
    runtimeInputs = [ pkgs.coreutils pkgs.gawk pkgs.gnugrep pkgs.util-linux ];
    # Syntax only, as golem-say's: a style nit must never fail the owner's
    # rebuild. What it does is checked by running it (checks.airplane-key,
    # airplane-key-test.sh).
    checkPhase = ''
      runHook preCheck
      ${pkgs.stdenv.shellDryRun} "$target"
      runHook postCheck
    '';
    text = ''
      : "''${AIRPLANE_KEY_CTL:=${dockCtl}}"
    '' + builtins.readFile ./airplane-key.sh;
  };
in
{
  home.packages = [ (lib.hiPrio airplaneKey) ];
}
