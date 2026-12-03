# THE MOUSE'S OWN SETTINGS (2026-12-03, Controls → Mouse; the dock's
# `crates/daemon/src/mouse/`): a Logitech mouse is set — its sensor's DPI,
# its wheel's SmartShift and force, what each button does, its haptics —
# through Logitech's own protocol (HID++) on its HID raw node, which only root
# may open. The person at the seat is handed it, as the seat's own rules hand
# them a webcam or a game pad (`uaccess`: an ACL for whoever is in front,
# taken away when they leave).
#
# Only what the kernel's own Logitech MOUSE driver took over Bluetooth
# (`logitech-hidpp-device`: its Bluetooth table is the MX mice). A Logitech
# keyboard keeps its raw node root's (its keys must not be readable by any
# program of the owner's), and so does a receiver, which serves keyboards too
# (the dock does not speak through a receiver yet).
#
# `uaccess` must be tagged before the seat's rules run (73-seat-late), so this
# is a rules file of its own at 70, not `extraRules` (99-local, too late).
{ pkgs, ... }:
let
  rules = pkgs.writeTextFile {
    name = "golem-mice-udev-rules";
    destination = "/lib/udev/rules.d/70-golem-mice.rules";
    text = ''
      SUBSYSTEM=="hidraw", KERNELS=="0005:046D:*", DRIVERS=="logitech-hidpp-device", TAG+="uaccess"
    '';
  };
in
{
  services.udev.packages = [ rules ];
}
