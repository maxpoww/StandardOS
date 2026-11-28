# The legacy stack's Bluetooth (standardModules): the same leaf every install
# runs (census-gated on standard.hardware.hasBluetooth, blueman's applet off,
# the dock's agent, bnep naming + firewall, reaching done by the dock).
{ ... }:

{
  imports = [ ./Modular/desktop/bluetooth.nix ];
}
