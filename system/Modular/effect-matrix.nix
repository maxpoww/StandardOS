# The EFFECT matrix (Max, 2026-09-10: "the specific hardware config
# modules should be built and tested on the source"). chooser-matrix.nix
# proves the chosen LIST; this proves each chosen leaf's RESULT: compose
# a machine's leaves via mkMinimal and assert the evaluated config —
# not "it points at intel.nix" but "the composed system really sets
# LIBVA=iHD, swappiness 180, thermald on". A leaf whose values drift
# from what it promised fails HERE, on source, before metal.
#
#   nix build .#checks.x86_64-linux.minimal-matrix
#
# Full nixos+home-manager evals (minutes, like facts-matrix) — the price
# of testing what we actually install. Primary-nvidia machines are
# covered by SYNTHETIC fixtures (2026-09-26) until one is captured on metal.
{ lib, pkgs, mkMinimal }:

let
  fakeDisk = {
    nixpkgs.hostPlatform = "x86_64-linux";
    fileSystems."/" = { device = "/dev/disk/by-label/standard"; fsType = "ext4"; };
    fileSystems."/boot" = { device = "/dev/disk/by-label/ESP"; fsType = "vfat"; };
  };

  ex = name: ok: { inherit name ok; };

  rows = [
    {
      name = "acer-e5-573 (THE FIRST BLESSED METAL — stage 0, UEFI, HD 5500)";
      facts = (import ../../Installer/preinstall/fixtures/acer-aspire-e5-573/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "UEFI → GRUB-EFI on, no systemd-boot (#92)" (c.boot.loader.grub.enable && c.boot.loader.grub.efiSupport && !c.boot.loader.systemd-boot.enable))
        (ex "a frozen machine reboots itself: kernel.panic=10, softlockup_panic=1 (the Air on the progress bar, 2026-10-29)" (c.boot.kernel.sysctl."kernel.panic" == 10 && c.boot.kernel.sysctl."kernel.softlockup_panic" == 1))
        (ex "the calendar timers wait for the network's time, 5 minutes at most and quietly: a dead clock battery started the ASUS in 2009 and every Persistent timer ran when the clock jumped (base/clock.nix, 2026-12-13)" (c.services.timesyncd.enable && lib.elem "systemd-time-wait-sync.service" c.systemd.additionalUpstreamSystemUnits && lib.elem "sysinit.target" c.systemd.services.systemd-time-wait-sync.wantedBy && lib.hasInfix "timeout 300" (toString c.systemd.services.systemd-time-wait-sync.serviceConfig.ExecStart) && c.systemd.services.systemd-time-wait-sync.serviceConfig.SuccessExitStatus == "124"))
        (ex "the computer's own clock is read in the initrd, before timesyncd repairs the date: loaded later, its driver put the ASUS back in the year 2000 17 s into every start (base/clock.nix, 2026-12-16)" (lib.elem "rtc_cmos" c.boot.initrd.kernelModules))
        (ex "autoupdate: an owner's edit to Standard's files is set aside (~/Golem-local-edits) instead of freezing updates, and a seed that still cannot fast-forward FAILS the unit (ASUS 2026-10-02)" (lib.hasInfix "Golem-local-edits" c.systemd.services.golem-autoupdate.script && lib.hasInfix "FAILED, not success" c.systemd.services.golem-autoupdate.script))
        (ex "autoupdate: a run that pulled and died in the rebuild is finished by the next run (compares the newest BUILT system's revision, not only before/after)" (lib.hasInfix "nixos-version --configuration-revision" c.systemd.services.golem-autoupdate.script))
        (ex "updates: installs follow stable, the branch the update lane publishes (updates/README.md)" (c.standard.upstream.branch == "stable"))
        (ex "updates: a seed that followed main moves to stable once stable exists upstream" (lib.hasInfix "--set-upstream-to=\"origin/$want\"" c.systemd.services.golem-autoupdate.script))
        (ex "updates: the cache's key is trusted NEXT TO cache.nixos.org's, never instead of it" (lib.elem "golem-cache-1:lUUA5lNDJ8EJhxXLuebT5a3bL7c0SRJKUhNooEwO1B0=" c.nix.settings.trusted-public-keys && lib.elem "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=" c.nix.settings.trusted-public-keys))
        (ex "updates: each machine asks at its own fixed moment of the night (RandomizedOffsetSec 6 h), never all at once" (c.systemd.timers.golem-autoupdate.timerConfig.RandomizedOffsetSec == "6h"))
        (ex "updates: a machine that was off at its moment updates minutes after it is turned on, not hours (a 6 h RandomizedDelaySec counted again from every boot, 2026-10-28)" (c.systemd.timers.golem-autoupdate.timerConfig.Persistent && c.systemd.timers.golem-autoupdate.timerConfig.RandomizedDelaySec == "10min"))
        (ex "updates: the UEFI boot menu fits the 512 MiB ESP (3 entries of ~100 MB; 15 filled it in a month and froze updates, audit 2026-10-29)" (!c.boot.loader.grub.efiSupport || c.boot.loader.grub.configurationLimit <= 3))
        (ex "updates: a run checks the newest system is in the boot menu, and marks when it worked or failed (the owner's \"could not update\" notice)" (lib.hasInfix "ensure_boot_entry" c.systemd.services.golem-autoupdate.script && lib.hasInfix "update-failed" c.systemd.services.golem-autoupdate.script))
        (ex "store: on a disk with under 15 GiB free only the newest 3 system versions are kept" (lib.any (lib.hasInfix "golem-store-trim") c.systemd.services.nix-gc.serviceConfig.ExecStartPre))
        (ex "updates: a new version waits the machine's wave, counted from when it first fell behind" (lib.hasInfix "golem-update-wave" c.systemd.services.golem-autoupdate.script && lib.hasInfix "update-behind-since" c.systemd.services.golem-autoupdate.script))
        (ex "updates: a broken network is not an unpublished version: the nightly update builds nothing when GitHub cannot be asked for the version's pieces (75) and comes back in an hour, not tomorrow (the ASUS, 2026-11-19)" (lib.hasInfix "GOLEM_REBUILD_NEED_CACHE=1" c.systemd.services.golem-autoupdate.script && lib.hasInfix "golem-wait-online || exit 75" c.systemd.services.golem-autoupdate.script && c.systemd.services.golem-autoupdate.serviceConfig.RestartForceExitStatus == "75" && c.systemd.services.golem-autoupdate.serviceConfig.RestartSec == "1h"))
        (ex "updates: a version out before the machine saw it counts from its publication (an install from an older ISO does not wait its whole wave again)" (lib.hasInfix "golem-update-published" c.systemd.services.golem-autoupdate.script))
        (ex "an install is not the lab: no lab door (no dev-box keys, no lab Wi-Fi, no fixed wave; lab machines opt in with hosts/target/lab.nix, 2026-11-12)"
          (!c.standard.lab.door && c.users.users.root.openssh.authorizedKeys.keys == [ ]
           && !(c.networking.networkmanager.ensureProfiles.profiles ? golem-lab)
           && c.standard.update.wave == null && !(c.environment.etc ? "golem/lab-door")))
        (ex "Golem's background jobs take only the processor time nobody else wants: golem.slice is on idle time, and the nightly update, the store's collection and its check run in it (a unit's own weight is not seen by the owner's session: updates/RUNBOOK.md, 2026-11-25)" (c.systemd.slices.golem.sliceConfig.CPUWeight == "idle" && lib.all (u: c.systemd.services.${u}.serviceConfig.Slice == "golem.slice") [ "golem-autoupdate" "nix-gc" "golem-store-check" ]))
        (ex "updates never freeze the machine: the nix daemon yields the disk and CPU (idle I/O class, IOWeight/CPUWeight 10; Acer HDD froze 2026-10-27)" (c.nix.daemonIOSchedClass == "idle" && c.systemd.services.nix-daemon.serviceConfig.IOWeight == 10 && c.systemd.services.nix-daemon.serviceConfig.CPUWeight == 10))
        (ex "first-boot never holds a boot target (the desktop must not wait for its rebuild): timer-started, low priority" (c.systemd.services.golem-first-boot.wantedBy == [ ] && c.systemd.timers ? golem-first-boot && c.systemd.services.golem-first-boot.serviceConfig.IOSchedulingClass == "idle"))
        (ex "first-boot and nix-gc wait for the desktop to be up (base/quiet-login): no heavy disk work during a login" (lib.any (lib.hasSuffix "/bin/golem-quiet-login") c.systemd.services.golem-first-boot.serviceConfig.ExecStartPre && lib.hasSuffix "/bin/golem-quiet-login" (lib.head c.systemd.services.nix-gc.serviceConfig.ExecStartPre)))
        (ex "boot menu: editing an entry or the command line asks the boot password, every entry still boots without it (2026-11-12)"
          (lib.hasInfix "password_pbkdf2 golem" c.boot.loader.grub.extraInstallCommands
           && lib.hasInfix "--unrestricted" c.boot.loader.grub.subEntryOptions
           && lib.hasInfix "--unrestricted" c.boot.loader.grub.entryOptions
           && c.boot.loader.grub.users == { }))
        (ex "the system names its owner's account (/etc/golem/owner) and renames it before the users step when standard.owner changes (2026-11-15)" (c.environment.etc."golem/owner".text == c.standard.owner + "\n" && lib.elem "golemOwnerRename" c.system.activationScripts.users.deps))
        (ex "a system whose owner has another name never starts under the old account's session: the switch is refused before it begins, and golem-rebuild stages it (2026-11-20)" (c.system.preSwitchChecks ? golemOwner && lib.hasInfix "/run/golem-owner-waits" c.system.preSwitchChecks.golemOwner && lib.hasInfix "golem-owner-waits" c.standard.rebuild.text))
        (ex "the owner cannot read every keyboard directly: not in the input group (2026-11-12)" (!lib.elem "input" c.users.users.${c.standard.owner}.extraGroups))
        (ex "no passwordless sudo on an install (GolemSecurity)" (!(lib.any (r: lib.any (cmd: lib.elem "NOPASSWD" (cmd.options or [ ])) (r.commands or [ ])) c.security.sudo.extraRules) && !(lib.hasInfix "NOPASSWD" c.security.sudo.extraConfig)))
        (ex "Broadwell (not legacy) → LIBVA iHD" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "iHD"))
        (ex "intel microcode on" c.hardware.cpu.intel.updateMicrocode)
        (ex "tier1: zram 150%" (c.zramSwap.memoryPercent == 150))
        (ex "tier1: swappiness 180" (c.boot.kernel.sysctl."vm.swappiness" == 180))
        (ex "tier1: cache-pressure 50" (c.boot.kernel.sysctl."vm.vfs_cache_pressure" == 50))
        (ex "tier1: dirty capped in bytes, no percentages beside them" (c.boot.kernel.sysctl."vm.dirty_bytes" == 209715200 && !(c.boot.kernel.sysctl ? "vm.dirty_ratio")))
        (ex "tier1: one build job" (c.nix.settings.max-jobs == 1))
        (ex "zram on → page-cluster 0" (c.boot.kernel.sysctl."vm.page-cluster" == 0))
        (ex "laptop: power-profiles-daemon on" c.services.power-profiles-daemon.enable)
        (ex "laptop: upower on" c.services.upower.enable)
        (ex "intel laptop: thermald on" c.services.thermald.enable)
        (ex "intel laptop: thermald reads its numbers in C (Spanish read ' 0.5 ' as nothing, 2026-12-13)" ((c.systemd.services.thermald.environment.LC_NUMERIC or null) == "C"))
        (ex "disk policy: fstrim on" c.services.fstrim.enable)
        (ex "self-rebuild loop: flakeAttr standard-minimal" (c.standard.flakeAttr == "standard-minimal"))
        (ex "self-rebuild loop: flakeDir set" (c.standard.flakeDir != null))
        (ex "bash is the owner's shell (#108: plain bash, not zsh)" (lib.hasPrefix "bash" (c.users.users.${c.standard.owner}.shell.pname or "")))
        (ex "no SSH on an install: nothing listens unless the machine asks (2026-12-08); whoever turns it on gets it key-only" (!c.services.openssh.enable && !c.services.sshguard.enable && !c.services.openssh.settings.PasswordAuthentication && !c.services.openssh.settings.KbdInteractiveAuthentication))
        (ex "NO nvidia driver anywhere" (!lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "MINIMAL: no hyprland" (!c.programs.hyprland.enable))
        (ex "MINIMAL: no greetd" (!c.services.greetd.enable))
      ];
    }
    {
      name = "qemu-virtio (VM stage-0 — the proven UEFI install)";
      facts = (import ../../Installer/preinstall/fixtures/qemu-virtio/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "virtio: generic stack, no LIBVA pin" ((c.environment.sessionVariables.LIBVA_DRIVER_NAME or null) == null))
        (ex "qemu guest agent on" c.services.qemuGuest.enable)
        (ex "spice vdagent on" c.services.spice-vdagentd.enable)
        (ex "tier1 (3912 MB): swappiness 180" (c.boot.kernel.sysctl."vm.swappiness" == 180))
        (ex "UEFI → GRUB-EFI (#92)" (c.boot.loader.grub.enable && c.boot.loader.grub.efiSupport))
        (ex "not a laptop → no power-profiles-daemon" (!c.services.power-profiles-daemon.enable))
      ];
    }
    {
      name = "lenovo (intel primary + nvidia gpu2 working turing+ — the ported nvidia leaves)";
      facts = (import ../../Installer/preinstall/fixtures/lenovo-slim-pro-9-16irp8/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "nvidia driver on (offload)" (lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "turing+: open module" (c.hardware.nvidia.open == true))
        (ex "turing+: stable package" (c.hardware.nvidia.package == c.boot.kernelPackages.nvidiaPackages.stable))
        (ex "THE SUSPEND FIX on" c.hardware.nvidia.powerManagement.enable)
        (ex "PRIME offload enabled" c.hardware.nvidia.prime.offload.enable)
        (ex "PRIME intel bus id from facts" (c.hardware.nvidia.prime.intelBusId == "PCI:0:2:0"))
        (ex "PRIME nvidia bus id from facts" (c.hardware.nvidia.prime.nvidiaBusId == "PCI:1:0:0"))
        (ex "intel primary keeps iHD" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "iHD"))
        (ex "tier3 (31 GB): swappiness 10" (c.boot.kernel.sysctl."vm.swappiness" == 10))
        (ex "tier3: zram 25%" (c.zramSwap.memoryPercent == 25))
      ];
    }
    {
      name = "an AMD laptop with an NVIDIA card beside it (synthetic: no lab machine is one)";
      facts = (import ../../Installer/preinstall/fixtures/synthetic-amd-nvidia-laptop/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "amd microcode" c.hardware.cpu.amd.updateMicrocode)
        (ex "nvidia driver on (offload)" (lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "turing+: open module" (c.hardware.nvidia.open == true))
        (ex "PRIME offload enabled" c.hardware.nvidia.prime.offload.enable)
        (ex "PRIME: the AMD card's bus id from facts" (c.hardware.nvidia.prime.amdgpuBusId == "PCI:5:0:0"))
        (ex "PRIME: no Intel bus id invented" (c.hardware.nvidia.prime.intelBusId == ""))
        (ex "PRIME nvidia bus id from facts" (c.hardware.nvidia.prime.nvidiaBusId == "PCI:1:0:0"))
        (ex "no thermald on an AMD laptop" (!c.services.thermald.enable))
      ];
    }
    {
      # The same machine as a census that could not read the addresses
      # wrote it (and as every census did before 2026-12-23): no offload
      # leaf, and a system that evaluates.
      name = "an AMD laptop with an NVIDIA card, no bus ids in the facts (the open driver, and it composes)";
      facts = removeAttrs (import ../../Installer/preinstall/fixtures/synthetic-amd-nvidia-laptop/facts.nix { }).standard.hardware [ "nvidiaBusId" "amdBusId" ];
      expect = c: [
        (ex "no nvidia driver" (!(lib.elem "nvidia" c.services.xserver.videoDrivers)))
        (ex "no PRIME offload" (!c.hardware.nvidia.prime.offload.enable))
      ];
    }
    {
      name = "hp Pavilion dm4 (FAILING amd Radeon gpu2 — the #33 hold default)";
      facts = (import ../../Installer/preinstall/fixtures/hp-pavilion-dm4/facts.nix { }).standard.hardware;
      expect = c: [
        # No answer yet → the safe HOLD service is on, the destructive OFF is
        # absent entirely (mkIf'd out — `or false` avoids the missing-attr throw).
        (ex "failing gpu2: golem-dgpu-hold service enabled (safe default)" (c.systemd.services.golem-dgpu-hold.enable or false))
        (ex "failing gpu2: golem-dgpu-off ABSENT (needs an explicit answer)" (!(c.systemd.services ? golem-dgpu-off)))
        (ex "BIOS → GRUB" (c.boot.loader.grub.enable && !c.boot.loader.systemd-boot.enable))
        (ex "Arrandale → LIBVA i965" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "i965"))
        (ex "intel laptop: thermald on" c.services.thermald.enable)
        (ex "tier1 (3718 MB): swappiness 180" (c.boot.kernel.sysctl."vm.swappiness" == 180))
      ];
    }
    {
      name = "macbook air 2013 (Broadcom BCM4360 — the wl quirk, the boss fight)";
      facts = (import ../../Installer/preinstall/fixtures/macbook-air-2013/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "wl kernel module requested" (lib.elem "wl" c.boot.kernelModules))
        (ex "broadcom_sta in extraModulePackages"
          (lib.any (p: (p.pname or "") == "broadcom-sta") c.boot.extraModulePackages))
        (ex "Haswell HD5000 → LIBVA i965" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "i965"))
        (ex "Apple EFI → GRUB-EFI (#92)" (c.boot.loader.grub.enable && c.boot.loader.grub.efiSupport))
        (ex "intel laptop: thermald on" c.services.thermald.enable)
        (ex "tier1 (3858 MB): swappiness 180" (c.boot.kernel.sysctl."vm.swappiness" == 180))
        (ex "facetimehd carries the frame-timestamp fix (frozen PipeWire/GStreamer picture; from NixOS 26.11 its source has it)"
          (lib.versionAtLeast lib.trivial.release "26.11"
            || lib.any (p: lib.hasSuffix "facetimehd-timestamps.patch" (toString p))
              (c.boot.kernelPackages.facetimehd.patches or [ ])))
        (ex "facetimehd relock runs at boot only, not on every switch"
          (!c.systemd.services.golem-facetimehd-relock.restartIfChanged))
      ];
    }
    {
      name = "comodore GM45 (BIOS + GMA 4500 — the i965 legacy + grub-bios path)";
      facts = (import ../../Installer/preinstall/fixtures/comodore-gm45/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "BIOS → GRUB on, no systemd-boot" (c.boot.loader.grub.enable && !c.boot.loader.systemd-boot.enable))
        (ex "Gen4 GMA → LIBVA i965 (not iHD)" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "i965"))
        (ex "legacy h264ify Chrome policy shipped" (c.environment.etc ? "opt/chrome/policies/managed/golem-legacy-video.json"))
        (ex "intel microcode on" c.hardware.cpu.intel.updateMicrocode)
        (ex "tier1 (1931 MB): swappiness 180" (c.boot.kernel.sysctl."vm.swappiness" == 180))
        (ex "tier1: one build job" (c.nix.settings.max-jobs == 1))
        (ex "intel laptop: thermald on" c.services.thermald.enable)
      ];
    }
    {
      name = "thinkpad E15 (AMD Ryzen 4700U + Renoir Vega — the amd path)";
      facts = (import ../../Installer/preinstall/fixtures/thinkpad-e15-gen2/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "amd microcode on" c.hardware.cpu.amd.updateMicrocode)
        (ex "NOT intel microcode" (!c.hardware.cpu.intel.updateMicrocode))
        (ex "amd gpu: no LIBVA pin (mesa radeonsi rides default)"
          ((c.environment.sessionVariables.LIBVA_DRIVER_NAME or null) == null))
        (ex "laptop: power-profiles-daemon on" c.services.power-profiles-daemon.enable)
        (ex "AMD laptop: thermald OFF (intel-only daemon)" (!c.services.thermald.enable))
        (ex "tier2 (7159 MB): swappiness 60" (c.boot.kernel.sysctl."vm.swappiness" == 60))
        (ex "hibernate image as small as possible (amdgpu -12 on 2026-09-30)"
          (lib.elem "w /sys/power/image_size - - - - 0" c.systemd.tmpfiles.rules))
        (ex "UEFI → GRUB-EFI (#92)" (c.boot.loader.grub.enable && c.boot.loader.grub.efiSupport))
      ];
    }
    {
      name = "SYNTHETIC nvidia-only desktop, turing (primary nvidia — hardware video decode, gpu/nvidia/vaapi.nix)";
      facts = (import ../../Installer/preinstall/fixtures/synthetic-nvidia-desktop-turing/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "nvidia driver on (primary)" (lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "turing+: open module package" (c.hardware.nvidia.package == c.boot.kernelPackages.nvidiaPackages.stable))
        (ex "primary: NO PRIME offload" (!c.hardware.nvidia.prime.offload.enable))
        (ex "video decode: nvidia-vaapi-driver shipped"
          (lib.any (p: (p.pname or "") == "nvidia-vaapi-driver") c.hardware.graphics.extraPackages))
        (ex "video decode: LIBVA → nvidia" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "nvidia"))
        (ex "video decode: NVD_BACKEND direct" (c.environment.sessionVariables.NVD_BACKEND or "" == "direct"))
        (ex "Firefox media sandbox NOT disabled" (!(c.environment.sessionVariables ? MOZ_DISABLE_RDD_SANDBOX)))
      ];
    }
    {
      name = "SYNTHETIC nvidia-only desktop, pre-turing (primary nvidia — hardware video decode, gpu/nvidia/vaapi.nix)";
      facts = (import ../../Installer/preinstall/fixtures/synthetic-nvidia-desktop-pre-turing/facts.nix { }).standard.hardware;
      expect = c: [
        (ex "nvidia driver on (primary)" (lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "pre-turing: legacy_580 package" (c.hardware.nvidia.package == c.boot.kernelPackages.nvidiaPackages.legacy_580))
        (ex "primary: NO PRIME offload" (!c.hardware.nvidia.prime.offload.enable))
        (ex "video decode: nvidia-vaapi-driver shipped"
          (lib.any (p: (p.pname or "") == "nvidia-vaapi-driver") c.hardware.graphics.extraPackages))
        (ex "video decode: LIBVA → nvidia" (c.environment.sessionVariables.LIBVA_DRIVER_NAME or "" == "nvidia"))
        (ex "video decode: NVD_BACKEND direct" (c.environment.sessionVariables.NVD_BACKEND or "" == "direct"))
        (ex "Firefox media sandbox NOT disabled" (!(c.environment.sessionVariables ? MOZ_DISABLE_RDD_SANDBOX)))
      ];
    }
    {
      name = "a lab testbed (acer facts + hosts/target/lab.nix: standard.lab.door = true)";
      facts = (import ../../Installer/preinstall/fixtures/acer-aspire-e5-573/facts.nix { }).standard.hardware;
      extra = [ { standard.lab.door = true; } ];
      expect = c: [
        (ex "lab door: the dev box's key reaches root and the owner" (lib.any (lib.hasSuffix " dev-lab") c.users.users.root.openssh.authorizedKeys.keys && lib.any (lib.hasSuffix " dev-lab") c.users.users.${c.standard.owner}.openssh.authorizedKeys.keys))
        (ex "lab door: SSH is on, key-only, with its guard" (c.services.openssh.enable && !c.services.openssh.settings.PasswordAuthentication && c.services.sshguard.enable && c.systemd.timers.sshguard.wantedBy == [ "timers.target" ]))
        (ex "lab door: joins the lab Wi-Fi on its own" (c.networking.networkmanager.ensureProfiles.profiles ? golem-lab))
        (ex "lab door: wave 0, the lab meets every version first" (c.standard.update.wave == 0))
        (ex "lab door: the system says so (/etc/golem/lab-door, what golem-install reads)" (c.environment.etc ? "golem/lab-door"))
      ];
    }
    {
      name = "asus (gpu=nvidia, unknown gen — the IRON LAW: NO proprietary driver)";
      facts = (import ../../Installer/preinstall/fixtures/asus/golem-hardware.nix { }).standard.hardware;
      expect = c: [
        # Just "no nvidia driver" — deliberately NOT reading
        # hardware.nvidia.open, which evaluates null nvidia internals on
        # the iron-law floor and throws (the #22 crash the ASUS taught us).
        (ex "iron law: NO nvidia driver" (!lib.elem "nvidia" c.services.xserver.videoDrivers))
        (ex "still a laptop: thermald on" c.services.thermald.enable)
        (ex "tier2 (7.8 GB): swappiness 60" (c.boot.kernel.sysctl."vm.swappiness" == 60))
      ];
    }
  ];

  runRow = row:
    let
      c = (mkMinimal row.facts ([ fakeDisk ] ++ (row.extra or [ ]))).config;
      failed = builtins.filter (e: !e.ok) (row.expect c);
    in
    if failed == [ ]
    then "${row.name} ${builtins.unsafeDiscardStringContext c.system.build.toplevel.drvPath}"
    else throw "minimal-matrix row '${row.name}' failed: ${
      lib.concatMapStringsSep "; " (e: e.name) failed}";

  report = map runRow rows;
in
pkgs.runCommand "golem-minimal-matrix"
  { passAsFile = [ "report" ]; report = lib.concatStringsSep "\n" report; }
  ''
    cp "$reportPath" $out
    echo "minimal-matrix: ${toString (builtins.length rows)} composed & asserted" >&2
  ''
