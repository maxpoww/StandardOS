# THE MODULES' effect matrix (2026-11-19) — the twin of desktop-matrix.nix for
# system/modules. Not "the file sets programs.steam" but "the composed
# desktop, with Gaming switched on, really has Steam's system side — and a
# machine that chose nothing has none of it". Evaluation only: nothing is
# built.
#
#   nix build .#checks.x86_64-linux.modules-matrix
{ lib, pkgs, mkMinimal, waverunner }:

let
  fakeDisk = {
    nixpkgs.hostPlatform = "x86_64-linux";
    fileSystems."/" = { device = "/dev/disk/by-label/standard"; fsType = "ext4"; };
    fileSystems."/boot" = { device = "/dev/disk/by-label/ESP"; fsType = "vfat"; };
  };
  desktop = ../Modular/desktop/default.nix;
  fixture = name: (import (../../Installer/preinstall/fixtures + "/${name}/facts.nix") { }).standard.hardware;
  amd = fixture "thinkpad-e15-gen2";
  nvidia = fixture "lenovo-slim-pro-9-16irp8";

  # The dock's own catalog, named outright (these compositions carry no
  # home layer to find it through).
  catalog = { standard.modules.catalog = "${waverunner}/crates/daemon/assets/modules.json"; };
  system = facts: extra: mkMinimal facts ([ fakeDisk desktop catalog ] ++ extra);
  conf = facts: extra: (system facts extra).config;

  ids = builtins.attrNames (import ./lib.nix { inherit lib; }).categories;

  ex = name: ok: { inherit name ok; };
  groups = c: c.users.users.${c.standard.owner}.extraGroups;
  names = c: map lib.getName c.home-manager.users.${c.standard.owner}.home.packages;
  mine = c: lib.filter (w: lib.hasPrefix "standard.modules" w) c.warnings;
  failing = c: lib.filter (a: !a.assertion) c.assertions;
  count = needle: text: builtins.length (lib.filter builtins.isList (builtins.split needle text));
  rootGroups = [ "docker" "libvirtd" "lxd" "incus-admin" "disk" "shadow" "root" "kmem" ];

  clean = conf amd [ ];

  # Gaming as its switch gives it: the catalog's recommended programs.
  gaming = conf amd [ { standard.modules.gaming.enable = true; } ];
  # …one program more, and one of the recommended refused.
  gamingPicked = conf amd [{
    standard.modules.gaming = { enable = true; lutris.enable = true; steam.enable = false; };
  }];
  # Programs one by one, the module itself never switched on.
  byHand = conf amd [{
    standard.modules.development.docker.enable = true;
    standard.modules.development.direnv.enable = true;
    standard.modules.windows-apps.virt-manager.enable = true;
    standard.modules."3d-printing".prusa-slicer.enable = true;
    standard.modules.content-creation.obs-studio.enable = true;
    standard.modules.media.netflix.enable = true;
    standard.modules.media.spotify-web.enable = true;
  }];
  music = conf amd [ { standard.modules.music-production = { enable = true; install = "chosen"; }; } ];

  # EVERYTHING: every module with every program it has.
  everything = system amd [ { standard.modules = lib.genAttrs ids (_: { enable = true; install = "all"; }); } ];
  all = everything.config;

  # The same program DRAGGED into the grid (the owner's app list), no module
  # touched: the system side must come all the same.
  dragged = conf amd [
    ({ config, pkgs, ... }: {
      home-manager.users.${config.standard.owner}.home.packages =
        map lib.lowPrio [ pkgs.steam pkgs.opentabletdriver pkgs.kdePackages.kleopatra pkgs.dolphin-emu pkgs.corefonts ];
    })
  ];

  # Every wrapper switched on that carries a capability or runs as another
  # user or group.
  privileged = c: lib.filterAttrs (_: w: (w.enable or true)
    && ((w.capabilities or "") != "" || (w.setuid or false) || (w.setgid or false))) c.security.wrappers;
  # THE PRIVILEGES A LIST HANDS OUT TODAY, named one by one (NX-9, the night
  # audit, 2026-12-22): the matrix checked only CAP_SYS_ADMIN, so these came
  # with a line of the owner's app list unseen. Each is the upstream NixOS
  # module's own; whether it stays a list's or becomes the machine's to give
  # (as Sunshine's KMS capture did) is Max's to decide. A NEW one fails here.
  # Max, 2026-12-22: "solo los setuid root" — Mullvad's exclude wrapper and
  # QEMU's bridge helper are the machine's now (rootGiven below); the three
  # left are a list's.
  listPrivileges = {
    # GameMode's daemon renices the game (programs.gamemode).
    gamemoded = "cap_sys_nice+ep";
    # NoiseTorch's virtual microphone (programs.noisetorch).
    noisetorch = "cap_sys_resource=+ep";
    # 1Password's browser link runs in the onepassword group (programs._1password-gui).
    "1Password-BrowserSupport" = "setgid";
  };
  # …and the two setuid-root ones, given by the machine's own configuration.
  rootGiven = conf amd [{
    standard.modules = lib.genAttrs ids (_: { enable = true; install = "all"; });
    standard.privacy.mullvadExclude = true;
    standard.windowsApps.qemuBridgeHelper = true;
  }];
  privilegeOf = w: if (w.capabilities or "") != "" then w.capabilities
    else if w.setuid or false then "setuid" else "setgid";

  # Game streaming with the capability the machine's own configuration may give.
  kms = conf amd [ { standard.modules.gaming = { enable = true; install = "all"; }; standard.gaming.sunshineKmsCapture = true; } ];

  # Local AI on a machine with an NVIDIA card, and on one without.
  aiNvidiaSys = system nvidia [ { standard.modules.ai.ollama.enable = true; } ];
  aiNvidia = aiNvidiaSys.config;
  aiAmd = conf amd [ { standard.modules.ai = { ollama.enable = true; open-webui.enable = true; }; } ];

  # The selection file, with good lines and hostile ones.
  listed = conf amd [ { standard.modules.listPath = ./test/selection.list; } ];

  # A small catalog of our own: what the real one may one day hold.
  small = conf amd [
    { standard.modules.catalog = lib.mkForce ./test/catalog.json; standard.modules.gaming.enable = true; }
  ];
  typo = conf amd [ { standard.modules.gaming.no-such-game.enable = true; } ];
  noCatalog = conf amd [ { standard.modules.catalog = lib.mkForce null; standard.modules.gaming.enable = true; } ];

  checks = [
    # ── nothing chosen, nothing on ─────────────────────────────────────────
    (ex "clean: no module is on, no web program is handed over"
      (clean.standard.modules.active == [ ] && clean.standard.modules.web == [ ]
        && !(clean.environment.etc ? "golem/modules-web.json")))
    (ex "clean: no Steam, GameMode, 32-bit graphics, Docker, libvirtd, Ollama, Sunshine, 1Password, direnv"
      (!clean.programs.steam.enable && !clean.programs.gamemode.enable && !clean.hardware.graphics.enable32Bit
        && !clean.virtualisation.docker.enable && !clean.virtualisation.docker.rootless.enable
        && !clean.virtualisation.libvirtd.enable && !clean.services.ollama.enable && !clean.services.sunshine.enable
        && !clean.programs._1password-gui.enable && !clean.programs.direnv.enable))
    (ex "clean: no port opened, at home or anywhere, no group given"
      (!(lib.elem 53317 clean.networking.firewall.allowedTCPPorts)
        && clean.networking.firewall.allowedTCPPortRanges == [ ]
        && clean.standard.homePorts.tcp == [ ] && clean.standard.homePorts.udpRanges == [ ]
        # nothing is let in at home either: all a clean system's firewall
        # does with those chains is take away what an earlier one left
        && !(lib.hasInfix "-A standard-home" clean.networking.firewall.extraCommands)
        && !(lib.hasInfix "-A nixos-fw -j standard-home" clean.networking.firewall.extraCommands)
        && lib.hasInfix ''ip46tables -X "$chain"'' clean.networking.firewall.extraCommands
        && lib.hasInfix "ip46tables -F standard-home " clean.networking.firewall.extraStopCommands
        && !(lib.any (g: lib.elem g (groups clean)) ([ "kvm" "dialout" ] ++ rootGroups))))
    (ex "clean: the one loopback camera is the phone's, as before; no low-latency clock"
      (clean.boot.extraModprobeConfig
          == "options v4l2loopback exclusive_caps=1 card_label=\"Android WebCam\" video_nr=10\n"
        || (count "options v4l2loopback" clean.boot.extraModprobeConfig == 1
            && lib.hasInfix "options v4l2loopback exclusive_caps=1 card_label=\"Android WebCam\" video_nr=10\n" clean.boot.extraModprobeConfig))
      )
    (ex "clean: PipeWire keeps its own clock"
      (!(clean.services.pipewire.extraConfig.pipewire ? "92-golem-low-latency")))
    (ex "clean: every assertion of the system holds" (failing clean == [ ]))

    # ── a module switched on ───────────────────────────────────────────────
    (ex "Gaming on: the recommended programs are installed, the others are not"
      (lib.all (n: lib.elem n (names gaming)) [ "steam" "heroic" "prismlauncher" "gamemode" ]
        && !(lib.elem "lutris" (names gaming)) && !(lib.elem "sunshine" (names gaming))))
    (ex "Gaming on: Steam's system side, 32-bit graphics, GameMode, the controllers' rules"
      (gaming.programs.steam.enable
        && gaming.hardware.graphics.enable32Bit && gaming.programs.gamemode.enable
        && gaming.hardware.steam-hardware.enable && gaming.standard.modules.active == [ "gaming" ]))
    (ex "Gaming on: Steam's ports open ONLY AT HOME — none of them on every network, all of them in the home chain"
      (!gaming.programs.steam.remotePlay.openFirewall && !gaming.programs.steam.localNetworkGameTransfers.openFirewall
        && !(lib.any (p: lib.elem p gaming.networking.firewall.allowedTCPPorts) [ 27036 27037 27040 ])
        && !(lib.any (p: lib.elem p gaming.networking.firewall.allowedUDPPorts) [ 27036 10400 10401 ])
        && gaming.networking.firewall.allowedUDPPortRanges == [ ]
        && lib.all (p: lib.elem p gaming.standard.homePorts.tcp) [ 27036 27037 27040 ]
        && lib.all (p: lib.elem p gaming.standard.homePorts.udp) [ 27036 10400 10401 ]
        && gaming.standard.homePorts.udpRanges == [ { from = 27031; to = 27035; } ]
        && lib.hasInfix "ip46tables -A standard-home -p tcp --dport 27040 -j ACCEPT" gaming.networking.firewall.extraCommands
        && lib.hasInfix "ip46tables -A standard-home -p udp --dport 27031:27035 -j ACCEPT" gaming.networking.firewall.extraCommands
        && lib.hasInfix "ip46tables -A nixos-fw -j standard-home-if" gaming.networking.firewall.extraCommands
        && builtins.length gaming.networking.networkmanager.dispatcherScripts >= 2))
    (ex "Gaming on: nothing of another module comes with it"
      (!gaming.virtualisation.docker.rootless.enable && !gaming.services.ollama.enable
        && !(gaming.services.pipewire.extraConfig.pipewire ? "92-golem-low-latency")))
    (ex "a program said outright wins over the module: Lutris added, Steam refused (and its system side with it)"
      (lib.elem "lutris" (names gamingPicked) && !(lib.elem "steam" (names gamingPicked))
        && !gamingPicked.programs.steam.enable
        # (the module is still on: its plumbing stays)
        && gamingPicked.hardware.graphics.enable32Bit))

    # ── programs one by one ────────────────────────────────────────────────
    (ex "Docker chosen: rootless (the owner's own daemon, DOCKER_HOST), no system daemon, no docker group"
      (byHand.virtualisation.docker.rootless.enable && byHand.virtualisation.docker.rootless.setSocketVariable
        && !byHand.virtualisation.docker.enable && !(lib.elem "docker" (groups byHand))))
    (ex "direnv chosen: hooked into the shells; virt-manager: the owner's own session, kvm, no libvirtd group"
      (byHand.programs.direnv.enable && byHand.virtualisation.libvirtd.enable && byHand.programs.virt-manager.enable
        && lib.elem "kvm" (groups byHand) && !(lib.elem "libvirtd" (groups byHand))
        && lib.hasInfix "qemu:///session" (builtins.toJSON
             byHand.home-manager.users.${byHand.standard.owner}.dconf.settings."org/virt-manager/virt-manager/connections".uris)))
    (ex "a slicer chosen: the serial ports' group, and only then"
      (lib.elem "dialout" (groups byHand) && !(lib.elem "dialout" (groups gaming))))
    (ex "OBS chosen: a loopback camera of its own BESIDE the phone's, in ONE line of options"
      (count "options v4l2loopback" byHand.boot.extraModprobeConfig == 1
        && lib.hasInfix "options v4l2loopback devices=2 exclusive_caps=1,1 card_label=\"OBS Virtual Camera,Android WebCam\" video_nr=9,10\n"
             byHand.boot.extraModprobeConfig
        && !byHand.programs.obs-studio.enableVirtualCamera))
    (ex "web programs install nothing and are handed to the dock as data (the site and the app of one name apart)"
      (map (w: w.id) byHand.standard.modules.web == [ "spotify-web" "netflix" ]
        && lib.all (w: lib.hasPrefix "https://" w.url) byHand.standard.modules.web
        && !(lib.elem "spotify" (names byHand))
        && lib.hasInfix "netflix" byHand.environment.etc."golem/modules-web.json".text))
    (ex "the modules that are on are the ones a program was chosen in"
      (lib.sort (a: b: a < b) byHand.standard.modules.active
        == [ "3d-printing" "content-creation" "development" "media" "windows-apps" ]))
    (ex "Music Production on, nothing chosen: the low-latency clock, and no program"
      ((music.services.pipewire.extraConfig.pipewire."92-golem-low-latency"."context.properties"."default.clock.quantum" or 0) == 128
        && music.services.pipewire.jack.enable && music.security.rtkit.enable
        && names music == names clean))

    # ── dragged in, no module touched ──────────────────────────────────────
    (ex "a program dragged into the grid gets the same system as one switched on in a module"
      (dragged.programs.steam.enable && dragged.hardware.graphics.enable32Bit && dragged.hardware.steam-hardware.enable
        && dragged.standard.modules.active == [ ]))
    (ex "dragged: the tablet driver (by the name its package really has), GnuPG's agent with a window to ask in, Dolphin's rules, the fonts"
      (dragged.hardware.opentabletdriver.enable
        && dragged.programs.gnupg.agent.enable && lib.getName dragged.programs.gnupg.agent.pinentryPackage == "pinentry-qt"
        && lib.any (p: lib.getName p == "dolphin-emu") dragged.services.udev.packages
        && lib.any (p: lib.getName p == "corefonts") dragged.fonts.packages
        && !(lib.any (p: lib.getName p == "corefonts") clean.fonts.packages)))

    # ── local AI by the machine ────────────────────────────────────────────
    (ex "Ollama on an NVIDIA machine too: its service, the plain build (the CUDA one is in no cache: it would compile on the owner's computer)"
      (aiNvidia.services.ollama.enable && lib.getName aiNvidia.services.ollama.package == "ollama"
        && aiNvidia.services.ollama.package.drvPath != aiNvidiaSys.pkgs.ollama-cuda.drvPath))
    (ex "Ollama on any other machine: its service, the plain build; Open WebUI: local only"
      (aiAmd.services.ollama.enable && lib.getName aiAmd.services.ollama.package == "ollama"
        && aiAmd.services.ollama.package.drvPath != aiNvidiaSys.pkgs.ollama-cuda.drvPath
        && aiAmd.services.open-webui.enable && aiAmd.services.open-webui.host == "127.0.0.1"
        && !aiAmd.services.open-webui.openFirewall))

    # ── everything at once ─────────────────────────────────────────────────
    (ex "every module with every program: the system evaluates, every assertion holds"
      (failing all == [ ] && builtins.isString all.system.build.toplevel.drvPath))
    # The security study's road 1 (2026-11-12): the selection is written
    # without a password, so nothing in it may make the owner root.
    (ex "every module with every program: the owner is in no group that is root"
      (!(lib.any (g: lib.elem g (groups all)) rootGroups)))
    (ex "every module with every program: nothing a list or a switch can ask for is handed CAP_SYS_ADMIN — Sunshine comes without its KMS capability (the machine's own configuration can give it; a list cannot)"
      (all.services.sunshine.enable && !all.services.sunshine.capSysAdmin
        && !(lib.any (w: lib.hasInfix "cap_sys_admin" (w.capabilities or "")) (lib.attrValues all.security.wrappers))
        && kms.services.sunshine.capSysAdmin && kms.security.wrappers ? sunshine))
    (ex "every module with every program: the privileges a list hands out are exactly the five named (capabilities, setuid, setgid) — a new one fails here (NX-9)"
      (lib.mapAttrs (_: privilegeOf) (lib.filterAttrs (n: _: !(privileged clean ? ${n})) (privileged all)) == listPrivileges))
    (ex "no list hands out a setuid-root wrapper; Mullvad's exclude and QEMU's bridge helper come from the machine's own configuration (Max, 2026-12-22)"
      (all.services.mullvad-vpn.enable && all.virtualisation.libvirtd.enable
        && !(lib.any (w: w.setuid or false) (lib.attrValues (lib.filterAttrs (n: _: !(privileged clean ? ${n})) (privileged all))))
        && privileged rootGiven ? mullvad-exclude && privileged rootGiven ? qemu-bridge-helper))
    (ex "every module with every program: the groups given are the base's, kvm and dialout — nothing else"
      (lib.all (g: lib.elem g (groups clean ++ [ "kvm" "dialout" ])) (groups all)))
    (ex "every module with every program: Docker stays rootless, nobody may talk to the system's libvirtd"
      (all.virtualisation.docker.rootless.enable && !all.virtualisation.docker.enable
        && all.users.groups.libvirtd.members or [ ] == [ ]))
    (ex "every module with every program: what nixpkgs lacks today is said, one warning a program"
      (lib.all (w: lib.hasInfix "skipped" w) (mine all)))
    (ex "every module is on" (lib.sort (a: b: a < b) all.standard.modules.active == ids))

    # ── the selection file ─────────────────────────────────────────────────
    (ex "the list: a module's line switches it on with its recommended programs; a program's line, that program"
      (lib.all (n: lib.elem n (names listed)) [ "steam" "heroic" "gamemode" "docker" "direnv" "1password" ]
        && listed.programs.steam.enable && listed.virtualisation.docker.rootless.enable
        && listed.programs.direnv.enable && listed.programs._1password-gui.enable
        && listed.programs._1password-gui.polkitPolicyOwners == [ listed.standard.owner ]))
    (ex "the list: a line that names nothing is skipped with a warning, each one"
      (lib.any (lib.hasInfix "'gaming.no-such-game' is not a program") (mine listed)
        && lib.any (lib.hasInfix "'not-a-module' is not a module") (mine listed)
        && builtins.length (lib.filter (lib.hasInfix "is not `<module>`, `<module>:<install>` or `<module>.<tool>`") (mine listed)) == 3))
    (ex "the list: `<module>:chosen` (the dock's line) switches the module on, its plumbing with it, and brings no program by itself"
      (lib.elem "music-production" listed.standard.modules.active
        && listed.services.pipewire.extraConfig.pipewire ? "92-golem-low-latency"
        && !(lib.any (n: lib.elem n (names listed)) [ "ardour" "lmms" "hydrogen" ])))
    (ex "the list: a module on two lines takes the most any of them asks (chosen, then recommended: its recommended programs)"
      (lib.elem "windows-apps" listed.standard.modules.active && lib.elem "bottles" (names listed)))
    (ex "the list: a word that is not one of `install`'s three is not a name"
      (lib.any (lib.hasInfix "'gaming:everything' is not") (mine listed)))
    (ex "the list: a line with code in it is never evaluated"
      (!(lib.elem "planted" listed.boot.kernelParams) && listed.users.users.root.password == null
        && failing listed == [ ]))

    # ── the catalog is data ────────────────────────────────────────────────
    (ex "a program nixpkgs lacks is a warning that names it, never a failed system"
      (lib.any (lib.hasInfix "'golem-this-is-not-in-nixpkgs' (Not There)") (mine small)
        && lib.elem "hello" (names small) && failing small == [ ]))
    (ex "\"recommended\" never takes a paid placement"
      (!(lib.elem "cowsay" (names small))))
    (ex "a site and an app of one name are two tools (hello, hello-web)"
      (small.standard.modules.web == [ ] && failing small == [ ]))
    (ex "a program the catalog does not have is an error that names it"
      (lib.any (a: lib.hasInfix "no-such-game" a.message) (failing typo)))
    (ex "without a catalog a module offers no programs, and its plumbing still answers its switch"
      (names noCatalog == names clean && noCatalog.hardware.graphics.enable32Bit && failing noCatalog == [ ]))
  ];

  failed = builtins.filter (e: !e.ok) checks;
  report =
    if failed == [ ]
    then "modules-matrix: ${toString (builtins.length checks)} checks\n"
      + "skipped today (not in nixpkgs, or not evaluating there):\n"
      + lib.concatMapStrings (w: "  ${w}\n") (mine all)
    else throw "modules-matrix failed: ${lib.concatMapStringsSep "; " (e: e.name) failed}";
in
pkgs.runCommand "golem-modules-matrix"
  { passAsFile = [ "report" ]; inherit report; }
  ''
    cp "$reportPath" $out
    echo "modules-matrix: ${toString (builtins.length checks)} checks" >&2
  ''
