# base/owner-rename-vm-test — THE OWNER'S ACCOUNT TAKES ITS NAME (base/users.nix,
# golemOwnerRename), on a real computer. A new install's account is the image's
# own (`max`) until the first rebuilt system, which names it after its owner: same
# uid, its home moved. What the desktop wrote with the old home's full path must
# follow — the lock screen's picture of every new install was missing at that
# first restart (2026-12-14): its file still said /home/max/…
#
#   nix build .#checks.x86_64-linux.owner-rename-vm
{ pkgs }:

pkgs.testers.runNixOSTest {
  name = "golem-owner-rename";

  nodes.machine = { lib, ... }: {
    imports = [ ./options.nix ./users.nix ];
    # (Groups the desktop's leaves bring; here nothing else makes them.)
    users.groups.networkmanager = { };
    # The same computer once its owner is named: the installer's machine.nix.
    specialisation.named.configuration = {
      standard.owner = lib.mkForce "ana";
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.succeed("test \"$(head -n1 /var/lib/golem/owner)\" = max")
    uid = machine.succeed("id -u max").strip()

    # What the first session leaves, as the owner: the lock screen's file and
    # the live settings naming the old home, the picture itself, a link, a
    # binary file that happens to hold the path, and a file of the owner's own.
    machine.succeed(
        "su max -s /bin/sh -c 'mkdir -p /home/max/.local/state/golem/theme /home/max/.config/golem"
        " /home/max/.cache/waverunner/lock-posters /home/max/Pictures/Wallpapers"
        " && echo picture > /home/max/.cache/waverunner/lock-posters/p.jpg"
        " && echo wall > /home/max/Pictures/Wallpapers/a.jpg"
        " && touch /home/max/.local/state/golem/theme/hyprlock.conf /home/max/.config/golem/settings.json"
        " /home/max/.local/state/golem/blob.bin"
        " && chmod 600 /home/max/.config/golem/settings.json"
        " && ln -s /home/max/Pictures/Wallpapers/a.jpg /home/max/.config/golem/wall-link"
        " && echo /home/max/notes > /home/max/notes.txt'"
    )
    # (Written into the owner's files: `cat >` keeps their owner and mode.)
    machine.succeed("cat > /home/max/.local/state/golem/theme/hyprlock.conf << 'EOF'\n$golem_wallpaper = /home/max/.cache/waverunner/lock-posters/p.jpg\nEOF")
    machine.succeed("cat > /home/max/.config/golem/settings.json << 'EOF'\n{\"wallpaper\": \"/home/max/Pictures/Wallpapers/a.jpg\"}\nEOF")
    machine.succeed("printf '\\000/home/max/\\000' > /home/max/.local/state/golem/blob.bin")
    blob = machine.succeed("sha256sum /home/max/.local/state/golem/blob.bin").split()[0]

    # Nobody of that account is running: the rename happens (at a restart,
    # on a real computer; the switch here runs the same activation).
    machine.succeed("/run/current-system/specialisation/named/bin/switch-to-configuration test")

    machine.succeed(f"test \"$(id -u ana)\" = {uid}")
    machine.fail("id max")
    machine.succeed("test -d /home/ana && test ! -e /home/max")
    machine.succeed("test \"$(head -n1 /var/lib/golem/owner)\" = ana")

    # The lock screen's file and the settings now name the new home, and what
    # they name is there.
    conf = machine.succeed("cat /home/ana/.local/state/golem/theme/hyprlock.conf")
    assert "/home/ana/.cache/waverunner/lock-posters/p.jpg" in conf, conf
    assert "/home/max" not in conf, conf
    machine.succeed("test -f /home/ana/.cache/waverunner/lock-posters/p.jpg")
    settings = machine.succeed("cat /home/ana/.config/golem/settings.json")
    assert "/home/ana/Pictures/Wallpapers/a.jpg" in settings, settings
    # …still the owner's, with their modes.
    machine.succeed("test \"$(stat -c %U:%a /home/ana/.config/golem/settings.json)\" = ana:600")
    machine.succeed("test \"$(stat -c %U /home/ana/.local/state/golem/theme/hyprlock.conf)\" = ana")
    # The link follows (the step before), and nothing is left half-written.
    machine.succeed("test \"$(readlink /home/ana/.config/golem/wall-link)\" = /home/ana/Pictures/Wallpapers/a.jpg")
    machine.fail("find /home/ana -name '*.golem-tmp' | grep -q .")

    # A binary file is not rewritten, nor anything outside the desktop's folders.
    assert machine.succeed("sha256sum /home/ana/.local/state/golem/blob.bin").split()[0] == blob
    machine.succeed("grep -qx /home/max/notes /home/ana/notes.txt")
  '';
}
