# airplane-key — the airplane key's command (airplane-key.sh says what it does;
# hypr binds/keys.lua binds XF86RFKill to it). Before it nothing bound the key.
#
# Its own small tools come with it (runtimeInputs). nmcli and bluetoothctl stay
# the session's: they speak to the daemons this system runs, and a machine
# without Bluetooth has neither the radio nor the tool.
{ pkgs, lib, ... }:

let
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
    text = builtins.readFile ./airplane-key.sh;
  };
in
{
  home.packages = [ (lib.hiPrio airplaneKey) ];
}
