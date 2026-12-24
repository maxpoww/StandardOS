{
  # SPDX-License-Identifier: GPL-3.0-or-later
  #
  # Standard OS — a Linux distribution built around OPTIONS.
  # Copyright (C) 2026 Max Power
  #
  # This program is free software: you can redistribute it and/or modify
  # it under the terms of the GNU General Public License as published by
  # the Free Software Foundation, either version 3 of the License, or
  # (at your option) any later version. See LICENSE for the full text.
  #
  # ── ── ──
  #
  # Standard OS — ONE flake = a complete Standard PC (roadmap S7).
  #
  #   nixosConfigurations.golem      Max's machine (Slim Pro 9i, nvidia prime)
  #   nixosConfigurations.standard-vm   hardware-free test system:
  #                                  nixos-rebuild build-vm --flake .#standard-vm
  #   nixosConfigurations.standard-iso  the OLD live medium (S9), not the installer:
  #                                  nix build .#old-live-medium → result/iso/golem-*.iso
  #                                  (THE installer ISO is Installer/preinstall's own
  #                                  flake: cd Installer/preinstall && nix build .#iso)
  #
  # The flake IS the distribution: everything a Standard machine needs — the
  # compositor, waverunner (dock/launcher/OPTIONS), options-notify,
  # dictionaries, waveview overview plugin, theming, defaults — comes from
  # here. /etc/nixos remains the live channel-based config until Max cuts
  # over; this tree is its faithful, homedir-assumption-free port.

  description = "Standard OS — one flake, one complete Standard PC";

  inputs = {
    # NixOS's 26.11 channel branch: each of its commits is one Hydra built
    # and tested. The update lane moves the lock to its newest commit once a
    # week and builds every Standard system before publishing (updates/README.md);
    # the jump to the next release is `golem-lane release`.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # waverunner: dock + launcher + OPTIONS surfaces + options-notify +
    # offline dictionaries. Dev loop: point at the local checkout with
    #   nix build --override-input waverunner ~/launcher …
    waverunner = {
      url = "github:maxpoww/launcher";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # waveview: the 3x3 workspace-overview Hyprland plugin (plain
    # default.nix, packaged below). Same --override-input trick for dev.
    waveview-src = {
      url = "github:maxpoww/waveview";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, home-manager, waverunner, waveview-src }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # The revision a system is built from (system.configurationRevision):
      # git's, or, for a build from root's own copy of the checkout (a plain
      # directory: golem-seal-copy, golem-seal-approve), the .golem-rev root
      # wrote into that copy from the commit the checkout names. The
      # checkout never tracks one, so a git build never reads it.
      standardRev = self.rev or self.dirtyRev or
        (if builtins.pathExists ./.golem-rev
         then nixpkgs.lib.removeSuffix "\n" (builtins.readFile ./.golem-rev)
         else "unknown");

      # The waveview plugin must be compiled against the SAME Hyprland the
      # desktop runs: Standard's patched one (desktop/hyprland-overlay.nix, also
      # applied by desktop/hyprland.nix). Stock headers would give it the
      # wrong struct layouts.
      waveview = import "${waveview-src}/default.nix" {
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ (import ./system/Modular/desktop/hyprland-overlay.nix) ];
        };
      };

      # Everything common to every Standard machine. Hardware lives in hosts/.
      standardModules = [
        # Every image/system names the source revision it was built from
        # (`nixos-version --configuration-revision`, and os-release
        # VARIANT_ID-adjacent tooling reads it too): a bug report that cannot
        # name its build is not actionable (release-checklist §1.2). A dirty
        # tree is labeled as such rather than lying with the last commit.
        {
          system.configurationRevision =
            standardRev;
        }
        ./system/configuration.nix
        # The same patched Hyprland the waveview plugin is compiled against
        # (desktop/hyprland-overlay.nix): plugin and compositor must match.
        { nixpkgs.overlays = [ (import ./system/Modular/desktop/hyprland-overlay.nix) ]; }
        ./seam   # Seam: Standard's browser (Mozilla build + policies + chrome script + security update lane)
        home-manager.nixosModules.home-manager
        waverunner.nixosModules.notification-service
        ({ config, ... }: {
          services.options-notify = {
            enable = true;
            enableKdeConnect = true;
          };
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          # The home layer follows the machine's owner (standard.owner) — one
          # knob for the installer, not a name baked into the wiring.
          home-manager.users.${config.standard.owner} = import ./system/home/home.nix;
          home-manager.extraSpecialArgs = { inherit waverunner waveview; };
        })
      ];

      # The installed-Golem composition, as a function of the modules the
      # install flow drops in. ONE definition with three consumers — the
      # eval matrix (CI), the on-medium decision engine (golem-hw-decide),
      # and the install flow itself — so what CI proves, what the stick
      # reports, and what actually gets installed cannot drift apart.
      # Exposed as lib.standard.mkTarget below.
      mkTarget = extra: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = standardModules ++ [ ./system/legacy-names.nix ./hosts/target ] ++ extra;
      };

      # The MODULAR twin of mkTarget (Installing spec): given a facts
      # attrset, compose the base + EXACTLY the leaves the chooser points
      # at + those facts, into an evaluable standard-minimal. The chooser is
      # the single brain here too, so "what the effect matrix proves" and
      # "what golem-install drops into modules.nix" cannot drift. Used by
      # checks.minimal-matrix to assert each chosen leaf's EFFECT on
      # source — build-and-test the hardware modules before any metal.
      mkMinimal = facts: extra: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          home-manager.nixosModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
          }
          ./system/Modular/composition.nix
          { standard.hardware = facts; }
        ]
        ++ map (leaf: ./system/Modular + "/${leaf}")
          (import ./system/Modular/choose.nix { inherit facts; }).leaves
        ++ extra;
      };

      # ONE COMPUTER, FROM ITS OWN FOLDER (/etc/nixos; docs/system/Layout.md).
      # `machine dir` composes what standard-desktop composes, with the machine's
      # files taken from `dir` instead of hosts/target, its facts and lists
      # read as data, and the chooser run at evaluation. Exported as
      # lib.standard.machine: a machine's /etc/nixos/flake.nix is one call to it.
      machine = import ./system/machine {
        inherit nixpkgs home-manager waverunner waveview standardRev;
        standardSrc = self.outPath;
      };

      # 8e — THE ALL-IN BAKED MATRIX (Max, 2026-09-18, the Omarchy model).
      # Every lab hardware class's minimal toplevel, so the installer ISO can
      # carry the whole matrix and install by LOCAL COPY — no network. Its
      # UNION closure (measured ~6.69 GiB → ~4 GiB compressed ISO) is what
      # system.extraDependencies drags onto the medium. A machine whose exact
      # combo isn't a listed fixture still installs offline: all the heavy
      # driver/kernel/firmware paths are present, so its toplevel assembles
      # from baked components.
      bakedFacts = path: (import path { }).standard.hardware;
      # (A test medium bakes less: GOLEM_BAKE_ONLY=qemu,thinkpad with --impure
      # keeps only those machines, and the floor. A pure build reads "": all.)
      bakeOnly = bakedLib.filter (n: n != "") (bakedLib.splitString "," (builtins.getEnv "GOLEM_BAKE_ONLY"));
      bakedFixtures = bakedLib.filter (f: bakeOnly == [ ] || builtins.elem f.name bakeOnly) [
        { name = "acer";     path = ./Installer/preinstall/fixtures/acer-aspire-e5-573/facts.nix; }
        { name = "asus";     path = ./Installer/preinstall/fixtures/asus/golem-hardware.nix; }
        { name = "comodore"; path = ./Installer/preinstall/fixtures/comodore-gm45/facts.nix; }
        { name = "hp";       path = ./Installer/preinstall/fixtures/hp-pavilion-dm4/facts.nix; }
        { name = "lenovo";   path = ./Installer/preinstall/fixtures/lenovo-slim-pro-9-16irp8/facts.nix; }
        { name = "macbook";  path = ./Installer/preinstall/fixtures/macbook-air-2013/facts.nix; }
        { name = "thinkpad"; path = ./Installer/preinstall/fixtures/thinkpad-e15-gen2/facts.nix; }
        { name = "qemu";     path = ./Installer/preinstall/fixtures/qemu-virtio/facts.nix; }
      ];
      # Placeholder filesystems so each toplevel BUILDS (the bake carries the
      # driver/kernel/firmware closures; the real per-machine toplevel — with
      # its own machine.nix + measured hardware-configuration.nix — assembles
      # from these baked components at install). by-label standard/ESP matches
      # what golem-install actually creates. Same shape effect-matrix uses.
      bakedFakeDisk = fw: {
        # UEFI mounts the ESP at /boot; BIOS/GRUB has NO ESP — /boot lives on the
        # root ext4 GRUB already reads (install.nix's BIOS layout is bios-boot +
        # swap + root, no ESP). A baked BIOS toplevel that carries the ESP /boot
        # mount hangs first boot for 90 s on a by-label/ESP device that never
        # appears, then drops to emergency (BIOS VM gate, 2026-09-24). Firmware-
        # split here matches the synthesized hardware-config in install.nix, which
        # only emits the /boot entry for UEFI.
        fileSystems = {
          "/" = { device = "/dev/disk/by-label/standard"; fsType = "ext4"; };
        } // bakedLib.optionalAttrs (fw == "uefi") {
          "/boot" = { device = "/dev/disk/by-label/ESP"; fsType = "vfat"; };
        };
        # HIBERNATION RESUME AT GEN-1 (2026-09-26 audit, .150/.149/.242). The
        # swap partition is created + labeled "swap" on every install path
        # (mkswap -L swap; GPT type 8200), and systemd-gpt-auto swaps it ON at
        # boot — but gpt-auto does NOT emit a `resume=` kernel param, so the
        # DIRECT-COPY gen-1 booted with resume=NONE / /sys/power/resume 0:0:
        # hibernate then power-on gave a FRESH boot, losing the session. The
        # swap/hibernation.nix leaf would set resumeDevice, but only from
        # config.swapDevices, which bakedFakeDisk leaves empty (gpt-auto owns
        # swapon). So point resume straight at the label the installer always
        # writes. This adds ONLY the resume= cmdline param — no swap .device
        # dependency, so it cannot reproduce the 90 s by-label-mount hang the
        # ESP note above warns about; and the label is guaranteed present
        # because the swap is a locked install decision. by-label works for
        # both firmwares and both plain/LUKS layouts (all mkswap -L swap).
        boot.resumeDevice = "/dev/disk/by-label/swap";
        # …AND THE SWAP ITSELF, ON AN ENCRYPTED INSTALL (the rehearsal of
        # 2026-12-09). gpt-auto swaps on a swap PARTITION. An encrypted
        # install's swap is a volume inside the encrypted one
        # (standardvg-swap), which gpt-auto never sees: the first system of an
        # encrypted computer came up with compressed memory as its only swap
        # and could not hibernate (logind: CanHibernate "na") — a battery at
        # 5 % had nowhere to put the session — until its own system took
        # over, a first-boot build and a restart later. The label is the
        # installer's on every layout; where the swap is already on (the
        # plain layouts) this does nothing, and with no such label it does
        # not run.
        systemd.services.golem-baked-swap = {
          description = "Standard: this install's hibernation swap, on";
          wantedBy = [ "multi-user.target" ];
          after = [ "swap.target" ];
          unitConfig.ConditionPathExists = "/dev/disk/by-label/swap";
          serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
          # (Programs by their place in the running system: this module has
          # no package set of its own to name them from.)
          script = ''
            dev=$(/run/current-system/sw/bin/readlink -f /dev/disk/by-label/swap)
            if /run/current-system/sw/bin/grep -q "^$dev " /proc/swaps; then exit 0; fi
            # (Turned on by another hand in the same moment: on is on.)
            /run/current-system/sw/bin/swapon "$dev" || /run/current-system/sw/bin/grep -q "^$dev " /proc/swaps
          '';
        };
        # THE FLOOR'S "boots on anything" initrd (8e HOLE C, 2026-09-18): a baked
        # toplevel is installed by DIRECT COPY, so it NEVER runs
        # nixos-generate-config to measure this machine's disk controller. With
        # only nixpkgs' default initrd set (ahci/nvme/sd_mod/xhci) the initrd
        # cannot find root on any other controller — proven fatal on virtio-blk
        # (root device by-label never appears → systemd-initrd emergency). These
        # make the disk reachable on any common machine at gen-1; the first
        # self-rebuild then measures and trims to the real hardware. Additive to
        # includeDefaultModules, so it only ever ADDS bootability.
        boot.initrd.availableKernelModules = [
          # the proven gap — every virtio disk transport
          "virtio_pci" "virtio_mmio" "virtio_blk" "virtio_scsi"
          # SATA/PATA/AHCI
          "ahci" "ata_piix" "ata_generic" "sata_nv" "sata_via" "sata_sis"
          # NVMe + SCSI disk/cdrom
          "nvme" "sd_mod" "sr_mod"
          # USB storage + host controllers
          "usb_storage" "uas" "xhci_pci" "ehci_pci" "ohci_pci" "uhci_hcd"
          # eMMC/SD
          "sdhci_pci" "mmc_block"
          # common SAS/RAID HBAs
          "mptspi" "megaraid_sas" "mpt3sas"
          # THE CONTROLLERS A STRANGER'S MACHINE HAS (2026-12-23; none is in
          # the lab, so none was ever missed there). On its own machine NixOS
          # finds these by measuring it (nixos-generate-config adds whatever
          # driver holds a storage controller); a copied system measures
          # nothing, so the first start could not find the disk it was just
          # installed on: emergency mode, in English, on a wiped disk.
          # Intel VMD: the NVMe disk sits behind it wherever the firmware has
          # "RST"/"VMD" on, as most Intel laptops from 2020 on ship.
          "vmd"
          # eMMC on Intel Atom/Celeron boards (an ACPI device, not PCI), and
          # UFS, the eMMC of newer small machines.
          "sdhci_acpi" "ufshcd_pci"
          # Hyper-V and VMware guests: their own disk controllers.
          "hv_vmbus" "hv_storvsc" "vmw_pvscsi" "mptsas"
          # Older AMD, VIA, JMicron and Silicon Image boards with the disk
          # controller in IDE mode.
          "pata_atiixp" "pata_amd" "pata_jmicron" "pata_via" "sata_sil" "sata_sil24"
        ];
        # AN ENCRYPTED INSTALL BOOTS AT GEN-1 (2026-10-28, VM: it did not).
        # Encryption is a UEFI-only branch of install.nix: partition 2 is
        # labelled `crypt` (GPT 8309), one LUKS2 container holding an LVM
        # volume group whose `root` LV is labelled golem and whose `swap` LV is
        # labelled swap — so `/` and resume above find them by label once the
        # container is open. But the DIRECT-COPY gen-1 knew nothing of the
        # container: the machine's own luks line (install.nix, by UUID) only
        # reaches the first rebuild, so the initrd never asked for the
        # passphrase and `/` timed out into emergency mode. Every baked UEFI
        # toplevel therefore opens a partition labelled `crypt` if there is one
        # (asking for the passphrase on the boot bar, boot/plymouth; waiting for
        # it as long as it takes, disk/policy); the systemd initrd activates LVM
        # by default. `nofail`: a plain install has no such partition, and its
        # boot neither waits for one nor fails. BOTH firmwares carry it,
        # though a BIOS install is never encrypted: one initrd for both, or the
        # medium carries every initrd twice (+0.5 GB, measured).
        boot.initrd.luks.devices.standard = {
          device = "/dev/disk/by-partlabel/crypt";
          crypttabExtraOpts = [ "nofail" ];
        };
        # …AND READS THE PASSPHRASE IN THE OWNER'S KEYBOARD (IN-1; Max,
        # 2026-12-18: "right keyboard from start 1"). A baked system is the
        # same for every keyboard, so its initrd reads keys as `us` — and the
        # passphrase, typed in the installer under the owner's keymap, came out
        # different on a Spanish or German keyboard: the first start could not
        # open the disk (from the second on, the machine's own system carries
        # the keymap: base/console.nix). The installer writes the owner's keymap
        # to /etc/golem/initrd-vconsole.conf BEFORE the bootloader is installed;
        # GRUB hands it to this initrd as a second one (boot.initrd.secrets:
        # install-grub.pl appends it every time it installs the bootloader, for
        # every generation that asks), and the initrd copies it over its own
        # vconsole.conf (initrd-nixos-copy-secrets, before cryptsetup-pre) —
        # with the keymap loaded only after that copy. Only the keymap: the
        # initrd carries every keymap and no font. A string, never a path: the
        # file is the INSTALLED machine's, read at install time, never the build
        # machine's.
        boot.initrd.secrets."/etc/vconsole.conf" = "/etc/golem/initrd-vconsole.conf";
        boot.initrd.systemd.services.systemd-vconsole-setup.after = [ "initrd-nixos-copy-secrets.service" ];
      };
      # WHAT THE FIRST SYSTEM'S INITRD CAN DRIVE, AS A LIST THE INSTALLER READS
      # (2026-12-23). The list above is a guess at "any common machine", and a
      # wrong guess shows only at the first start, after the disk was wiped.
      # So every baked system says which kernel modules its initrd really
      # holds (the closure NixOS packs, dependencies included), and
      # golem-install compares that with the drivers the running medium bound
      # along the chosen disk's own device chain, BEFORE any write: a disk
      # the first system could not reach is refused with its driver's name.
      bakedInitrdList = { config, pkgs, ... }: {
        # (runCommandLocal: built where it is needed, never fetched. Only the
        # medium's systems have this file, so the update cache has no use for
        # it — and its room is counted: 990 files a version, 941 used on
        # 2026-12-23 with these five lists in it.)
        environment.etc."golem/initrd-modules".source =
          pkgs.runCommandLocal "golem-initrd-modules" { } ''
            find ${config.system.build.modulesClosure}/lib/modules -name '*.ko*' -printf '%f\n' \
              | sed -E 's/\.ko(\..*)?$//; s/-/_/g' | sort -u > $out
            # An empty list would refuse every disk: better no system at all.
            [ "$(wc -l < $out)" -gt 20 ]
          '';
      };
      bakedLib = nixpkgs.lib;
      bakedFirmwares = [ "bios" "uefi" ];
      # The generic FLOOR (Max's never-fail L3): nothing confidently detected →
      # gpu/auto (boots on any GPU) + tier0 + no microcode/power. Baked per
      # firmware so an UNCLASSIFIABLE machine still resolves to a
      # direct-installable, bootable toplevel — never a from-source build.
      bakedFloorFacts = fw: {
        gpu = "auto"; cpuVendor = "unknown"; ramMB = 0;
        chassis = "unknown"; firmware = fw; vmGuest = "none"; hasBluetooth = false;
      };
      # THE FLOOR, FOR A MACHINE WHOSE ONLY WAY ONLINE IS A BROADCOM WI-FI
      # (2026-12-23). The floor is what most strangers' machines install: an
      # exact match needs the same leaf list as a lab machine, down to the
      # memory tier (a MacBook Air like the lab's, with 8 GB instead of 4,
      # already misses). The first start then builds the machine's own system,
      # and needs the internet for it. The plain floor has no driver for the
      # Broadcom cards only `wl` drives (quirks/broadcom-wl.nix: the BCM4360 of
      # the Intel Macs), so such a machine could not go online to fetch the
      # very driver it lacked. This floor is the plain one plus that leaf, and
      # golem-install takes it when the census saw the card (`floorFor`).
      bakedFloorVariants = [
        { tag = ""; floorFor = ""; extra = { }; }
        { tag = "-broadcom"; floorFor = "broadcomWifi"; extra = { broadcomWifi = true; }; }
      ];
      # THE LANGUAGE DIMENSION (2026-09-25). A baked toplevel is installed by
      # DIRECT COPY — no rebuild — so the chosen language has to be BAKED IN, not
      # applied by a target-side `nixos-rebuild` (that convergence ran a full
      # kernel/initrd rebuild and died on the 2 GB comodore — exactly the
      # target build 8e exists to avoid). Each locale variant SHARES the whole
      # closure (kernel, initrd, packages, and — via base/locale.nix's fixed
      # supportedLocales — one locale-archive); only /etc/locale.conf + the
      # session LANG differ, a few tiny paths. So this multiplies the MANIFEST,
      # not the ISO size. Keep it to the languages actually offered/tested; an
      # unbaked choice falls back to the en_US baked (boots, English) below.
      # THE DESKTOP IS BAKED (Max, 2026-10-01: "tomorrow i will install it
      # manually and it should work out of the box on the last Standard version").
      # Before, the ISO baked the stage-0 minimal: an install booted to a text
      # login and stayed there until someone set standard.flakeAttr and ran
      # rebuild — the lab laptops only had desktops because they were
      # moved onto #standard-desktop by hand. Now gen-1 IS the desktop (Hyprland,
      # the dock + OPTIONS, Seam, the apps, ups…), installed by direct copy,
      # offline, nothing compiled on the machine. first-boot then converges it
      # onto the machine's measured hardware + answers as standard-desktop (the
      # desktop leaf sets standard.flakeAttr), and every derivation it needs is
      # already on the disk from the bake.
      bakeDesktop = true;
      # English only: evaluating every machine × firmware × language as a full
      # desktop took 28 GB on the dev box and was stopped (2026-10-01). Another
      # language chosen at install gets the en_US variant (the installer's own
      # fallback) and arrives with first-boot's rebuild, live after one reboot.
      bakeLocales = if bakeDesktop
        then [ "en_US.UTF-8" ]
        else (import ./system/golem-locales.nix).baked;   # memory-safe core; `.all` is the archive
      mkBakedEntry = { name, firmware, isFloor, facts, locale, floorFor ? "" }:
        let
          leaves = (import ./system/Modular/choose.nix { inherit facts; }).leaves;
          baked = mkMinimal facts ([
            (bakedFakeDisk firmware)
            bakedInitrdList
            { standard.locale.defaultLocale = locale; }
          ]
          # THE /etc/nixos LAYOUT FROM THE FIRST GENERATION (2026-11-19,
          # docs/system/Layout.md): the baked system is what an install
          # boots, so it is a system of the layout the installer lays down —
          # no checkout in a home, the layout's own update, dock installs and
          # first-boot step. What it keeps as "the folder I was built from"
          # is Standard as the medium carries it: what recover puts back
          # in /etc/nixos/standard when a machine goes back to this system.
          ++ machine.layoutModules (if bakeDesktop then "desktop" else "minimal")
          ++ [
            ({ pkgs, ... }: {
              standard.machine = {
                source = self.outPath;
                profile = if bakeDesktop then "desktop" else "minimal";
                folder = pkgs.linkFarm "golem-baked-folder" [ { name = "standard"; path = self.outPath; } ];
              };
            })
          ]
          ++ bakedLib.optionals bakeDesktop [
            # THE REAL OPTIONS DESKTOP baked into gen-1 — the standard-desktop
            # wiring (Hyprland + waverunner's bar/dock + options-notify,
            # hyprland.lua, Beam), so a reflash boots straight into the real
            # desktop, no online climb. waverunner/waveview passed as at the
            # standard-desktop attr; the owner's app list stays out.
            ./system/Modular/desktop/default.nix
            waverunner.nixosModules.notification-service
            ({ config, ... }: {
              services.options-notify.enable = true;
              home-manager.backupFileExtension = "before-golem";
              home-manager.users.${config.standard.owner} = import ./system/home/home.nix;
              home-manager.extraSpecialArgs = { inherit waverunner waveview; };
            })
          ]
          ++ [
            # "FINISHING THE INSTALLATION" (system/machine/setup-screen.nix;
            # proyectos/pantalla-terminando-de-instalar.md): the first start
            # after an install builds this machine's own system on tty1,
            # before any desktop, and restarts into it. Only the medium's
            # systems carry it — a machine's own never do. A clock earlier
            # than this Standard's own commit is a wrong clock.
            {
              standard.setup.screen.enable = true;
              standard.setup.notBefore = self.lastModified;
            }
          ]);
        in {
          inherit name firmware isFloor leaves locale floorFor;
          key = bakedLib.concatStringsSep ":" (leaves ++ [ locale ]);
          toplevel = baked.config.system.build.toplevel;
          # (For checks.baked-initrd: what this system's initrd is asked to hold.)
          initrdModules = baked.config.boot.initrd.availableKernelModules
            ++ baked.config.boot.initrd.kernelModules;
          grubDevices = baked.config.boot.loader.grub.devices;
          grubPrepare = baked.config.boot.loader.grub.extraPrepareConfig;
          initrdList = baked.config.environment.etc."golem/initrd-modules".source;
          # (For checks.bake-setup-screen: every baked system shows the screen,
          # and carries the build the installer runs before its one restart —
          # without it the installer's step 5d would skip, unsaid.)
          setupScreen = baked.config.standard.setup.screen.enable
            && baked.config.systemd.services ? golem-setup
            && !baked.config.systemd.timers.golem-first-boot.enable
            && bakedLib.elem baked.config.standard.setup.buildCommand baked.config.environment.systemPackages;
        };
      # COVERAGE: every class in BOTH firmwares (firmware picks grub-bios vs
      # grub-efi → a different leaf-list), plus the floor in both. So any
      # reachable leaf-list has a baked, direct-installable match; anything
      # unmatched falls to the floor for its firmware.
      bakedRaw =
        (bakedLib.concatMap (f:
          bakedLib.concatMap (fw:
            map (loc: mkBakedEntry {
              name = "${f.name}-${fw}-${loc}"; firmware = fw; isFloor = false;
              facts = (bakedFacts f.path) // { firmware = fw; }; locale = loc;
            }) bakeLocales) bakedFirmwares) bakedFixtures)
        ++ bakedLib.concatMap (fw:
             bakedLib.concatMap (v:
               map (loc: mkBakedEntry {
                 name = "floor${v.tag}-${fw}-${loc}"; firmware = fw; isFloor = true;
                 facts = bakedFloorFacts fw // v.extra; locale = loc;
                 inherit (v) floorFor;
               }) bakeLocales) bakedFloorVariants) bakedFirmwares;
      # Dedupe by leaf-list KEY for the linkFarm (many collapse — intel-legacy-
      # bios recurs across hp/comodore/etc.); its CLOSURE is what
      # system.extraDependencies bakes onto the medium. The MANIFEST keeps every
      # named entry so golem-install can match exactly OR fall to a floor by
      # firmware — installing by DIRECT COPY (nixos-install --system <baked>),
      # no rebuild, so the eval-mismatch that broke the seed-rebuild can't happen.
      bakedUnique = builtins.attrValues
        (builtins.listToAttrs (map (e: { name = e.key; value = e; }) bakedRaw));
      bakedMatrix = nixpkgs.legacyPackages.${system}.linkFarm "golem-baked-matrix"
        (map (e: { name = e.key; path = e.toplevel; }) bakedUnique);
      bakedManifest = nixpkgs.legacyPackages.${system}.writeText "golem-baked-manifest.json"
        (builtins.toJSON (map (e: {
          inherit (e) name firmware isFloor leaves locale floorFor;
          toplevel = "${e.toplevel}";
        }) bakedRaw));

      # The desktop stage on hosts/vm.nix's machine: standard-desktop-vm, and the
      # update lane's boot test (updates/boot-test.nix), which boots it.
      desktopVmModules = [
        {
          system.configurationRevision =
            standardRev;
        }
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
        }
        ./system/Modular/composition.nix
        ./system/Modular/desktop/default.nix
        waverunner.nixosModules.notification-service
        ({ config, ... }: {
          services.options-notify.enable = true;
          home-manager.backupFileExtension = "before-golem";
          home-manager.users.${config.standard.owner} = {
            imports = [ ./system/home/home.nix ];
          };
          home-manager.extraSpecialArgs = { inherit waverunner waveview; };
        })
        ./hosts/vm.nix
        ./hosts/vm-desktop.nix
      ];
    in
    {
      packages.${system} = {
        inherit waveview bakedMatrix bakedManifest;

        # What the update lane builds before it publishes a version, and
        # whose pieces go into that version's cache (updates/README.md).
        # The first minute of a session in the boot test's VM: login, keyring,
        # a screenshot, a crash coming back locked (updates/session-test.nix).
        # A package, not a check: the lane does not run it.
        session-test = import ./updates/session-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };
        # The lock screen made to fail in every way we know of: killed,
        # crashed, its config gone, a switch under it, a sleep, the desktop
        # crashing under it (updates/lock-test.nix). By hand, as session-test.
        lock-test = import ./updates/lock-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };
        # Ten wrong passwords survive a restart: the login's lock screen is
        # the countdown again (updates/lockout-reboot-test.nix, 2026-12-04).
        # By hand, as lock-test.
        lockout-reboot-test = import ./updates/lockout-reboot-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };
        # The lock screen's look at its edges: screens plugged in while
        # locked, its film's player killed, a still lock that rests
        # (updates/lock-edge-test.nix). By hand, as lock-test.
        lock-edge-test = import ./updates/lock-edge-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };
        # An empty battery end to end: the dock's countdown before the
        # hibernate, on the lock screen, the charger, an unlock, a sleep and
        # its wake (updates/battery-test.nix). By hand, as lock-test.
        battery-test = import ./updates/battery-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };

        update-gate = import ./updates/gate.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit bakedUnique mkBakedEntry;
          synthetic = [
            { name = "nvidia-turing";     path = ./Installer/preinstall/fixtures/synthetic-nvidia-desktop-turing/facts.nix; }
            { name = "nvidia-pre-turing"; path = ./Installer/preinstall/fixtures/synthetic-nvidia-desktop-pre-turing/facts.nix; }
            { name = "amd-nvidia-laptop"; path = ./Installer/preinstall/fixtures/synthetic-amd-nvidia-laptop/facts.nix; }
          ];
        };

        # The Arc-1 deliverable (September): one command, one bootable
        # Standard — the old live medium. It installs nothing. It was called
        # `iso` until 2026-12-08, the same word as the installer's own output
        # (Installer/preinstall: `nix build .#iso`), and a `nix build .#iso`
        # typed one folder too high cut the wrong image without a word.
        old-live-medium = self.nixosConfigurations.standard-iso.config.system.build.isoImage;
      };

      # The machine's folder as the installer writes it (/etc/nixos):
      #   nix flake new -t github:maxpoww/StandardOS /etc/nixos
      templates.default = {
        path = ./system/machine/template;
        description = "A Standard machine's own folder (/etc/nixos): flake.nix, configuration.nix, modules/, machine/";
      };

      # Policy the install flow consumes as code, not copies (the one
      # rule, spec §2). Hibernation is locked in, so every install carries
      # disk swap sized by THIS rule — the flow asks the flake:
      #   nix eval <src>#lib.standard.swapForHibernationMB --apply "f: f $ram_mb"
      lib.standard = {
        # A machine from its folder: { nixosConfigurations; system; }.
        inherit machine;

        # The hibernation image is capped by RAM, but at hibernate time the
        # disk swap also absorbs what zram held — RAM plus a tenth (2 GiB
        # floor), rounded up to whole GiB, keeps both with room to spare.
        # 4 GB → 6 GiB, 8 GB → 10 GiB, 16 GB → 18 GiB, 32 GB → 36 GiB.
        swapForHibernationMB = ramMB:
          let margin = if ramMB / 10 > 2048 then ramMB / 10 else 2048;
          in ((ramMB + margin + 1023) / 1024) * 1024;

        # The target composition (see the let-binding for why it is shared).
        inherit mkTarget;

        # The decision surface: facts in, "here is exactly what Standard
        # chose" out. The medium's golem-hw-decide calls this with the
        # probe's freshly written golem-hardware.nix, so an audit over SSH
        # and CI's matrix are two questions asked of ONE composition.
        decide = import ./system/hardware/decide.nix {
          lib = nixpkgs.lib;
          inherit mkTarget;
          inherit (self.lib.standard) swapForHibernationMB;
        };

        # The post-install ASK surface (postinstall/postinstall.md): facts
        # in, the list of questions THIS machine triggers out. golem-install
        # calls this once, at install time, and drops the result into
        # hosts/target/postinstall-questions.json — decide answers what
        # Standard chose; this answers what Standard deliberately did NOT choose.
        postinstallQuestions = import ./system/hardware/postinstall.nix {
          lib = nixpkgs.lib;
          inherit mkTarget;
        };

        # The keyboard table (the installer's step 2, as data). One answer
        # in, every setting an installed machine needs out — and the same
        # table CI verifies against kbd + xkeyboard-config, so the surface
        # cannot carry a name the packages do not know:
        #   nix eval .#lib.standard.keyboards.derive --apply 'f: f "colemak"'
        #   nix eval --raw .#lib.standard.keyboards.table
        keyboards = import ./system/hardware/keyboards.nix {
          lib = nixpkgs.lib;
        };

        # The timezone step. The ZONE LIST is not here — tzdata ships it and
        # the medium carries it, so the surface reads it at runtime and
        # there is no second copy to drift. What is here is the default a
        # language implies, which is the only part needing a human.
        timezones = import ./system/timezones.nix {
          lib = nixpkgs.lib;
        };
      };

      # The eval matrix (GolemInstall.md §8): every fact permutation — the
      # committed lab fixtures included — evaluates as a full standard-target
      # system with semantic assertions. `nix flake check`, or directly:
      # `nix build .#checks.x86_64-linux.facts-matrix`.
      checks.${system} = {
        facts-matrix = import ./system/hardware/matrix.nix {
          lib = nixpkgs.lib;
          inherit pkgs mkTarget;
          inherit (self.lib.standard) keyboards;
        };

        # The chooser's chosen-list assertions (Installing constitution
        # rule 4): every lab fixture pinned to its exact pointer list,
        # nvidia machines pinned to their loud refusal until their
        # leaves land. A rule change in Modular/choose.nix that moves a
        # machine's list fails here.
        # Going back a version keeps what belongs to the machine, not to a
        # version (lab.nix): recover's own helper, run on made-up trees.
        recover-standing = nixpkgs.legacyPackages.${system}.runCommand "golem-recover-standing"
          { nativeBuildInputs = [ nixpkgs.legacyPackages.${system}.git ]; } ''
          export HOME=$TMPDIR
          mkdir t && cp ${./system/Modular/base/recover-standing.sh} t/recover-standing.sh \
            && cp ${./system/Modular/base/recover-standing-test.sh} t/recover-standing-test.sh
          bash t/recover-standing-test.sh > $TMPDIR/log || { cat $TMPDIR/log; exit 1; }
          cp $TMPDIR/log $out
        '';

        chooser-matrix = import ./system/Modular/matrix.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
          choose = import ./system/Modular/choose.nix;
        };

        # The EFFECT matrix (Installing, Max 2026-09-10: build & test the
        # hardware modules on source): compose each machine's chosen
        # leaves via mkMinimal and assert the evaluated config. A leaf
        # whose values drift fails here, before metal.
        # A version must boot, not only build: the desktop stage in a VM, up
        # to the owner's desktop (updates/boot-test.nix). The lane runs every
        # check before it publishes.
        boot-test = import ./updates/boot-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          modules = desktopVmModules;
          specialArgs = { standardSrc = self; };
        };

        # …and the same on THE LAYOUT INSTALLS RUN (F10 of the build plan,
        # 2026-11-25): a desktop machine of the /etc/nixos layout, from its
        # own folder (system/machine/fixtures/qemu-desktop: QEMU's measured
        # facts, the desktop profile), composed exactly as `machine` composes
        # an installed computer — the chooser at evaluation, the layout's own
        # update, apps and answers.
        machine-boot-test =
          let m = machine ./system/machine/fixtures/qemu-desktop; in
          import ./updates/boot-test.nix {
            pkgs = nixpkgs.legacyPackages.${system};
            inherit (m) modules specialArgs;
            name = "golem-machine-boot";
          };

        minimal-matrix = import ./system/Modular/effect-matrix.nix {
          lib = nixpkgs.lib;
          inherit pkgs mkMinimal;
        };

        # The stage-1 DESKTOP effect matrix (Phase B): compose the desktop
        # bundle onto real fixtures and assert the composed desktop config —
        # Hyprland under uwsm, greetd, uinput — before a metal climb.
        desktop-matrix = import ./system/Modular/desktop-matrix.nix {
          lib = nixpkgs.lib;
          inherit pkgs mkMinimal waverunner waveview;
        };

        # THE MODULES (system/modules: Gaming, Development…): nothing is on
        # until asked, each program comes with the system it needs, no
        # selection makes the owner root, the selection file is data.
        modules-matrix = import ./system/modules/matrix.nix {
          lib = nixpkgs.lib;
          inherit pkgs mkMinimal waverunner;
        };

        # The keyboard table's names, against the packages that consume
        # them. facts-matrix proves an evaluated config says what we meant;
        # it cannot prove `console.keyMap = "gb"` is a keymap that exists.
        # This can, and it runs in seconds rather than minutes.
        keyboard-table = import ./system/hardware/keyboard-check.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
          inherit (self.lib.standard) keyboards;
        };

        # Every language's default zone, against tzdata. Europe/Kiev was
        # right for twenty years and is now Europe/Kyiv; only tzdata knows.
        timezone-defaults = import ./system/timezone-check.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
          inherit (self.lib.standard) timezones;
        };
        # The /etc/nixos layout: the template made into machines from the lab
        # fixtures' facts, composed by lib.standard.machine and asserted.
        machine-layout = import ./system/machine/check.nix {
          lib = nixpkgs.lib;
          inherit pkgs machine;
        };

        # The first boot's tries (machine/first-boot.nix), on its own script
        # with its programs stood in for: a download dropped half-way is tried
        # again in the same run, no network or tries that keep failing mean
        # again in an hour — never a dead end.
        first-boot-retry = import ./system/machine/test/first-boot-retry.nix {
          lib = nixpkgs.lib;
          inherit pkgs machine;
        };

        # THE "FINISHING THE INSTALLATION" SCREEN (system/machine/setup):
        # nix's own progress, read from a log nix really wrote — the bytes
        # expected and downloaded, the builds, a bar that never goes back,
        # across a retry too (setup/test/progress-test.sh).
        setup-progress = pkgs.runCommand "golem-setup-progress" { nativeBuildInputs = [ pkgs.jq ]; } ''
          cp -r ${./system/machine/setup} setup
          bash setup/test/progress-test.sh > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          cp log $out
        '';

        # …and its screen (setup/screen.sh), every state the orchestrator
        # writes, in the eight languages, at 80×25, 100×37 and 240×67: every
        # line fits, the installer's 42-cell bar, no English left in a
        # translated frame, every letter one the console font draws, and the
        # 80×25 frames the committed golden files (setup/test/golden).
        setup-screen-states = pkgs.runCommand "golem-setup-screen-states" { nativeBuildInputs = [ pkgs.jq ]; } ''
          mkdir -p system/machine
          cp -r ${./system/machine/setup} system/machine/setup
          cp -r ${./system/i18n} system/i18n
          chmod -R u+w system
          bash system/machine/setup/test/screen-test.sh > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          cp log $out
        '';

        # …and its orchestrator (setup/run.sh), its build (setup/worker.sh)
        # and its ExecStopPost (setup/after.sh), on their own scripts with
        # every program stood in for: the network dropping, offline, "use it
        # now", GitHub down, no published pieces, the ladder to the desktop, a
        # full disk, out of memory, the battery, Wi-Fi, a portal, the clock,
        # the memory stick, a crash (setup/test/orchestrator-test.sh, ~1 min);
        # and golem-setup-finished, at the next start (setup/test/finished-test.sh).
        setup-orchestrator = pkgs.runCommand "golem-setup-orchestrator"
          { nativeBuildInputs = [ pkgs.jq pkgs.util-linux pkgs.procps ]; } ''
          cp -r ${./system/machine/setup} setup
          bash setup/test/orchestrator-test.sh > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          # …and how each start knows the build is done (setup/finished.sh).
          bash setup/test/finished-test.sh > log2 2>&1 || { cat log2; exit 1; }
          tail -n 1 log2 >&2
          cat log log2 > $out
        '';

        # …and the installer's own build of it, before its one restart
        # (setup/install-build.sh; Installer/preinstall/install.nix, 5d; U1,
        # Max 23-Dec): every way it ends — built, the newest version without
        # published pieces, GitHub down, no internet, too little memory, the
        # battery, a clock in 2009, out of memory, a full disk, a stall, the
        # cap, ESC, a stop — with every program stood in for: the pending
        # file is removed only by a finished build, it always exits 0, and
        # nothing is left running (setup/test/install-build-test.sh).
        install-own-build = pkgs.runCommand "golem-install-own-build"
          { nativeBuildInputs = [ pkgs.jq pkgs.util-linux pkgs.procps pkgs.gawk ]; } ''
          cp -r ${./system/machine/setup} setup
          bash setup/test/install-build-test.sh > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          cp log $out
        '';

        # …and the installer's own Wi-Fi step and third bar, driven in a
        # pseudo-terminal from the first question to the last line, with
        # nmcli and curl stood in for: no card or internet already → no step;
        # the list, a wrong password asked again (masked, never on a command
        # line), the right one kept for the new system (600), "continue
        # without internet", ESC on the list and during the build, Spanish
        # (Installer/preinstall/mockup/test/network-step-test.py).
        installer-network-step = pkgs.runCommand "golem-installer-network-step"
          { nativeBuildInputs = with pkgs; [ python3 bash jq coreutils gnugrep gnused gawk findutils util-linux ncurses procps ]; } ''
          mkdir -p Installer/preinstall system/machine
          cp -r ${./Installer/preinstall/mockup} Installer/preinstall/mockup
          cp -r ${./system/machine/setup} system/machine/setup
          cp -r ${./system/i18n} system/i18n
          chmod -R u+w .
          export TZDIR=${pkgs.tzdata}/share/zoneinfo BASH_FOR_TEST=${pkgs.bash}/bin/bash HOME=$TMPDIR
          for c in nocard online later wifi without esclist escbuild es; do
            echo "-- $c" >> log
            python3 Installer/preinstall/mockup/test/network-step-test.py Installer/preinstall/mockup/install-cli $c >> log 2>&1 \
              || { cat log; exit 1; }
          done
          grep -c '^ok' log >&2
          cp log $out
        '';

        # The medium's Broadcom rescue (Installer/preinstall/wl-rescue.sh): its
        # decisions with modprobe, insmod, rmmod and the kernel stood in for —
        # never without the census's broadcomWifi, never a card another driver
        # drives, the in-tree holders out only then, put back when wl brings
        # up nothing (test/wl-rescue-test.sh). Untried on hardware.
        installer-wl-rescue = pkgs.runCommand "golem-installer-wl-rescue"
          { nativeBuildInputs = [ pkgs.jq ]; } ''
          mkdir -p Installer/preinstall
          cp ${./Installer/preinstall/wl-rescue.sh} Installer/preinstall/wl-rescue.sh
          cp -r ${./Installer/preinstall/test} Installer/preinstall/test
          chmod -R u+w Installer
          bash Installer/preinstall/test/wl-rescue-test.sh > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          cp log $out
        '';

        # …and the screen run for real (system/machine/test/setup-vm.nix): a
        # Standard desktop with the screen on and an upstream that is its
        # internet (a slowed binary cache of paths built at test time, HTTPS
        # for cache.nixos.org and GitHub, NTP); `update` alone is a stand-in
        # that really downloads and builds. The golden path in Spanish, the
        # normal start after it, no network, a drop, a stall, a power cut, a
        # power-off, the battery, a clock in 2009 (NTP and not), GitHub down,
        # the ladder to the desktop, the screen killed, the gates and the
        # inhibitor, a slow disk, the memory stick still in.
        # Every system the medium bakes shows the screen at its first start
        # (and has no first-boot timer), and has golem-setup-build for the
        # installer's own build (install.nix 5d): the systems installs copy.
        bake-setup-screen =
          let without = builtins.filter (e: !e.setupScreen) bakedUnique; in
          if without != [ ] then
            throw "bake-setup-screen: baked without the first start's screen: ${bakedLib.concatMapStringsSep ", " (e: e.key) without}"
          else pkgs.writeText "golem-bake-setup-screen"
            (bakedLib.concatMapStringsSep "\n" (e: "ok ${e.key}") bakedUnique);

        # WHAT A STRANGER'S MACHINE NEEDS OF THE SYSTEMS THE MEDIUM BAKES
        # (2026-12-23), held here because no lab machine would notice:
        # (1) every baked system's initrd is asked for the disk controllers
        #     outside the lab (Intel VMD, eMMC as an ACPI device, Hyper-V,
        #     VMware) beside the common ones, and the list it hands the
        #     installer (etc/golem/initrd-modules, the closure really packed)
        #     has them — a name the kernel lacks fails that build;
        # (2) a baked BIOS system puts GRUB on the disk found at install time
        #     (/dev/standard-boot-disk and the hook that makes it), never on a
        #     fixed /dev/sda;
        # (3) both firmwares have a floor for a machine whose Wi-Fi only `wl`
        #     drives, the plain floor has no `wl`, and no two floors answer
        #     the installer's one question the same way.
        baked-reach =
          let
            lib = bakedLib;
            wantInitrd = [
              "ahci" "nvme" "sd_mod" "usb_storage" "uas" "xhci_pci"
              "virtio_blk" "virtio_scsi" "virtio_pci" "sdhci_pci" "mmc_block"
              "vmd" "sdhci_acpi" "ufshcd_pci" "hv_vmbus" "hv_storvsc" "vmw_pvscsi"
            ];
            noInitrd = builtins.filter (e: !(lib.all (m: builtins.elem m e.initrdModules) wantInitrd)) bakedUnique;
            bios = builtins.filter (e: e.firmware == "bios") bakedUnique;
            badGrub = builtins.filter (e:
              e.grubDevices != [ "/dev/standard-boot-disk" ]
              || !(lib.hasInfix "standard-boot-disk" e.grubPrepare)) bios;
            floors = builtins.filter (e: e.isFloor) bakedRaw;
            wl = "quirks/broadcom-wl.nix";
            floorOf = fw: for: builtins.filter (e: e.firmware == fw && e.floorFor == for && e.locale == "en_US.UTF-8") floors;
            badFloor = lib.concatMap (fw:
              let plain = floorOf fw ""; bcm = floorOf fw "broadcomWifi"; in
              lib.optional (builtins.length plain != 1) "${fw}: ${toString (builtins.length plain)} plain floors"
              ++ lib.optional (builtins.length bcm != 1) "${fw}: ${toString (builtins.length bcm)} Broadcom floors"
              ++ lib.optional (lib.any (e: builtins.elem wl e.leaves) plain) "${fw}: the plain floor carries wl"
              ++ lib.optional (lib.any (e: !(builtins.elem wl e.leaves)) bcm) "${fw}: the Broadcom floor has no wl") bakedFirmwares;
            one = builtins.head bakedUnique;
          in
          if noInitrd != [ ] then
            throw "baked-reach: an initrd is not asked for every disk controller: ${lib.concatMapStringsSep ", " (e: e.key) noInitrd}"
          else if badGrub != [ ] then
            throw "baked-reach: a baked BIOS system puts GRUB on a fixed disk: ${lib.concatMapStringsSep ", " (e: "${e.key} -> ${toString e.grubDevices}") badGrub}"
          else if badFloor != [ ] then
            throw "baked-reach: the floors: ${lib.concatStringsSep "; " badFloor}"
          else pkgs.runCommand "golem-baked-reach" { } ''
            for m in ${lib.concatStringsSep " " wantInitrd}; do
              grep -qxF "$m" ${one.initrdList} || { echo "baked-reach: $m is not in the initrd of ${one.key}"; exit 1; }
            done
            { echo "ok ${toString (builtins.length bakedUnique)} baked systems"; wc -l < ${one.initrdList}; } > $out
          '';

        setup-vm = import ./system/machine/test/setup-vm.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit machine;
        };

        # …on 2 GB (the floor of what Standard installs on): a build that
        # runs out of memory is killed by the kernel, the screen is not
        # (OOMScoreAdjust), and the try after it — one build at a time —
        # finishes.
        setup-vm-2gb = import ./system/machine/test/setup-vm.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit machine;
          variant = "2gb";
        };

        # …and with Wi-Fi alone (no cable to the upstream): simulated radios
        # (mac80211_hwsim), an access point with WPA2 and one that leads
        # nowhere, the radio switched off, a wrong password and the right one;
        # the network file root's alone, the password never on a command line.
        setup-vm-wifi = import ./system/machine/test/setup-vm.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit machine;
          variant = "wifi";
        };

        # The dock's Modules → machine/modules.list: the owner's file, good
        # lines and hostile ones, through the helper's own checker.
        machine-modules-lines = import ./system/machine/test/modules-lines.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
        };

        # Golem's diary (base/diary.nix): what a line is made of, that
        # nothing said in one is ever run, and how it reads back.
        diary = import ./system/Modular/base/diary-test.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
        };

        # Ports that open only at home (base/home-network.nix): which
        # interfaces get them, against a made-up NetworkManager and iptables.
        home-network = import ./system/Modular/base/home-network-test.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
        };

        # …and on two real computers: one tries to reach the other's home
        # port before, while and after its network is marked as home.
        home-network-vm = import ./system/Modular/base/home-network-vm-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
        };

        # The owner's account taking its name at the first rebuilt system
        # (base/users.nix): same uid, its home moved, and the desktop's files
        # that named the old home following it (the first restart's lock
        # screen stood without its picture, 2026-12-14).
        owner-rename-vm = import ./system/Modular/base/owner-rename-vm-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
        };

        # Ask Golem's model, sealed (base/ai.nix), on a real computer: the
        # verified download, the owner's start and stop, the socket only the
        # owner opens, and what the running model can reach (a stand-in for
        # llama-server reports it from inside its unit).
        ai-model-vm = import ./updates/ai-model-test.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          # …and the owner's side, golem-gate, once the dock's pin has it.
          gate = waverunner.packages.${system}.golem-gate or null;
        };

        # When the updates wait (base/update-wait.nix): what "the owner is
        # busy" is taken from, and that it delays a job and never prevents it.
        update-wait = import ./system/Modular/base/update-wait-test.nix {
          lib = nixpkgs.lib;
          inherit pkgs;
        };

        # The dock's installs, run for real on a machine with a real owner:
        # waverunner-apply as an installed Standard runs it, the rebuild
        # alone replaced by a stand-in (system/machine/test/apply-vm.nix).
        machine-apply-vm = import ./system/machine/test/apply-vm.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit machine;
        };

        # The layout's UPDATE, run for real on a made-up upstream: Standard
        # checked out as root's own copy, updated with this machine's edits
        # kept and the conflicting ones set aside, a build that fails, a
        # network that fails, the nightly wave, going back. The machine's
        # own commands, the rebuild alone replaced by a stand-in
        # (system/machine/test).
        # …and golem-rebuild's own rules for the first start's screen (a
        # progress log, the published-cache rule): the real golem-rebuild of
        # a machine, its two programs stood in for (test/rebuild.sh).
        machine-update =
          let
            cmds = import ./system/machine/test/commands.nix { inherit machine; };
            c = (machine ./system/machine/fixtures/qemu).system.config;
            stubs = pkgs.runCommand "golem-rebuild-stubs" { } ''
              mkdir -p $out/bin
              cat > $out/bin/nixos-rebuild <<'EOF'
              #!${pkgs.bash}/bin/bash
              echo "$*" >> "$T/calls"
              echo '@nix {"action":"start","id":1,"level":0,"parent":0,"text":"","type":102}' >&2
              rc=$(cat "$T/rc")
              if [ "$rc" != 0 ]; then echo '@nix {"action":"msg","level":0,"msg":"error: the stand-in failed"}' >&2; fi
              exit "$rc"
              EOF
              cat > $out/bin/golem-cache-args <<'EOF'
              #!${pkgs.bash}/bin/bash
              case "$(cat "$T/cache")" in
                args) printf '%s\n' --option extra-substituters https://cache.example ;;
                75) exit 75 ;;
              esac
              exit 0
              EOF
              chmod +x $out/bin/*
            '';
            rebuild = pkgs.writeScript "golem-rebuild-under-test"
              (builtins.replaceStrings
                [ "${c.system.build.nixos-rebuild}" "${c.standard.update.cacheArgs}" ]
                [ "${stubs}" "${stubs}" ]
                c.standard.rebuild.text);
          in
          pkgs.runCommand "golem-machine-update" { } ''
            ${cmds}/bin/bash ${./system/machine/test/update.sh} ${cmds} > log 2>&1 || { cat log; exit 1; }
            tail -n 1 log >&2
            PATH=${cmds}/bin ${cmds}/bin/bash ${./system/machine/test/rebuild.sh} ${rebuild} > log2 2>&1 || { cat log2; exit 1; }
            tail -n 1 log2 >&2
            cat log log2 > $out
          '';

        # A NEW VERSION ON TRIAL (boot/trial.nix; IN-3): armed after a rebuild,
        # kept once the desktop is up, gone back from when GRUB had to, and
        # the starts chosen by hand — the command on a made-up machine, its
        # places under /tmp/trial-world (system/machine/test/trial.sh).
        machine-trial =
          let
            world = "/tmp/trial-world";
            cmd = import ./system/Modular/boot/trial-command.nix {
              inherit pkgs;
              lib = nixpkgs.lib;
              owner = "tester";
              profiles = "${world}/profiles";
              grubDir = "${world}/boot/grub";
              stateDir = "${world}/state";
              booted = "${world}/booted";
              current = "${world}/current";
              notesDir = "${world}/notes";
              lockFile = "${world}/rebuild.lock";
              desktopUp = pkgs.writeShellScript "desktop-up" "[ -e ${world}/desktop-up ]";
              # nix-env -p <profile> --switch-generation <n>: the link moves.
              nixEnv = toString (pkgs.writeShellScript "nix-env" ''
                ln -sfn "system-$4-link" "$2"
              '');
              pause = 0;
              tries = 3;
            };
            tools = pkgs.buildEnv {
              name = "golem-trial-tools";
              paths = with pkgs; [ bash coreutils util-linux gnugrep gnused grub2 ];
              ignoreCollisions = true;
            };
          in
          pkgs.runCommand "golem-machine-trial" { } ''
            ${tools}/bin/bash ${./system/machine/test/trial.sh} ${cmd} ${tools} > log 2>&1 || { cat log; exit 1; }
            tail -n 1 log >&2
            cp log $out
          '';

        # The idle suspend (home/idle.nix), against a made-up systemctl: it
        # waits for a running install or update (a one-shot unit that runs
        # is "activating", which `is-active` calls a failure: the guard that
        # asked that way never held), suspends when the job ends, and is
        # called off when the owner comes back.
        idle-suspend =
          let
            c = (machine ./system/machine/fixtures/thinkpad).system.config;
            script = c.home-manager.users.${c.standard.owner}.standard.home.idleSuspend;
          in
          pkgs.runCommand "golem-idle-suspend-test" { nativeBuildInputs = [ pkgs.procps ]; } ''
            ${pkgs.bash}/bin/bash ${./system/home/idle-test.sh} ${script} > log 2>&1 || { cat log; exit 1; }
            tail -n 1 log >&2
            cp log $out
          '';

        # The airplane key and the Wi-Fi key (home/airplane-key.sh), against a
        # made-up nmcli, rfkill, bluetoothctl and dock: a press the kernel's
        # rfkill handler or the firmware already took switches nothing (never
        # a second toggle; only the dock's switch is told); any other goes
        # through the dock's Airplane mode switch when it answers, else turns
        # Wi-Fi and Bluetooth off and back as the dock does.
        airplane-key = pkgs.runCommand "golem-airplane-key-test" { } ''
          ${pkgs.bash}/bin/bash ${./system/home/airplane-key-test.sh} ${./system/home/airplane-key.sh} > log 2>&1 || { cat log; exit 1; }
          tail -n 1 log >&2
          cp log $out
        '';

        # The weekly store check (base/store-check.nix) on a spinning disk,
        # against a made-up machine: it reads nothing while someone is at the
        # computer, reads once the screen has been locked a while on the
        # charger, stops when they come back, never on the battery; on a
        # solid-state disk it reads at once (2026-12-13, the ASUS).
        store-check =
          let
            c = (machine ./system/machine/fixtures/thinkpad).system.config;
            script = pkgs.writeText "golem-store-check-script" c.systemd.services.golem-store-check.script;
          in
          pkgs.runCommand "golem-store-check-test" { } ''
            ${pkgs.bash}/bin/bash ${./system/Modular/base/store-check-test.sh} ${script} > log 2>&1 || { cat log; exit 1; }
            tail -n 1 log >&2
            cp log $out
          '';

        # THE OPTIONS BY THEIR OLD NAME (system/legacy-names.nix): a machine's
        # own files written before 2026-11-20 say `golem.owner`, `golem.lab.door`
        # … — on the /etc/nixos layout (a configuration.nix moved there by
        # golem-relocate) and in the older checkout-in-a-home composition. Both
        # are composed here with such files, with a priority and a value split
        # over two files, and asserted under `standard` and read back by the
        # old name (an older home layer asks `osConfig.golem.…`).
        legacy-names =
          let
            lib = nixpkgs.lib;
            oldStyle = { lib, ... }: {
              golem.owner = lib.mkForce "rita";
              golem.keyboard.options = lib.mkForce "caps:escape";
              golem.hardware.lightSensor = true;
            };
            # (The lab door is a leaf of the modular composition only.)
            oldStyleLab = { golem.lab.door = true; };
            oldStyle2 = { lib, ... }: { golem.locale.timeZone = lib.mkForce "America/Argentina/Mendoza"; };
            onLayout = ((machine ./system/machine/fixtures/qemu).system.extendModules {
              modules = [ oldStyle oldStyle2 oldStyleLab ];
            }).config;
            disk = {
              fileSystems."/" = { device = "/dev/disk/by-label/standard"; fsType = "ext4"; };
              boot.loader.grub.device = "nodev";
            };
            onOld = (self.lib.standard.mkTarget [ disk oldStyle oldStyle2 ]).config;
            said = c: c.standard.owner == "rita" && c.users.users ? rita
              && c.standard.keyboard.options == "caps:escape"
              && c.standard.hardware.lightSensor
              && c.standard.locale.timeZone == "America/Argentina/Mendoza"
              && c.golem.owner == "rita" && c.golem.hardware.lightSensor;
          in
          assert said onLayout || throw "legacy-names: a machine of the /etc/nixos layout lost an option set by its old name";
          assert onLayout.standard.keyboard.layout == "latam" || throw "legacy-names: an option NOT set by its old name changed";
          assert (onLayout.standard.lab.door && onLayout.golem.lab.door) || throw "legacy-names: the lab door said by its old name did not open";
          assert said onOld || throw "legacy-names: the older composition lost an option set by its old name";
          pkgs.runCommand "standard-legacy-names" { } "echo the old names still say what they said > $out";

        # The session keeper's one question (desktop/greeter.nix), against a
        # made-up systemctl: a desktop that ends while the machine goes down
        # is not started again — also when the question gets no answer,
        # which is what a restart does to it — and one that ends while the
        # machine runs is.
        session-keeper =
          let c = (machine ./system/machine/fixtures/thinkpad).system.config; in
          pkgs.runCommand "golem-session-keeper-test" { } ''
            ${pkgs.bash}/bin/bash ${./system/Modular/desktop/keeper-test.sh} ${c.standard.sessionKeeper} > log 2>&1 || { cat log; exit 1; }
            tail -n 1 log >&2
            cp log $out
          '';

        # THE INSTALLER'S PINS ARE THIS FLAKE'S. Installer/preinstall has a
        # lock of its own that holds a COPY of the pins of this one (its
        # inputs follow `standard`'s), refreshed only by `nix flake update
        # golem` run there. A commit that moves a pin here and not there
        # cuts media whose baked systems hold the old dock, and the machine
        # they install (which builds from this lock) compiles the new one on
        # its first start (found in the layout's VM test, 2026-11-20: the
        # copy was two days behind). Every pin, and the pins of the pins.
        installer-lock =
          let
            lib = nixpkgs.lib;
            ours = builtins.fromJSON (builtins.readFile ./flake.lock);
            theirs = builtins.fromJSON (builtins.readFile ./Installer/preinstall/flake.lock);
            differ = a: b: at:
              let
                na = ours.nodes.${a}; nb = theirs.nodes.${b};
                deeper = lib.concatMap
                  (n:
                    let sa = na.inputs.${n}; sb = (nb.inputs or { }).${n} or null; in
                    if builtins.isString sa && builtins.isString sb then differ sa sb "${at}/${n}"
                    else lib.optional (builtins.isString sa != builtins.isString sb) "${at}/${n}")
                  (builtins.attrNames (na.inputs or { }));
              in lib.optional ((na.locked.narHash or null) != (nb.locked.narHash or null)) at ++ deeper;
            rootInputs = ours.nodes.${ours.root}.inputs;
            stale = lib.concatMap
              (n: differ rootInputs.${n} (theirs.nodes.standard.inputs.${n} or (throw "the installer's lock has no ${n}")) n)
              (builtins.attrNames rootInputs);
          in
          assert stale == [ ] || throw ''
            Installer/preinstall/flake.lock is behind flake.lock: ${builtins.concatStringsSep ", " stale}.
            In Installer/preinstall run `nix flake update standard` and commit the lock with the pin.'';
          pkgs.runCommand "golem-installer-lock" { } "echo the installer's pins are Standard's > $out";

        # The Hyprland configuration (system/home/hypr), run with no
        # compositor against a recording `hl` (hypr/test): it loads, no key
        # is bound twice the same way, no rule's name is used twice, an
        # install runs nothing from /home/max, the lock screen is the first
        # thing started, and the layers come in their order (Standard's, the app
        # modules', the machine's, the owner's, the live settings last). Run
        # on what a machine really loads: the tree the desktop VM's own build
        # makes (one store folder: the modules, its facts), through the
        # generated entry its home holds (~/.config/hypr/hyprland.lua), with
        # an owner's user.lua beside it. (Building the tree needs what its
        # facts name: the overview plugin's store path is one of them.)
        hypr-config =
          let
            cfg = self.nixosConfigurations.standard-desktop-vm.config;
            home = cfg.home-manager.users.${cfg.standard.owner};
            entry = pkgs.writeText "hyprland.lua" home.xdg.configFile."hypr/hyprland.lua".text;
          in
          pkgs.runCommand "standard-hypr-config" { nativeBuildInputs = [ pkgs.lua5_4 ]; } ''
            cp -r ${./system/home/hypr/test} test && chmod -R u+w test
            bash test/check.sh ${home.standard.home.hyprTree} ${entry} > log || { cat log; exit 1; }
            cp log $out
          '';
      };

      nixosConfigurations = {
        golem = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = standardModules ++ [
            ./hosts/golem/hardware-configuration.nix
            ./hosts/golem/nvidia.nix
            ./hosts/golem/locale.nix
            { standard.flakeDir = "/home/max/Golem"; }
          ];
        };

        standard-vm = nixpkgs.lib.nixosSystem {
          inherit system;
          # The VM seeds its own flake checkout from the image (hosts/vm.nix)
          # so the installed-machine loop — waverunner-apply, rebuild —
          # works there like it will on an ISO-installed Standard.
          specialArgs = { standardSrc = self; };
          modules = standardModules ++ [ ./hosts/vm.nix ];
        };

        # The desktop stage in the VM (hosts/vm-desktop.nix): the same
        # composition as standard-desktop on hosts/vm.nix's machine, so a login
        # or session change is tried where a mistake costs nothing.
        standard-desktop-vm = nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { standardSrc = self; };
          modules = desktopVmModules;
        };

        standard-iso = nixpkgs.lib.nixosSystem {
          inherit system;
          # Same source-on-the-medium trick as the VM: the ISO carries the
          # flake it was built from, so the installer (todo9 items 2-3) can
          # instantiate Standard from the stick rather than from the network.
          specialArgs = { standardSrc = self; };
          modules = standardModules ++ [ ./hosts/iso.nix ];
        };
      }
      # The installed-Golem target (spec §6): `nixos-install --flake
      # <seeded-checkout>#standard-target`. The attr appears only once the
      # install flow has dropped hardware-configuration.nix into
      # hosts/target/ — in the repo as published a target with no disk
      # layout cannot evaluate, and `nix flake check` must stay green.
      // nixpkgs.lib.optionalAttrs
        (builtins.pathExists ./hosts/target/hardware-configuration.nix) (let
          # Every generation keeps the MACHINE LAYER it was built from
          # (hosts/target exactly as this build saw it: staged, not in git
          # history) at /etc/golem/machine. With the generation's git revision
          # (system.configurationRevision) it names the whole source of the
          # system, so recover can always rebuild what runs (Max,
          # 2026-10-03: "how do we recovery the system so it really comes back
          # and rebuild?"). No secrets: the password lives outside the flake.
          machineLayer = {
            environment.etc."golem/machine".source =
              builtins.path { path = ./hosts/target; name = "golem-machine-layer"; };
          };
          # (Machines installed before the system was called StandardOS:
          # their hosts/target says `golem.…`, system/legacy-names.nix; and
          # the system they run asks for the attribute by its old name.)
          legacy = ./system/legacy-names.nix;
          byOldName = t: t // {
            golem-target = t.standard-target;
            golem-minimal = t.standard-minimal;
            golem-desktop = t.standard-desktop;
            golem-desktop-test = t.standard-desktop-test;
          };
        in byOldName {
          standard-target = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = standardModules ++ [ legacy ./hosts/target ];
          };

          # The MODULAR stage-0 target (Installing spec, 2026-09-10):
          # base composition + the chooser's pointer list + the same
          # dropped target files — and NOTHING from the fat tree. The
          # home layer here is zsh-only (base/zsh.nix wires it); the
          # desktop/program leaves arrive with their stages by rebuild.
          standard-minimal = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              legacy
              {
                system.configurationRevision =
                  standardRev;
              }
              machineLayer
              home-manager.nixosModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
              }
              ./system/Modular/composition.nix
              ./hosts/target/golem-hardware.nix
              ./hosts/target/hardware-configuration.nix
              ./hosts/target/machine.nix
            ]
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/modules.nix)
              ./hosts/target/modules.nix
            # A lab testbed's flag (system/Modular/lab/lab-door.nix).
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/lab.nix)
              ./hosts/target/lab.nix;
          };

          # STAGE 1 — the same machine PLUS the desktop bundle (spec.md's stage
          # ladder). A stage-0 install climbs by setting standard.flakeAttr =
          # "standard-desktop" in its machine.nix and running rebuild: same
          # seed, same hardware leaves, + desktop/*. No reinstall, no new
          # mechanism — the existing self-rebuild loop (base/loop, base/selfrebuild).
          standard-desktop = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              legacy
              {
                system.configurationRevision =
                  standardRev;
              }
              machineLayer
              home-manager.nixosModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
              }
              ./system/Modular/composition.nix
              ./system/Modular/desktop/default.nix
              # THE REAL OPTIONS DESKTOP — the home layer, a faithful port of the
              # fat standardModules wiring (this flake, ~L76-88): waverunner's dock /
              # bar / OPTIONS surfaces + options-notify, hyprland.lua, Beam. The
              # waverunner & waveview flake inputs are in scope only here (not in a
              # leaf), so they are passed to home.nix via extraSpecialArgs.
              # The owner's drag-to-install app list is THIS machine's state:
              # waverunner-apply generates hosts/target/apps.nix from
              # packages.list (desktop/default.nix sets standard.appsFile), and it
              # rides the home layer only once it exists. Never the dev box's
              # system/home/waverunner-packages.nix. Read as data
              # (system/home/app-list.nix), never imported: the file is the
              # owner's, outside the seal.
              waverunner.nixosModules.notification-service
              ({ config, ... }: {
                # The notification server (org.freedesktop.Notifications). It
                # was enabled only in the fat standardModules until 2026-09-30
                # (parity P8): every install ran without one.
                services.options-notify.enable = true;
                # A stray ~/.bashrc or ~/.profile must not fail the whole
                # switch: home-manager backs it up instead.
                home-manager.backupFileExtension = "before-golem";
                standard.appsListPath = nixpkgs.lib.mkDefault
                  (if builtins.pathExists ./hosts/target/apps.nix then ./hosts/target/apps.nix else null);
                home-manager.users.${config.standard.owner} = {
                  imports = [
                    ./system/home/home.nix
                    (import ./system/home/app-list.nix config.standard.appsListPath)
                  ];
                };
                home-manager.extraSpecialArgs = { inherit waverunner waveview; };
              })
              ./hosts/target/golem-hardware.nix
              ./hosts/target/hardware-configuration.nix
              ./hosts/target/machine.nix
            ]
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/modules.nix)
              ./hosts/target/modules.nix
            # A lab testbed's flag (system/Modular/lab/lab-door.nix).
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/lab.nix)
              ./hosts/target/lab.nix;
          };

          # TEST-ONLY (2026-09-26): the desktop stage PLUS the test-chrome
          # autostart (Hyprland → Chrome with VA-API + CDP). This is the attr
          # the desktop-test bake pins standard.flakeAttr to, so the installed
          # machine's first-boot/rebuild reproduces the driver/A-V test desktop.
          # Not a production stage — delete when the real desktop lands.
          standard-desktop-test = nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [
              legacy
              {
                system.configurationRevision =
                  standardRev;
              }
              home-manager.nixosModules.home-manager
              {
                home-manager.useGlobalPkgs = true;
                home-manager.useUserPackages = true;
              }
              ./system/Modular/composition.nix
              ./system/Modular/desktop/default.nix
              ./system/Modular/desktop/test-chrome.nix
              ./hosts/target/golem-hardware.nix
              ./hosts/target/hardware-configuration.nix
              ./hosts/target/machine.nix
            ]
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/modules.nix)
              ./hosts/target/modules.nix
            # A lab testbed's flag (system/Modular/lab/lab-door.nix).
            ++ nixpkgs.lib.optional
              (builtins.pathExists ./hosts/target/lab.nix)
              ./hosts/target/lab.nix;
          };
        });
    };
}
