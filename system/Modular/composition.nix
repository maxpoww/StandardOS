# The Modular composition's base — everything ALWAYS chosen at stage 0.
# The hardware leaves arrive beside this via hosts/target/modules.nix
# (the chooser's output); the desktop and program leaves arrive with
# their stages. This file is a plain import list on purpose: the
# composition has no opinions, only membership.
{ ... }:

{
  imports = [
    ./base/options.nix
    ./base/core.nix
    ./base/network.nix
    ./base/clock.nix        # calendar jobs wait for the network's time (a dead clock battery), never forever
    ./base/ssh.nix
    ./base/nix.nix
    # The security floor (brute-force defence, sane sudo, kernel/net sysctl
    # hardening) and the journal cap — the "general conditions" spine beside
    # nix.nix's gc, 2026-09-26.
    ./base/security.nix
    ./base/journal.nix
    ./base/users.nix
    ./base/locale.nix
    ./base/console.nix
    ./base/user-dirs.nix
    # The manual, offline (docs/manual): `manual`, Controls → Documentation.
    ./base/manual.nix
    # The boot bar (Max, 2026-09-23: "show our bar everywhere") — Plymouth
    # styled as the OPTIONS status bar, so every installed Standard fills its boot
    # screen with the accent bar instead of black. Loader-agnostic (it is the
    # splash, not GRUB), so it belongs in the always-chosen base, not the
    # hardware-chosen boot leaves. Carries the #65 tax (`splash`) — see the file.
    ./boot/plymouth.nix
    # The general fast+reliable boot pass (#125): skip legacy serial probing,
    # don't block the boot on the network. Rides with plymouth/#124 on the boot.
    ./boot/boot-speed.nix
    # Unit directories as real files: ~10 s off a spinning-disk boot (the file).
    ./boot/flat-units.nix
    ./boot/flat-dbus.nix
    ./base/shell.nix
    ./base/selfrebuild.nix
    ./base/loop.nix
    # The maintenance spine (2026-09-26): converge onto real hardware once at
    # first boot, then keep current daily from the trusted upstream seed. Ride
    # beside selfrebuild/loop — they share standard.flakeDir and the seal.
    ./base/first-boot.nix
    ./base/quiet-login.nix
    ./base/update-wait.nix  # when the updates wait: `update hold`, and a game or a film on the whole screen
    ./base/home-network.nix # ports that open only on a network the owner marked as home (standard.homePorts)
    ./base/diary.nix        # Golem's diary: what it did, when, why, how to undo it (golem-diary, diary)
    ./base/ai.nix           # Ask Golem's model, sealed (standard.ai: OFF unless asked)
    ./base/recover.nix      # recover: the source back to what built a working system
    ./base/freeze.nix       # a frozen machine reboots itself (kernel.panic, softlockup_panic)
    ./base/autoupdate.nix
    ./base/seed.nix         # the seed's upstream + golem-seed-adopt (P10)
    # A CPU the platform pins at its slowest while cool and on the charger (a
    # dead battery, an unknown charger) is released (Max, 2026-10-20: every
    # machine with "this kind of shit"). Base, not a census leaf: installed
    # machines keep their modules.nix, and it decides on the machine itself.
    ./power/prochot.nix
    # On the charger, Intel graphics keeps a clock fast enough for every
    # refresh of a fast screen (Max, 2026-11-15: "they want their 240").
    ./power/gpu-floor.nix
    # The lab door: the dev box's SSH keys + the lab Wi-Fi, ONLY on a machine
    # whose own layer asks for it (hosts/target/lab.nix → standard.lab.door;
    # every install had it until 2026-11-12) — see the file's header.
    ./lab/lab-door.nix
    # The seal (#56) rides with selfrebuild: every unattended rebuild
    # is gated on the blessed manifest. Shared with the fat path,
    # already leaf-shaped.
    ../golem-seal.nix
    ../../updates/client.nix  # the update lane's cache key + per-version cache + waves
  ];
}
