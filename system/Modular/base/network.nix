# base/network — NetworkManager + the firewall, stage 0.
# App-specific port openings (KDE Connect 1714-1764, LocalSend 53317)
# do NOT live here — they ride the desktop leaf that ships their apps.
# A port without its program is an honest firewall's lie.
{ config, lib, ... }:

{
  networking.networkmanager.enable = true;
  networking.firewall.enable = true;

  # Name lookups survive a Wi-Fi that drops and comes back (dev box,
  # 2026-12-11). NixOS restarts nscd each time resolv.conf is rewritten
  # (resolvconf's libc_restart); a connection that came up, dropped and came
  # back rewrote it 5 times in 5 seconds — systemd's default limit (5 starts
  # in 10 s) — and nscd stayed off until the next boot: no .local names
  # (printers), no names for systemd's own users. A real crash loop is still
  # stopped, after 30.
  systemd.services.nscd = lib.mkIf config.services.nscd.enable {
    startLimitBurst = 30;
    startLimitIntervalSec = 10;
  };

  # A private Wi-Fi address (the privacy study, 2026-11-12): each network sees
  # its own address for this machine, the same one every time it comes back —
  # so captive portals and the router still know it, but no two networks can
  # tell they met the same laptop. (Scans already use random addresses.) The
  # lab door keeps the real one: the lab finds its machines by it.
  networking.networkmanager.wifi.macAddress = lib.mkDefault "stable";
}
