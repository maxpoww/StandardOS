# base/core — every Standard machine's identity and plumbing, stage 0.
# Lifted verbatim from system/configuration.nix (2026-09-10); the WHY
# comments travel with their lines. No facts read here — this is what
# is true of EVERY Standard, or it doesn't belong in this file.
{ config, pkgs, lib, ... }:

{
  # mkDefault so the installer's machine.nix can name the machine
  # without a conflicting-definition death (the GECOS lesson).
  networking.hostName = lib.mkDefault "Standard";
  # THE NAME. The system is StandardOS ("Standard" where it is said short:
  # the boot menu's "Start Standard"); Golem is the one who works inside it
  # (docs/vision/StandardOS.md): its commands, its services and its notices
  # keep its name.
  system.nixos.distroName = "StandardOS";
  # …and its own version, as a person reads it (system/version.nix).
  system.nixos.extraOSReleaseArgs.PRETTY_NAME = (import ../../version.nix).name;
  system.stateVersion = "26.05";

  # Standard ships unfree and does not ask (webapp engine, firmware,
  # nvidia): an install-time "unfree?" question whose "no" breaks the
  # app set is not a question.
  nixpkgs.config.allowUnfree = true;

  # A system monitor on EVERY Standard, minimal included (Max, 2026-09-18).
  # pciutils (#97): the rule-6 / GPU driver-binding audit asks for
  # `lspci -nnk`, but pciutils shipped only in the fat/desktop set — so the
  # literal command failed on a freshly installed minimal (the lenovo nvidia
  # audit had to read sysfs instead). A few hundred KB, on every Standard, so
  # every future hardware audit can just run lspci.
  environment.systemPackages = [ pkgs.btop pkgs.pciutils ];

  # /bin/sh and /usr/bin/env on FRESH roots — nixos-init makes the
  # classic activation a no-op, and greetd's worker execve's a
  # hardcoded /bin/sh. Belt-and-suspenders tmpfiles: harmless where the
  # links exist, load-bearing on every fresh root.
  systemd.tmpfiles.rules = [
    "L+ /bin/sh - - - - ${config.environment.binsh}"
    "L+ /usr/bin/env - - - - ${config.environment.usrbinenv}"
  ];

  # Force-importing ZFS pools at boot risks data loss; Standard ships no
  # ZFS root — this only protects a tester who plugs in pools.
  boot.zfs.forceImportRoot = false;

  # fq+BBR as distro policy (Max, 2026-09-04): BBR models the path
  # instead of backing off on every loss; fq provides the pacing BBR
  # expects. Hardware-independent — no fact, no gate.
  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "kernel.printk" = "0 0 0 0";

    # Taken from Omarchy's sysctl (2026-10-30; docs/omarchy.md says what was
    # taken, what was not and what each was measured at).
    # Find the path's real packet size when a link swallows big packets: the
    # cure for an SSH that hangs on a bad Wi-Fi. It costs nothing elsewhere.
    "net.ipv4.tcp_mtu_probing" = 1;
    # No bursts of reclaim because memory fragmented while plenty is free. Their
    # other half, watermark_scale_factor=125, is NOT taken: keeping 1.25 % free
    # made a program using 90 % of the ASUS's memory swap for nothing, about 10 %
    # less work done, and a small job beside it noticed nothing either way
    # (docs/omarchy.md, sixteen rounds, 2026-10-31).
    "vm.watermark_boost_factor" = 0;
    # With the dirty bytes capped (memory/zram-tier*.nix) there are no big
    # bursts to catch: the flusher can wake every 15 s, not every 5.
    "vm.dirty_writeback_centisecs" = 1500;
  };

  # The quiet boot — Standard's console is silent until Standard speaks. But
  # QUIET, not BLANK: a stage-0 machine has no compositor, so fbcon IS
  # its only display. The two params that HIDE the framebuffer console —
  # `fbcon=map:1` (maps the console to framebuffer 1) and `splash` — are
  # desktop-boot cosmetics: on the fat path greetd→Hyprland takes the
  # screen through KMS and fbcon never matters, so a mapped-away console
  # was invisible-and-harmless. On minimal it is invisible-and-FATAL:
  # the acer (first metal, #65) has only fb0, `fbcon=map:1` pointed the
  # tty at a fb1 that does not exist, and the installed system booted
  # perfectly to a DEAD SCREEN — getty active, SSH fine, nothing drawn.
  # So base keeps the log-QUIETING (harmless, still a visible console)
  # and drops the two display-TAKEOVER params; the desktop stage re-adds
  # its own clean-boot handoff (and should reconsider whether fbcon=map
  # is even the right mechanism on a single-framebuffer machine).
  boot.consoleLogLevel = 0;
  # (Both are gone in NixOS 26.11: its initrd is always systemd's.)
  boot.initrd.verbose = lib.mkIf (lib.versionOlder lib.trivial.release "26.11") false;
  boot.initrd.systemd.enable = lib.mkIf (lib.versionOlder lib.trivial.release "26.11") true;
  boot.kernelParams = [
    # Preempt fully, as Omarchy's kernel does (ours defaults to lazy): a build of
    # the dock took 98 s either way, and a sleeper woken while every CPU is busy
    # is late less often (docs/omarchy.md).
    "preempt=full"
    "quiet"
    "loglevel=0"
    "rd.systemd.show_status=false"
    "rd.systemd.log_level=0"
    "systemd.show_status=false"
    "systemd.log_level=0"
    "rd.udev.log_level=0"
    "udev.log_level=0"
    "vt.global_cursor_default=0"
    "vt.default_red=0"
    "vt.default_green=0"
    "vt.default_blue=0"
  ];

  # Read every disk a stranger might plug in.
  boot.supportedFilesystems = {
    ntfs = true;
    exfat = true;
    vfat = true;
    btrfs = true;
    xfs = true;
    f2fs = true;
  };

  # (The stale-boot-pin cleanup moved to boot/systemd-boot.nix — it is
  # bootctl, i.e. UEFI-only, and running it on a BIOS machine printed
  # "Not booted with UEFI." onto Standard's silent boot every time. #68.)

  # Run-anything conveniences — tiny, and part of "feels like Standard".
  programs.nix-ld.enable = true;
  services.envfs.enable = true;

  # Firmware for foreign hardware, and keep it current via LVFS.
  hardware.enableAllFirmware = true;
  services.fwupd.enable = lib.mkDefault true;
  # Firmware news once a day, not once an hour: each run starts the daemon, which
  # reads its plugins off the disk, for a list that changes a few times a month.
  # On a spinning disk under load the daemon cannot even answer in time and the
  # unit fails (ASUS, 2026-10-31).
  systemd.timers.fwupd-refresh.timerConfig.OnCalendar = lib.mkDefault [ "" "daily" ];
}
