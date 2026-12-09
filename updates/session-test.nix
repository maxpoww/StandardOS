# updates/session-test — the first minute of a Standard session, as a person
# meets it, in the same VM the boot test uses (boot-test.nix).
#
# boot-test proves the desktop comes up. This goes on from there:
#   1. the lock screen is the first screen (the login), in the owner's time
#      zone, and the owner's password opens it;
#   2. the password just typed opened the keyring too (Secret Service);
#   3. the desktop nobody chose a wallpaper for wears Standard's colours,
#      not the compositor's bare grey (and that picture is not saved);
#   4. the desktop portal answers (file chooser, look, screen share);
#   5. Shift+Print leaves a picture in Pictures/Screenshots;
#   6. Ctrl+Print records the screen (only with a dock that has `record`);
#   7. an app that asks for the administrator's password gets a window;
#   8. a desktop that crashes comes back LOCKED, and the password opens it.
#
# NOT a flake check: the lane runs every check before it publishes, and a
# test that types on a software-rendered screen is the kind that can fail
# for its own reasons. Run by hand before a merge that touches the session:
#   nix build .#session-test -L
# and with a dock that is not the pinned one:
#   nix build .#session-test -L --override-input waverunner git+file://<launcher checkout>
{ pkgs, modules, specialArgs }:

pkgs.testers.runNixOSTest {
  name = "golem-session";
  node.pkgsReadOnly = false;
  node.specialArgs = specialArgs;

  nodes.machine = { lib, config, ... }: {
    imports = modules;
    # THE OWNER'S ZONE, as the installer's last step leaves it (the live
    # settings, before the first session): the first lock screen takes its
    # hour from it, not from the first system's UTC (system/home/idle.nix,
    # `lock`; the rehearsal install of 2026-12-09).
    systemd.tmpfiles.rules =
      let
        home = "/home/${config.standard.owner}";
        own = "${config.standard.owner} users";
      in [
        "d ${home}/.config 0755 ${own} -"
        "d ${home}/.config/golem 0755 ${own} -"
        "f ${home}/.config/golem/settings.json 0644 ${own} - {\"time_zone\":\"America/Argentina/Mendoza\"}"
      ];
    virtualisation.graphics = false;
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci" ];
    virtualisation.forwardPorts = lib.mkForce [ ];
    networking.hostName = lib.mkForce "machine";
    boot.consoleLogLevel = lib.mkForce 7;
  };

  testScript = { nodes, ... }:
    let
      owner = nodes.machine.standard.owner;
      password = nodes.machine.users.users.${owner}.initialPassword;
    in ''
      hyprland = "pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'"
      socket = "ls /run/user/$(id -u ${owner})/hypr/*/.socket.sock"
      lock = "pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'"
      asowner = "su - ${owner} -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u); export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; %s'"

      def unlock():
          # The lock screen takes a moment to listen (its fade in).
          machine.sleep(8)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=60)

      machine.wait_for_unit("greetd.service")
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=300)

      with subtest("uwsm gives the compositor 90 s to come up, not its own 30"):
          machine.succeed(asowner % "systemctl --user cat wayland-session-waitenv.service | grep -q 'TimeoutStartSec=90'")

      with subtest("the login: the lock screen is the first screen, the password opens it"):
          machine.wait_until_succeeds(lock, timeout=120)
          # Its clock is in the owner's zone (the settings above), from this
          # first lock screen: the zone is in its own environment.
          zone = machine.succeed("tr '\\0' '\\n' < /proc/$(" + lock + " | head -1)/environ | grep -E '^TZ(DIR)?='")
          assert "TZ=America/Argentina/Mendoza" in zone.split(), f"the first lock screen is not in the owner's zone: {zone!r}"
          assert "TZDIR=/etc/zoneinfo" in zone.split(), f"a zone by name needs TZDIR on NixOS: {zone!r}"
          unlock()
          machine.succeed(hyprland)

      with subtest("the password opened the keyring"):
          machine.wait_until_succeeds(asowner % "busctl --user list | grep -q org.freedesktop.secrets", timeout=60)

      with subtest("a desktop nobody chose a wallpaper for wears Standard's colours, not a bare grey"):
          # (Max's decision 12, 2026-12-08. A new desktop is under Dynamic,
          # which has no picture to make its colours from: the dock puts up
          # the picture of Standard's own palette — launcher wall_follow.rs.)
          # What each screen shows, in the picture program's own words.
          shown = asowner % "export WAYLAND_DISPLAY=$(ls $XDG_RUNTIME_DIR | grep -v lock | grep -m1 ^wayland-); awww query"
          machine.wait_until_succeeds(shown + " | grep -q palette-walls", timeout=180)
          print(machine.succeed(shown))
          # Shown, never saved: saved, it would be the picture Dynamic makes
          # its colours from.
          import json
          saved = machine.execute(asowner % "cat ~/.config/golem/settings.json 2>/dev/null")[1]
          settings = json.loads(saved) if saved.strip() else {}
          assert not settings.get("wallpaper"), f"the stand-in picture was saved as the wallpaper: {settings.get('wallpaper')}"
          assert not settings.get("wallpaper_follows"), "a desktop under Dynamic was made to follow its colours"
          machine.screenshot("desktop-no-wallpaper-chosen")

      with subtest("the portal answers: a file chooser, the look, a screen to share"):
          portal = asowner % "busctl --user introspect org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop"
          machine.wait_until_succeeds(portal + " | grep -q org.freedesktop.portal.FileChooser", timeout=60)
          machine.succeed(portal + " | grep -q org.freedesktop.portal.Settings")
          machine.succeed(portal + " | grep -q org.freedesktop.portal.ScreenCast")
          # Nobody answers for Secret (desktop/portals.nix says why).
          machine.fail(portal + " | grep -q org.freedesktop.portal.Secret")

      with subtest("Shift+Print leaves a picture in Pictures/Screenshots"):
          machine.send_key("shift-print")
          machine.wait_until_succeeds("ls /home/${owner}/*/Screenshots/*.png", timeout=60)
          print(machine.succeed("ls -la /home/${owner}/*/Screenshots/"))

      # Only with a dock that records (the pinned one may be older than the key).
      if machine.execute(asowner % "waverunner-ctl record state")[0] == 0:
          with subtest("Ctrl+Print records the screen until it is pressed again"):
              films = "ls /home/${owner}/*/Screencasts/*.mp4"
              machine.send_key("ctrl-print")
              machine.wait_until_succeeds("pgrep -u ${owner} -x wf-recorder", timeout=30)
              machine.sleep(5)
              machine.send_key("ctrl-print")
              machine.wait_until_fails("pgrep -u ${owner} -x wf-recorder", timeout=30)
              machine.wait_until_succeeds(films, timeout=30)
              print(machine.succeed("ls -la /home/${owner}/*/Screencasts/"))
              machine.succeed("test $(stat -c %s /home/${owner}/*/Screencasts/*.mp4) -gt 2048")
      else:
          print("this dock has no `record`: the recording key is not tried")

      with subtest("an app that asks for the administrator's password gets a window"):
          machine.wait_until_succeeds(asowner % "systemctl --user is-active hyprpolkitagent.service", timeout=60)
          # The windows there are, by their addresses (one a line).
          windows = asowner % "for d in $XDG_RUNTIME_DIR/hypr/*/; do HYPRLAND_INSTANCE_SIGNATURE=$(basename $d) hyprctl clients; done | grep ^Window | cut -d\\  -f2 | sort"
          before = set(machine.execute(windows)[1].split())
          # Asked from inside the session, as an app does. With an agent the
          # request WAITS for the window; with none it is refused at once.
          machine.succeed(asowner % "systemd-run --user --collect --quiet --unit=golem-pk-probe ${pkgs.coreutils}/bin/timeout 60 /run/wrappers/bin/pkexec ${pkgs.coreutils}/bin/true")
          asked = set()
          for _ in range(30):
              asked = set(machine.execute(windows)[1].split()) - before
              if asked:
                  break
              machine.sleep(1)
          assert asked, "no window came for the administrator's password"
          machine.succeed(asowner % "systemctl --user is-active golem-pk-probe.service")
          print(machine.succeed(asowner % "for d in $XDG_RUNTIME_DIR/hypr/*/; do HYPRLAND_INSTANCE_SIGNATURE=$(basename $d) hyprctl clients; done | grep -E ^Window\\|class:\\|title:"))
          # Nobody answers: the request is taken back, and its window goes.
          machine.succeed(asowner % "systemctl --user stop golem-pk-probe.service")
          for _ in range(30):
              if not (asked & set(machine.execute(windows)[1].split())):
                  break
              machine.sleep(1)
          left = asked & set(machine.execute(windows)[1].split())
          assert not left, f"the password window stayed after the request was taken back: {left}"

      with subtest("a desktop that crashes comes back locked"):
          old = machine.succeed(hyprland).split()[0]
          machine.succeed("kill -SEGV " + old)
          machine.wait_until_succeeds(hyprland + " | grep -v -x " + old, timeout=120)
          machine.wait_until_succeeds(lock, timeout=120)
          unlock()
          machine.fail("test -e /run/golem/rollback-pending")

      print(machine.succeed("systemctl --failed --no-legend --plain || true"))
    '';
}
