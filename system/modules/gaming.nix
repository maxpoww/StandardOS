# modules/gaming — Gaming: stores and launchers, performance tools, game
# streaming, emulators, free games.
#
# PLUMBING (the module is on): what every game on this computer assumes,
# whichever store it came from.
#   · 32-bit graphics: Windows games and older Linux ones are 32-bit
#     (GolemModules.md §4.1; the NixOS manual, "Steam").
#   · The controllers' and VR headsets' device rules (hardware.steam-hardware:
#     Valve's udev rules — a DualSense, a Switch Pro pad, a Steam Controller
#     reach the session through hidraw). An Xbox pad on a cable or Bluetooth
#     works with the kernel's own driver; the out-of-tree xone/xpadneo drivers
#     are for the wireless dongle and for rumble quirks, need nothing here to
#     play, and are left out.
#   · GameMode's daemon and its polkit rules (GolemModules.md §4.1).
#
# PROGRAM SETUP is keyed on the installed program, so a game store dragged
# into the grid gets the same system as one switched on here.
{ config, lib, pkgs, ... }:

let
  m = import ./lib.nix { inherit lib; };
  inherit (m.scope config) has any on;

  # (Names as lib.getName gives them: RetroArch with its cores is its own,
  # PPSSPP is its SDL build.)
  stores = [ "steam" "lutris" "heroic" "bottles" ];
  sunshinePort = config.services.sunshine.settings.port or 47989;
  emulators = [ "retroarch" "retroarch-with-cores" "dolphin-emu" "pcsx2" "rpcs3" "cemu" "ppsspp-sdl" ];
in
{
  imports = [
    (m.mkModule {
      id = "gaming";
      description = "Gaming: stores and launchers, performance tools, game streaming, emulators, free games.";
    })
  ];

  # A LIST NEVER HANDS OUT A CAPABILITY (review, 2026-11-25). Sunshine's KMS
  # capture wants CAP_SYS_ADMIN, which NixOS gives through a wrapper anyone
  # may run. Sunshine comes from the owner's app list — a line any program
  # running as the owner can write — and runs the commands its own, owner-
  # written, configuration names: with the wrapper, that line was a road to
  # acting as root with no password. So the capability is the MACHINE's to
  # give (root's configuration), never a list's: without it Sunshine
  # captures through the compositor, as any screen recorder does.
  options.standard.gaming.sunshineKmsCapture = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Give Sunshine CAP_SYS_ADMIN for KMS screen capture. Off by default and
      settable only in the machine's own configuration: the app list that
      brings Sunshine is the owner's to write, and must not be able to hand
      out a capability.
    '';
  };

  config = lib.mkMerge [
    (lib.mkIf (on "gaming") {
      hardware.graphics.enable32Bit = true;
      hardware.steam-hardware.enable = true;
      programs.gamemode.enable = true;
    })

    {
      # Steam is a system program on NixOS: its 32-bit runtime and its udev
      # rules come with the module. Its ports for Remote Play and for local
      # transfers are below: open only at home.
      programs.steam = lib.mkIf (has "steam") { enable = true; };
      # Controllers and VR headsets are let through to the session — for the
      # emulators too, which read the same pads (a DualSense through hidraw).
      hardware.steam-hardware.enable = lib.mkIf (any (stores ++ emulators)) true;
      # Windows games and old Linux ones are 32-bit: they need 32-bit graphics.
      hardware.graphics.enable32Bit = lib.mkIf (any stores) true;
      # GameMode's daemon needs its polkit rules to be allowed to do anything.
      programs.gamemode.enable = lib.mkIf (any (stores ++ [ "gamemode" ])) true;
      # Gamescope, system-wide (the launch option `gamescope -- %command%`
      # finds it from any store). WITHOUT its nice capability on purpose:
      # programs.gamescope.capSysNice makes a setcap wrapper, and a wrapper
      # with capabilities cannot start inside Steam's own sandbox — the one
      # place most people run it.
      programs.gamescope.enable = lib.mkIf (has "gamescope") true;
      # Sunshine makes input devices (its udev rules and uinput come with
      # the service) and captures the screen — through the compositor, unless
      # the machine's configuration gives it KMS capture (the option above).
      # (Moonlight, the other end, is only its program.) Its ports are below.
      services.sunshine = lib.mkIf (has "sunshine") {
        enable = true;
        capSysAdmin = config.standard.gaming.sunshineKmsCapture;
      };

      # OPEN ONLY AT HOME (base/home-network.nix): a game streamed to the
      # television, a library copied from the PC in the next room. On a
      # network the owner did not mark as home these stay shut — the NixOS
      # modules' own openFirewall would open them on every network.
      # Steam's are Valve's (the lists of nixpkgs' programs.steam: Remote
      # Play, peer discovery, local transfers); Sunshine's follow its port
      # (nixpkgs' services.sunshine: −5, 0, +1, +21 · +9, +10, +11, +13, +21).
      standard.homePorts.tcp =
        lib.optionals (has "steam") [ 27036 27037 27040 ]
        ++ lib.optionals (has "sunshine") (map (o: sunshinePort + o) [ (-5) 0 1 21 ]);
      standard.homePorts.udp =
        lib.optionals (has "steam") [ 27036 10400 10401 ]
        ++ lib.optionals (has "sunshine") (map (o: sunshinePort + o) [ 9 10 11 13 21 ]);
      standard.homePorts.udpRanges = lib.optional (has "steam") { from = 27031; to = 27035; };
      # Dolphin's own device rules (its package ships them): the GameCube
      # controller adapter and Wii remotes on USB, opened without root.
      services.udev.packages = lib.optional (has "dolphin-emu") pkgs.dolphin-emu;
    }
  ];
}
