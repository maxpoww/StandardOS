# THE VERSION A PERSON READS (Max's decision 13, 2026-12-08: "StandardOS
# 26.12"; December's test ISOs, "26.12 prueba 1", "prueba 2" and "prueba 3").
#
# Standard counts its own versions by the year and the month they are cut —
# not by the NixOS release under it (26.11 today), which tools go on reading
# in os-release's VERSION_ID and in `nixos-version`. It is said in ONE
# place, /etc/os-release's PRETTY_NAME (`name` below; base/core.nix and the
# old profile's configuration.nix write it): what Controls → About
# StandardOS and Controls → Updates show, what Ask Golem answers, and what
# any "about this computer" window reads. Until 2026-12-09 it said
# "StandardOS 26.05 (Yarara)": NixOS's number and NixOS's animal.
#
#   version  the year and the month of the cut
#   note     what kind of cut it is, said after the number; "" for a release
rec {
  version = "26.12";
  note = "test 3";
  name = "StandardOS ${version}" + (if note == "" then "" else " ${note}");
}
