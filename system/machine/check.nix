# The /etc/nixos LAYOUT, PROVEN ON SOURCE (docs/system/Layout.md).
#
# Two machine folders made from the template (./fixtures: a ThinkPad on the
# desktop, a VM on the base alone), composed by lib.standard.machine exactly as
# a machine's /etc/nixos/flake.nix composes itself, and asserted: the whole
# system evaluates, the machine's files are what decide it, its lists are
# data whatever is written in them, and nothing of the home-checkout layout
# (the seal, the pulls as the owner) is left running.
#
#   nix build .#checks.x86_64-linux.machine-layout
{ lib, pkgs, machine }:

let
  ex = name: ok: { inherit name ok; };
  # The owner's copy of the journal module took the place of Standard's
  # (fixtures/thinkpad/modules/20-replace.nix), in either release's spelling.
  journalIsTheOwners = c:
    if lib.versionAtLeast lib.trivial.release "26.11"
    then (c.services.journald.settings.Journal.SystemMaxUse or null) == "42M"
         && !(c.services.journald.settings.Journal ? SystemMaxFileSize)
    else c.services.journald.extraConfig == "SystemMaxUse=42M";

  thinkpad = machine ./fixtures/thinkpad;
  qemu = machine ./fixtures/qemu;

  c = thinkpad.system.config;
  q = qemu.system.config;
  owner = c.standard.owner;
  home = c.home-manager.users.${owner};
  homeNames = map lib.getName home.home.packages;

  # The same two folders through machine.nix: Standard called with the pins of
  # its own flake.lock, the way a machine's /etc/nixos/flake.nix calls it.
  viaLock = dir: (import ../../machine.nix dir).nixosConfigurations.default.config;
  tl = viaLock ./fixtures/thinkpad;
  ql = viaLock ./fixtures/qemu;
  drv = x: builtins.unsafeDiscardStringContext x.drvPath;

  # The "Finishing the installation" screen turned on, as the medium's bake
  # turns it on (setup-screen.nix).
  s = (thinkpad.system.extendModules {
    modules = [ { standard.setup.screen.enable = true; standard.setup.notBefore = 1796465000; } ];
  }).config;

  facts = builtins.fromJSON (builtins.readFile ./fixtures/thinkpad/machine/facts.json);
  chosen = (import ../Modular/choose.nix { inherit facts; }).leaves;

  checks = [
    # ── the machine answers to its names ────────────────────────────────
    (ex "nixos-rebuild finds the machine by its hostname, and by `default`"
      (thinkpad.nixosConfigurations ? thinkpad-ana && thinkpad.nixosConfigurations ? default
        && qemu.nixosConfigurations ? standard-vm))

    # ── configuration.nix is what decides ───────────────────────────────
    (ex "configuration.nix: the owner, the name, the language, the zone, the keyboard"
      (owner == "ana"
        && c.networking.hostName == "thinkpad-ana"
        && c.i18n.defaultLocale == "es_AR.UTF-8"
        && c.time.timeZone == "America/Argentina/Buenos_Aires"
        && c.standard.keyboard.layout == "latam"))

    # ── the facts are data, and the chooser runs at evaluation ──────────
    (ex "machine/facts.json is the hardware (standard.hardware), read as data"
      (c.standard.hardware.gpu == "amd" && c.standard.hardware.ramMB == 7159 && c.standard.hardware.chassis == "laptop"))
    (ex "the hardware modules are the chooser's for those facts, chosen at evaluation"
      (map (p: p.leaf) c.standard.machine.leaves == chosen
        && c.hardware.cpu.amd.updateMicrocode
        && c.boot.loader.grub.efiSupport))
    (ex "…and the why of each is kept with the system (/etc/golem/layout.json)"
      (lib.hasInfix "cpuVendor=amd" c.environment.etc."golem/layout.json".text))

    # ── the two stages ───────────────────────────────────────────────────
    (ex "profile desktop: Hyprland, the greeter, the home layer"
      (c.programs.hyprland.enable && c.services.greetd.enable && home.xdg.configFile ? "hypr/hyprland.lua"))
    (ex "profile minimal: the base alone"
      (!(q.programs.hyprland.enable or false) && !(q.services.greetd.enable or false)
        && q.networking.hostName == "standard-vm" && q.standard.hardware.vmGuest == "qemu"))

    # ── Hyprland, in modules ─────────────────────────────────────────────
    (ex "Hyprland: ONE link in the home (the entry, pointing at this build's tree), and this machine's facts in the tree"
      (let facts = home.standard.home.hyprFacts; in
        home.xdg.configFile ? "hypr/hyprland.lua" && !(home.xdg.configFile ? "hypr/standard")
        && lib.hasInfix (builtins.unsafeDiscardStringContext "${home.standard.home.hyprTree}")
          home.xdg.configFile."hypr/hyprland.lua".text
        && lib.hasInfix ''layout  = "latam"'' facts
        && lib.hasInfix ''ctl = "waverunner-ctl"'' facts
        && lib.hasInfix "dev = false" facts
        && !(lib.hasInfix "/home/max" facts)))

    # ── the owner's own modules ──────────────────────────────────────────
    (ex "modules/*.nix: every file is imported"
      (c.environment.variables.GOLEM_TEST_DROPIN == "own"
        && lib.any (p: lib.getName p == "hello") c.environment.systemPackages))
    (ex "a module of Standard's is replaced by the owner's copy (disabledModules by standardSource)"
      (journalIsTheOwners c))

    # ── machine/apps.list is DATA ────────────────────────────────────────
    (ex "apps.list: each name is looked up and installed for the owner"
      (lib.elem "htop" homeNames && lib.elem "kate" homeNames))
    (ex "apps.list: a name nixpkgs does not have, or that is no program, is a warning"
      (lib.any (w: lib.hasInfix "'this-program-does-not-exist-in-nixpkgs'" w) c.warnings
        && lib.any (w: lib.hasInfix "'lib' (machine/apps.list) is not a program" w) c.warnings))
    # (04-Dec: a program nixpkgs refuses today — insecure, broken — is a
    # derivation all the same; read, it stopped the whole build.)
    (ex "apps.list: a program nixpkgs refuses today (insecure or broken) is skipped with a warning, never the whole build"
      (lib.any (w: lib.hasInfix "'ventoy' (machine/apps.list)" w) c.warnings
        && !(lib.elem "ventoy" homeNames)
        && lib.elem "htop" homeNames))
    # (08-Dec: the rebuild succeeds with a program skipped, and the dock said
    # "ready" for one that never came.)
    (ex "apps.list: what was left out is said to the dock, a name a line, so it can tell the owner the program did not come"
      (let said = lib.splitString "\n" home.xdg.dataFile."golem/apps-skipped".text; in
        lib.elem "ventoy" said && lib.elem "this-program-does-not-exist-in-nixpkgs" said && lib.elem "lib" said
        && !(lib.elem "htop" said) && !(lib.elem "kdePackages.kate" said)))
    (ex "apps.list: a line that is not one name is refused, and is nothing but a warning"
      (lib.length (lib.filter (w: lib.hasInfix "not a program name, ignored" w) c.warnings) == 2
        && !(c.environment.etc ? "passwd-planted")))

    # ── machine/modules.list is DATA ─────────────────────────────────────
    (ex "modules.list: a module switched on brings its plumbing (Gaming: 32-bit graphics, GameMode, the controllers' rules)"
      (lib.elem "gaming" c.standard.modules.active
        && c.hardware.graphics.enable32Bit && c.programs.gamemode.enable && c.hardware.steam-hardware.enable))
    (ex "modules.list: one program of a module comes with the system it needs (Docker, rootless: no group that is root)"
      (lib.elem "docker" homeNames
        && c.virtualisation.docker.rootless.enable
        && !(lib.elem "docker" c.users.users.${owner}.extraGroups)))
    (ex "modules.list: a module the dock switched on (`<module>:chosen`) is on, its plumbing with it, and brings no program by itself (Music Production: the low-latency clock, no studio)"
      (lib.elem "music-production" c.standard.modules.active
        && c.services.pipewire.extraConfig.pipewire ? "92-golem-low-latency"
        && !(lib.any (n: lib.elem n homeNames) [ "ardour" "lmms" "hydrogen" ])))
    (ex "modules.list: what is on is told to Hyprland (the modules' own Lua)"
      (let line = lib.findFirst (lib.hasInfix "modules = {") "" (lib.splitString "\n" home.standard.home.hyprFacts); in
        lib.all (m: lib.hasInfix ''"${m}"'' line) [ "gaming" "development" "music-production" ]))
    (ex "modules.list: a name that is no module or no program, and a line that is not a name, are warnings"
      (lib.any (w: lib.hasInfix "'not-a-module' is not a module" w) c.warnings
        && lib.any (w: lib.hasInfix "'gaming.not-a-program' is not a program" w) c.warnings
        && lib.any (w: lib.hasInfix "import /etc/passwd" w && lib.hasInfix "skipped" w) c.warnings))

    # ── where things live ────────────────────────────────────────────────
    (ex "Standard is root's own folder (/etc/nixos/standard), no link into the store is laid over it"
      (!(c.environment.etc ? "nixos/standard")))
    (ex "machine.nix (Standard from its OWN flake.lock, as a machine's flake calls it) is the same Standard as the flake: kernel, dock, Hyprland, the whole home"
      (ql.networking.hostName == "standard-vm" && tl.networking.hostName == "thinkpad-ana"
        && drv ql.system.build.kernel == drv q.system.build.kernel
        && tl.system.nixos.version == c.system.nixos.version
        && drv tl.programs.hyprland.package == drv c.programs.hyprland.package
        && drv tl.home-manager.users.${owner}.programs.waverunner.package == drv home.programs.waverunner.package
        && drv tl.home-manager.users.${owner}.home.activationPackage == drv home.home.activationPackage))
    (ex "…and there a Standard module is still replaced by the owner's copy (the source is named as a string)"
      (journalIsTheOwners tl))
    (ex "every generation keeps the machine folder it was built from (/etc/golem/machine)"
      (c.environment.etc ? "golem/machine"))
    (ex "the owner's password stays in root's own file, outside the folder and the store"
      (c.users.users.${owner}.hashedPasswordFile == "/var/lib/golem/secrets/owner-password-hash"
        && c.users.users.${owner}.hashedPassword == null))

    # ── nothing of the home-checkout layout is left ─────────────────────
    (ex "no checkout in a home: flakeDir is null"
      (c.standard.flakeDir == null && q.standard.flakeDir == null))
    (ex "…so no seal and no seed adoption"
      (!(c.systemd.services ? golem-seed-adopt)
        && !(lib.any (p: (p.name or "") == "golem-bless") c.environment.systemPackages)))
    (ex "the first-boot build is this layout's own: only where the installer asked for it, and it is the update's --converge"
      (c.systemd.services.golem-first-boot.unitConfig.ConditionPathExists == "/var/lib/golem/first-boot.pending"
        && lib.hasInfix "update --converge" c.systemd.services.golem-first-boot.script
        && !(lib.hasInfix "golem-seal" c.systemd.services.golem-first-boot.script)
        && q.systemd.services ? golem-first-boot))
    (ex "the first start is background work (golem.slice), and a finished build is left for the next start to say (first-boot.built)"
      (lib.hasInfix "golem-setup-finished --built background" c.systemd.services.golem-first-boot.script
        && c.systemd.services.golem-first-boot.serviceConfig.Slice == "golem.slice"))
    (ex "every system of the layout knows, at its start, that the first build is done: the diary's line from the machine's own system (golem-setup-finished), whether the screen is on or not"
      (lib.all (x: x.systemd.services.golem-setup-finished.unitConfig.ConditionPathExists == "/var/lib/golem/first-boot.built"
                   && lib.elem "multi-user.target" x.systemd.services.golem-setup-finished.wantedBy) [ c q s ]
        && lib.hasInfix ''golem-diary "Finished setting up this computer" -- job=setup why="Your own system started"'' (builtins.readFile ./setup/finished.sh)))
    # ── the first start's screen (setup-screen.nix) ──────────────────────
    (ex "the first start's screen is OFF on a machine's own system: no unit, the first-boot timer as before, greetd waits for nothing new, no job held"
      (!(c.systemd.services ? golem-setup) && !(c.systemd.services ? golem-setup-build)
        && c.systemd.timers.golem-first-boot.enable
        && !(lib.elem "golem-setup.service" c.systemd.services.greetd.after)
        && !(lib.elem "!/run/golem-setup/active" (lib.toList (c.systemd.services.golem-autoupdate.unitConfig.ConditionPathExists or [ ])))
        && !(q.systemd.services ? golem-setup)))
    (ex "ON (the bake's): the screen on tty1 before the desktop, only where the installer asked for the build and never after a hand-over"
      (let u = s.systemd.services.golem-setup; in
        lib.elem "multi-user.target" u.wantedBy && lib.elem "greetd.service" u.before
        && lib.elem "golem-setup.service" s.systemd.services.greetd.after
        && lib.elem "getty@tty1.service" u.conflicts
        && !(lib.elem "network-online.target" u.after) && !(lib.elem "time-sync.target" u.after)
        && u.unitConfig.ConditionPathExists == [ "/var/lib/golem/first-boot.pending" "!/var/lib/golem/setup.handed-over" ]
        && u.serviceConfig.Type == "oneshot"
        && u.serviceConfig.StandardInput == "tty-force" && u.serviceConfig.TTYPath == "/dev/tty1"
        && u.serviceConfig.OOMScoreAdjust == -900 && u.serviceConfig.ManagedOOMPreference == "omit"
        && lib.hasInfix "after.sh" u.serviceConfig.ExecStopPost
        && lib.any (lib.hasInfix "standard-blank-console") u.serviceConfig.ExecStartPre
        && lib.any (lib.hasInfix "quit --retain-splash") u.serviceConfig.ExecStartPre
        && u.environment.GOLEM_SETUP_NOT_BEFORE == "1796465000"))
    # (The program golem-setup-build carries its own PATH, update on it —
    # the unit's `path` is gone since one-reboot-1223's a0db9ef: the
    # installer runs the same program inside the new system, step 5d.
    # That update is on it, the VM rows and checks.install-own-build prove.)
    (ex "ON: the build is a unit of its own, started only by the screen; an out-of-memory kill in it ends it as one; it runs golem-setup-build, the program the installer finds in the system it installed"
      (let b = s.systemd.services.golem-setup-build; in
        b.wantedBy == [ ] && b.restartIfChanged == false
        && b.unitConfig.ConditionPathExists == "/var/lib/golem/first-boot.pending"
        && b.serviceConfig.OOMPolicy == "stop" && b.serviceConfig.KillMode == "control-group"
        && b.serviceConfig.IOSchedulingClass == "best-effort"
        && b.serviceConfig.ExecStart == "${s.standard.setup.buildCommand}/bin/golem-setup-build"
        && lib.elem s.standard.setup.buildCommand s.environment.systemPackages))
    (ex "ON: Golem's background jobs are held while it runs, and the first-boot job of today only follows a hand-over (no timer)"
      (lib.all (u: lib.elem "!/run/golem-setup/active" (lib.toList s.systemd.services.${u}.unitConfig.ConditionPathExists))
          [ "golem-autoupdate" "nix-gc" "golem-store-check" "seam-update" ]
        && !s.systemd.timers.golem-first-boot.enable
        && s.systemd.services ? golem-first-boot))

    (ex "the dock's installs are this layout's own: the owner's two lists are watched (apps, modules), and what they become is machine/apps.list and machine/modules.list (the base alone has no dock)"
      (c.systemd.paths.waverunner-apply.pathConfig.PathChanged
        == [ "/home/ana/.config/waverunner/packages.list" "/home/ana/.config/waverunner/modules.list" ]
        && c.systemd.services.waverunner-apply.restartIfChanged == false
        && !(q.systemd.services ? waverunner-apply)))
    (ex "the nightly update is this layout's own, under the names the desktop knows: it runs update, and nothing of the seal"
      (c.systemd.timers ? golem-autoupdate && c.systemd.services ? golem-update-now
        && lib.hasInfix "update --nightly" c.systemd.services.golem-autoupdate.script
        && !(lib.hasInfix "golem-seal" c.systemd.services.golem-autoupdate.script)
        && !(lib.hasInfix "git -C" c.systemd.services.golem-autoupdate.script)
        && q.systemd.timers ? golem-autoupdate))
    (ex "the updates wait when the owner says so: the two hold jobs are theirs to start, and the nightly run waits while a game or a film fills the screen — never one that was asked for"
      (c.systemd.services ? golem-update-hold && c.systemd.services ? golem-update-release
        && lib.hasInfix ''"golem-update-hold.service","golem-update-release.service"'' c.security.polkit.extraConfig
        && lib.any (lib.hasInfix "golem-wait-busy --unless /run/golem-update-now") c.systemd.services.golem-autoupdate.serviceConfig.ExecStartPre
        && q.systemd.services ? golem-update-hold
        && lib.any (lib.hasInfix "golem-wait-busy") q.systemd.services.golem-autoupdate.serviceConfig.ExecStartPre))
    (ex "Golem's background jobs run on the processor time nobody else wants: a slice of their own at the top of the tree, on idle time, with the nightly update, the browser's lane, the store's collection and its check in it (a unit's own weights are not seen by the owner's session: updates/RUNBOOK.md)"
      (c.systemd.slices.golem.sliceConfig.CPUWeight == "idle"
        && lib.all (u: c.systemd.services.${u}.serviceConfig.Slice == "golem.slice") [ "golem-autoupdate" "seam-update" "nix-gc" "golem-store-check" ]
        && q.systemd.slices.golem.sliceConfig.CPUWeight == "idle"
        && q.systemd.services.golem-autoupdate.serviceConfig.Slice == "golem.slice"
        # what the owner asked for and waits for stays out of it
        && !(c.systemd.services.waverunner-apply.serviceConfig ? Slice)))
    (ex "the rebuild lock is root's alone (the owner could hold it and stop every install and update); the diary's old lock is taken out of the folder the owner reads"
      (lib.elem "f /run/golem-rebuild.lock 0600 root root -" c.systemd.tmpfiles.rules
        && lib.elem "z /run/golem-rebuild.lock 0600 root root -" c.systemd.tmpfiles.rules
        && lib.elem "r /var/lib/golem-diary/.lock" c.systemd.tmpfiles.rules))
    (ex "Golem keeps a diary: root's folder, the owner let in by name to read (and every file made in it), `diary` reads it in plain words, and the jobs that were silent write in it (an install, the night's update)"
      (lib.any (lib.hasInfix "d /var/lib/golem-diary 0750 root root") c.systemd.tmpfiles.rules
        && lib.any (lib.hasInfix "a+ /var/lib/golem-diary - - - - u:${owner}:r-x,d:u:${owner}:r--") c.systemd.tmpfiles.rules
        && !(c.users.groups ? golem-diary)
        && lib.any (p: (p.name or "") == "diary") c.environment.systemPackages
        && lib.hasInfix "golem-diary" c.systemd.services.golem-autoupdate.script
        && c.environment.etc ? "golem/say"
        && lib.any (lib.hasInfix "u:${q.standard.owner}:r-x") q.systemd.tmpfiles.rules))
    (ex "the commands of this layout are there: rebuild, update, recover, status, golem-machine-checkout"
      (lib.all (n: lib.any (p: (p.name or "") == n) c.environment.systemPackages)
        [ "rebuild" "update" "recover" "status" "golem-machine-checkout" ]))
  ];

  failed = builtins.filter (e: !e.ok) checks;
  report =
    if failed != [ ] then
      throw "machine-layout failed: ${lib.concatMapStringsSep "; " (e: e.name) failed}"
    else
      lib.concatStringsSep "\n" ([
        "thinkpad ${builtins.unsafeDiscardStringContext c.system.build.toplevel.drvPath}"
        "qemu ${builtins.unsafeDiscardStringContext q.system.build.toplevel.drvPath}"
      ] ++ map (e: "ok ${e.name}") checks);
in
pkgs.runCommand "golem-machine-layout"
  { passAsFile = [ "report" ]; inherit report; }
  ''
    cp "$reportPath" $out
    echo "machine-layout: 2 machines composed from their folders, ${toString (builtins.length checks)} assertions" >&2
  ''
