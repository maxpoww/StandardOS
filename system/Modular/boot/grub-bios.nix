# boot/grub-bios — the BIOS/legacy bootloader. Chosen when the census
# says firmware=bios. GRUB (not systemd-boot, UEFI-only) is also what
# chainloads other OSes; the disk is GPT + a BIOS-boot partition on
# both firmware paths so dual-boot has room to grow. device mkDefault:
# golem-install overrides it in machine.nix with the real target disk.
# Values lifted verbatim from configuration.nix's bios branch.
{ pkgs, lib, ... }:

let
  # THE DISK THIS SYSTEM STARTS FROM, FOUND WHEN THE BOOTLOADER IS INSTALLED
  # (2026-12-23). A baked system is copied as it is: it cannot know the name of
  # the disk it lands on, and until this date it said /dev/sda. So a BIOS
  # install onto any other disk (a virtio disk `vda`: GNOME Boxes, virt-manager;
  # NVMe; the second of two disks) was refused by golem-install, because GRUB
  # would have gone to the FIRST disk's boot code, or failed after the wipe.
  # Now the default device is a name made at that moment: NixOS's GRUB
  # installer runs `extraPrepareConfig` before it writes any boot code
  # (install-grub.pl resolves the device only when it calls grub-install), and
  # this makes /dev/standard-boot-disk point at the whole disk under `/`.
  # Inside nixos-install's chroot `/` is the target's root partition; on a
  # running machine it is the machine's own. A machine's own system names its
  # disk by id (machine.nix, written by golem-install): this default only
  # matters for the baked first system, also when a later "go back" installs
  # that system's bootloader again.
  bootDisk = "/dev/standard-boot-disk";
  findBootDisk = pkgs.writeShellScript "standard-boot-disk" ''
    set -u
    src=$(${pkgs.util-linux}/bin/findmnt -n -v -o SOURCE / 2>/dev/null) || src=""
    # The device under `/`, then each device it sits on, up to the disk
    # (a partition → its disk; a volume → its partition → the disk).
    disk=""
    if [ -n "$src" ] && [ -b "$src" ]; then
      disk=$(${pkgs.util-linux}/bin/lsblk -n -r -s -o NAME,TYPE "$src" 2>/dev/null \
        | ${pkgs.gnused}/bin/sed -n 's/ disk$//p' | ${pkgs.coreutils}/bin/head -n 1)
    fi
    if [ -n "$disk" ] && [ -b "/dev/$disk" ]; then
      ${pkgs.coreutils}/bin/ln -sfn "/dev/$disk" ${bootDisk}
      echo "standard-boot-disk: / is on /dev/$disk" >&2
    elif [ -e ${bootDisk} ]; then
      # Not found now, but the name is there (golem-install makes it for the
      # disk it was told): keep it.
      echo "standard-boot-disk: could not find the disk under / (source '$src'); keeping $(${pkgs.coreutils}/bin/readlink -f ${bootDisk})" >&2
    else
      echo "standard-boot-disk: could not find the disk under / (source '$src')" >&2
    fi
    exit 0
  '';
in
{
  # The Standard grub (quiet + item_align), shared with grub-efi.nix so the
  # two firmware halves cannot drift apart. See #89, #92, #94b.
  imports = [ ./grub-patched.nix ];

  boot.loader.timeout = 1;   # 1s menu then auto-boot "Start Standard" (was 3; Max 2026-09-25)
  boot.loader.grub = {
    enable = true;
    efiSupport = false;
    device = lib.mkDefault bootDisk;
    extraPrepareConfig = ''
      ${findBootDisk}
    '';
    configurationLimit = 15;

    # THE GOLEM LOOK ON BIOS (#68 — Max, on the hp's stock menu: "grub
    # looks like shit… all golem should look the same").
    #
    # Text mode was tried and is WORSE (photographed on the hp): GRUB's
    # text menu draws its own "GNU GRUB version 2.12" header and a
    # full-screen frame, and it leaves GRUB's core chatter ("GRUB
    # loading. Welcome to GRUB!") on the screen because nothing ever
    # clears it. A GRAPHICAL theme fixes all three at once — gfxterm
    # clears the display and paints only the theme.
    #
    # So: the medium's own theme (grub-theme.nix — black field, #cccccc
    # items, #eeeeee selection bar, DejaVu), sized like a systemd-boot
    # list rather than the first attempt's half-screen slab: a narrow
    # centred box, one modest highlight bar per row.
    # Width HUGS the widest label in the whole tree. After #95's
    # rewording that is a recovery row, "Gen 15 - 2026-09-15" = 210px in
    # DejaVu Sans 20 (measured), + a space either side = a 222px bar in
    # a 226px box, centred at 50%-113. The top level ("Standard" 67px,
    # "Recover" 82px) rides the same bar — one width for every row is
    # GRUB's rule as much as syslinux's. Lockstep with grub-efi.nix.
    theme = pkgs.callPackage ./grub-theme.nix {
      menuWidth = 226;
      menuHeight = 120;
      menuLeft = "50%-113";
      menuTop = "50%-60";
      itemHeight = 24;
    };
    # NixOS ships a default splash (the blue NixOS wallpaper) and draws
    # it even with a theme set — that is the "grub nixos background"
    # still behind the menu. Kill it; the theme owns the screen.
    splashImage = null;
    extraConfig = ''
      set timeout_style=menu
    '';

    # #93 — the kernel's real-mode stub prints "No EFI environment
    # detected." on every BIOS boot, straight into VGA text memory —
    # before printk exists, so quiet/loglevel can't touch it. NixOS
    # hands over in TEXT mode on BIOS (gfxpayload=text), which is what
    # makes the write visible (and what causes the menu→boot mode-switch
    # flash). Hand over in graphics like the EFI path always has: the
    # menu's framebuffer survives into KMS, the stub's text lands in
    # invisible memory, the flash is gone. Tradeoff, accepted: a stub-
    # LEVEL panic (rare: corrupt image, decompression failure) is a
    # silent black hang instead of a printed error — the record knows.
    gfxpayloadBios = "keep";
  };
}
