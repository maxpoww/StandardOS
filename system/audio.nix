# The legacy stack's sound (standardModules): the same leaf every install
# runs, so the two can never drift apart again — Bluetooth's music-only roles,
# the codec list and "no pause on disconnect" lived on here after the modular
# copy had them (the study "Bluetooth in Standard", 2026-11-28).
{ ... }:

{
  imports = [ ./Modular/desktop/audio.nix ];
}
