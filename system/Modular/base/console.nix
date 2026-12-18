# base/console — the TTY's keymap and font.
#
# On the MINIMAL (installed) path the keymap is SEEDED, not declared: the
# baked toplevel is direct-copied (no rebuild), so golem-install writes a plain
# /etc/vconsole.conf after the copy (install.nix step 5c), exactly as it writes
# the password + SSH key. For that seed to survive activation, NixOS must NOT
# manage /etc/vconsole.conf — otherwise the store symlink is reasserted every
# boot and the seed is lost. So we drop the managed entry here. systemd-vconsole-
# setup still reads whatever /etc/vconsole.conf contains, so the seeded keymap
# applies. (The XKB sinks — X11/XWayland + Hyprland's input block — arrive with
# the desktop leaf; a tty-only stage 0 has exactly one keyboard consumer.)
{ config, lib, ... }:

{
  # console.font stays declarative when a keymap needs a special font — a
  # Latin keymap needs none, and the seeded vconsole.conf carries FONT itself.
  console.font = lib.mkIf (config.standard.keyboard.consoleFont != null)
    (lib.mkDefault config.standard.keyboard.consoleFont);

  # Leave /etc/vconsole.conf to the installer's seed (see header). mkForce so it
  # wins over the console module's own `environment.etc."vconsole.conf"`.
  environment.etc."vconsole.conf".enable = lib.mkForce false;

  # THE INITRD'S KEYMAP (the night audit, 2026-12-18): nothing set console.keyMap
  # since the old configuration.nix, so every initrd read keys as `us` — an
  # encrypted disk's passphrase, typed in the installer under the owner's keymap
  # (`loadkeys`), did not come out the same at boot on a German, French or
  # Spanish keyboard. NixOS writes the initrd's own vconsole.conf from this (the
  # seed above is stage 2's) and puts every keymap in the initrd. A machine's own
  # system (from its first boot on) carries the owner's keymap; the baked
  # first-boot system stays `us` (its default here) — see despues-del-iso.
  console.keyMap = lib.mkDefault config.standard.keyboard.consoleKeyMap;
}
