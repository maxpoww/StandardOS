# desktop/bluetooth — stage 1. Ported verbatim from system/bluetooth.nix:
# rides the census (standard.hardware.hasBluetooth) — a machine confidently
# detected with no radio drops bluez entirely; undetected defaults to true
# (the conservatism rule).
#
# ONE BLUETOOTH PLACE (the study "Bluetooth in Standard: round 2", Q7,
# 2026-11-29): Blueman is no longer part of Standard — the dock's Bluetooth
# page does what it did. Whoever installs it as an app keeps it; its applet
# still never starts with the session (below).
{ config, lib, ... }:

{
  config = lib.mkIf config.standard.hardware.hasBluetooth {
    # Blueman stays installed (its manager window is there for whoever wants
    # it) but its applet no longer starts with the session. The applet
    # registers BlueZ's pairing agent and its file-transfer agent the moment
    # it starts, and there is one of each: the gear box's Bluetooth page then
    # could not receive files at all, and a pairing begun on a phone reached
    # the owner as a bare notification with nothing to press (found testing
    # the gear box, 2026-10-06). The dock answers both now.
    environment.etc."xdg/autostart/blueman.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Blueman Applet
      Hidden=true
    '';

    # The computer is visible to other devices only while its Bluetooth page
    # is open (the dock turns it on there and off again, at most 3 min).
    # JustWorksRepairing "confirm" (round 1's G4, safe since round 2's R1): a
    # known device that re-pairs (a reset headset) is ASKED through the dock's
    # agent, which takes it only with the Bluetooth page open and the owner's
    # yes; "never" had refused every re-pair outright.
    #
    # Bluetooth switched off STAYS off across restarts: the dock blocks the
    # radio (rfkill), systemd keeps the block and BlueZ never powers a
    # blocked adapter — AutoEnable below only powers one that is free.
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Enable = "Source,Sink,Media,Socket";
          Experimental = true;
          FastConnectable = true;
          DiscoverableTimeout = 180;
          JustWorksRepairing = "confirm";
        };
        Policy = {
          AutoEnable = true;
        };
      };
    };

    # A Bluetooth network link (bnep0: sharing this computer's internet with
    # a paired device, or using a phone's) keeps the name the kernel gave it.
    # The radio is a USB device on most laptops, so udev's predictable names
    # renamed bnep0 to enp0s20f0u10 a moment after BlueZ had put it in
    # NetworkManager's shared bridge: the port went "disabled" and the other
    # side never got an address (dev box → MacBook, 2026-10-06).
    systemd.network.links."10-golem-bnep" = {
      matchConfig.OriginalName = "bnep*";
      linkConfig.NamePolicy = "keep kernel";
    };

    # ...and the devices on that link may ask this computer for an address
    # and for names: NetworkManager runs the little server (dnsmasq) on the
    # shared bridge, and the firewall dropped what was sent to it.
    networking.firewall.interfaces."golem-bt" = {
      allowedUDPPorts = [ 53 67 ];
      allowedTCPPorts = [ 53 ];
    };

    # REACHING is the dock's (launcher bt_reach.rs, 2026-11-28): it remembers
    # which headphones and speakers were connected when you left (sleep,
    # hibernate, shutdown, the radio off) and reconnects only those on wake,
    # at login and when the radio comes back on — never a phone or a computer,
    # never headphones you put away. It replaced two blunt tools: a oneshot
    # here that dialled EVERY trusted device after a hibernate, and the
    # session's autostart that did the same at every login.
  };
}
