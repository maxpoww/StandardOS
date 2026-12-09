# updates/lock-test — THE LOCK SCREEN, made to fail in every way we know of, in
# the session test's VM (2026-11-25, Max: "make it as reliable and secure as
# possible").
#
# What must hold, each a subtest:
#   1. the login: the lock screen is the first screen, and how long the
#      desktop stood open before it (printed: the window a hand at the
#      keyboard had);
#   2. killed (KILL, as the out-of-memory killer does) or crashed (SEGV),
#      a lock screen is started again at once, the session never unlocked in
#      between, and the password opens the new one;
#   3. its config gone, it comes up plain; a broken palette file does not
#      keep it down;
#   4. a switch to a newer system while locked (golem-lock-refresh) gives a
#      new lock screen, still locked;
#   5. the owner's "ask the password at the start" (Controls) is followed,
#      and a desktop coming back after a crash asks whatever it says;
#   6. every sleep locks first, under caffeine too, and the machine goes to
#      sleep only once the session is locked;
#   7. a desktop that crashes WHILE locked comes back locked, the lock
#      screen of the dead desktop leaves nothing running behind, and
#      hypridle (the idle lock, the lock before sleep) works again: 0.1.7
#      hangs in its exit when its compositor dies.
#   8. hypridle started again as the dock starts it (Controls → Lock screen)
#      still locks when left alone.
#   9. the lock before a sleep takes no desktop picture, and logind waits
#      15 s for it; a hibernation forgets the password typed since the start
#      (the phone and a finger open nothing until it is typed again), and
#      the wake's lock screen drops its fingerprint (2026-12-03).
# "Locked" is the compositor's word, as the lock screen heard it (its log);
# hypridle's journal ("Wayland session got locked"/"unlocked") is the witness
# where it was not restarted (one started again misses the first word).
#
# Run by hand before a merge that touches the lock screen, with its look's
# edges (screens plugged in while locked, the film's player killed, a still
# lock that rests: updates/lock-edge-test.nix):
#   nix build .#lock-test .#lock-edge-test -L
{ pkgs, modules, specialArgs }:

pkgs.testers.runNixOSTest {
  name = "golem-lock";
  node.pkgsReadOnly = false;
  # A hang costs 30 minutes, not the default hour.
  globalTimeout = 1800;
  node.specialArgs = specialArgs;

  nodes.machine = { config, lib, pkgs, ... }: {
    imports = modules;
    # Hyprland's own log, with times (off by default): the login's open
    # window is read from it.
    # The lockout, short enough to wait out here (the real one: ten minutes).
    standard.lockout.seconds = 45;
    # fprintd, with no reader: the lock screen with the fingerprint beside
    # the field must still open with the password.
    services.fprintd.enable = true;
    # Its reader: libfprint's virtual one, fed through a socket by the test.
    systemd.services.fprintd.environment.FP_VIRTUAL_DEVICE = "/run/fp-virtual.sock";
    home-manager.users.${config.standard.owner} = {
      standard.home.hyprlandExtra = "hl.config({ debug = { disable_logs = false } })";
    };
    virtualisation.graphics = false;
    virtualisation.qemu.options = [
      "-vga none" "-device virtio-gpu-pci"
      # USB to plug things into while locked (device_add at run time): a
      # controller, a network adapter's link, a stick's (empty) disk.
      "-device qemu-xhci,id=xhci"
      "-netdev user,id=usbnet0"
      "-blockdev driver=null-co,node-name=stick0,size=67108864,read-zeroes=on"
    ];
    virtualisation.forwardPorts = lib.mkForce [ ];
    networking.hostName = lib.mkForce "machine";
    boot.consoleLogLevel = lib.mkForce 7;
  };

  testScript = { nodes, ... }:
    let
      owner = nodes.machine.standard.owner;
      password = nodes.machine.users.users.${owner}.initialPassword;
      home = nodes.machine.home-manager.users.${owner};
      refresh = home.standard.home.lockRefresh;
    in ''
      import time

      hyprland = "pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'"
      socket = "ls /run/user/$(id -u ${owner})/hypr/*/.socket.sock"
      lock = "pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'"
      asowner = "su - ${owner} -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u); export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus; %s'"
      # The live desktop's instance (after a crash the dead one's folder stays).
      # (Hyprland writes its lock file a moment after its first frame.)
      live_sig = "for d in /run/user/$(id -u ${owner})/hypr/*/; do p=$(head -1 $d/hyprland.lock 2>/dev/null) && kill -0 $p 2>/dev/null && basename $d; done | tail -1 | grep ."
      run = "/run/user/$(id -u ${owner})/golem"

      def in_desktop(cmd):
          """A command started BY the compositor (as Super+L does)."""
          sig = machine.succeed(live_sig).strip()
          machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=" + sig
                          + " hyprctl dispatch 'hl.dsp.exec_cmd(\"" + cmd + "\")'")

      def hyprctl(args):
          """hyprctl as the owner on the live desktop, as a shell command."""
          return ("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$("
                  + live_sig + ") hyprctl " + args)

      def hypr(args):
          """hyprctl as the owner, on the live desktop."""
          sig = machine.succeed(live_sig).strip()
          return machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=" + sig
                                 + " hyprctl " + args).strip()

      def owner_file(path, text):
          # (Whole, in one step: the dock watches its settings and puts a
          # half-written file aside as corrupt — lock-test, 2026-12-01.)
          machine.succeed("cat > " + path + ".new <<'EOF'\n" + text + "\nEOF")
          machine.succeed("chown ${owner}: " + path + ".new && mv -f " + path + ".new " + path)

      def count(word):
          return machine.succeed("journalctl -o cat _SYSTEMD_USER_UNIT=hypridle.service | grep -c 'Wayland session got " + word + "$' || true").strip()

      # "Locked" is the compositor's word, as the lock screen heard it (its
      # log: "onLockLocked called"). hypridle hears it too, but one started
      # again mid-session with its timed steps misses the first word it is
      # sent (hypridle 0.1.7; measured here, 2026-11-25), so it is the
      # witness only where it has not been restarted.
      def wait_locked():
          machine.wait_until_succeeds(lock, timeout=60)
          try:
              machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx true", timeout=60)
          except Exception:
              sig = machine.succeed(live_sig).strip()
              print(machine.execute("for p in $(pgrep -u ${owner} -x hypridle); do echo == hypridle $p; ls -l /proc/$p/fd; grep . /proc/$p/task/*/wchan; gdb -batch -p $p -ex 'thread apply all bt' 2>&1 | grep -E '^#|^Thread' | head -60; done")[1])
              print(machine.execute("pgrep -u ${owner} -a 'hyprlock|hypridle|lock'; echo --- lock.log; cat " + run + "/lock.log; echo --- hyprland; grep -i -E 'session ?lock|lock notif|locked' /run/user/$(id -u ${owner})/hypr/" + sig + "/hyprland.log | tail -20; echo --- hypridle; journalctl -o short-monotonic _SYSTEMD_USER_UNIT=hypridle.service | grep -v -E 'iface|Bound to|rule|on-timeout|on-resume|ignore_inhibit' | tail -60")[1])
              raise

      def pid_of_lock():
          return machine.succeed(lock).split()[0]

      def unlock():
          # The lock screen takes a moment to listen (its fade in).
          machine.sleep(8)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=60)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)

      def super_l():
          machine.send_key("meta_l-l")
          wait_locked()

      def replaced_while_locked(signal):
          old = pid_of_lock()
          unlocked_before = count("unlocked")
          machine.succeed("kill -" + signal + " " + old)
          machine.wait_until_succeeds(lock + " | grep -v -x " + old, timeout=30)
          new = pid_of_lock()
          assert new != old, (old, new)
          # The session never opened in between.
          assert count("unlocked") == unlocked_before, "the session unlocked when its lock screen died"
          print(machine.succeed("cat " + run + "/lock.died.log | tail -5"))
          # The new one came to a locked session: the desktop stayed hidden
          # (hyprland-session-relock-hidden.patch).
          sig = machine.succeed(live_sig).strip()
          machine.wait_until_succeeds("grep -q 'a relock: the desktop stays hidden' /run/user/$(id -u ${owner})/hypr/" + sig + "/hyprland.log", timeout=30)
          unlock()

      machine.wait_for_unit("greetd.service")
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=120)

      with subtest("the login: the lock screen is the first screen"):
          machine.wait_until_succeeds(lock, timeout=120)
          machine.wait_until_succeeds(live_sig, timeout=60)
          sig = machine.succeed(live_sig).strip()
          hlog = "/run/user/$(id -u ${owner})/hypr/" + sig + "/hyprland.log"
          # (Measured, not judged: printed for the record.)
          if machine.execute("timeout 30 sh -c \"until grep -q 'Session got locked by' " + hlog + "; do sleep 1; done\"")[0] == 0:
              def at(pattern):
                  t = machine.succeed("grep -m1 '" + pattern + "' " + hlog + " | grep -o '@ [0-9:.]*' | head -1").strip()
                  h, m, sec = t[2:].split(":")
                  return t, int(h) * 3600 + int(m) * 60 + float(sec)
              ready = at("Hyprland is ready")
              locked_at = at("Session got locked by")
              print("THE LOGIN'S OPEN WINDOW: the compositor ready at " + ready[0] + ", the session locked at " + locked_at[0]
                    + " = " + str(round(locked_at[1] - ready[1], 2)) + " s")
          else:
              print(machine.succeed("head -5 " + hlog + "; grep -c . " + hlog))
              print("THE LOGIN'S OPEN WINDOW: not in Hyprland's log")
          # No key of the desktop works until the lock is up: the login's keymap.
          assert hypr("submap") == "login", hypr("submap")
          unlock()
          machine.wait_until_succeeds("test \"$(runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$(" + live_sig + ") hyprctl submap)\" = default", timeout=10)

      with subtest("unlocked, hypridle holds the sleep until a lock is on the screen"):
          print(machine.succeed("systemd-inhibit --list --no-legend --no-pager"))
          machine.succeed("systemd-inhibit --list --no-legend --no-pager | grep hypridle | grep sleep | grep -q delay")

      with subtest("a lock screen killed as the out-of-memory killer does is started again, still locked"):
          super_l()
          replaced_while_locked("KILL")

      with subtest("a lock screen that crashes is started again, still locked"):
          super_l()
          replaced_while_locked("SEGV")

      with subtest("Super+L on a lock that is up starts no second one"):
          super_l()
          one = pid_of_lock()
          machine.send_key("meta_l-l")
          machine.sleep(3)
          assert machine.succeed(lock).split() == [one], machine.succeed(lock)
          unlock()

      with subtest("two locks at one moment are one lock screen, and the next lock still locks"):
          # (Hyprland lets a second lock client take over from a live one; the
          # first then waits for ever and counted as "a lock is up".)
          in_desktop("lock")
          in_desktop("lock")
          machine.send_key("meta_l-l")
          wait_locked()
          machine.sleep(5)
          assert len(machine.succeed(lock).split()) == 1, machine.succeed(lock)
          unlock()
          machine.fail(lock)
          # And while one is being started again after it died: Super+L mashed.
          super_l()
          machine.succeed("kill -KILL " + pid_of_lock())
          for _ in range(4):
              machine.send_key("meta_l-l")
          machine.sleep(5)
          assert len(machine.succeed(lock).split()) == 1, machine.succeed(lock)
          unlock()
          machine.fail(lock)
          super_l()
          unlock()

      with subtest("its config gone, the screen still locks"):
          conf = "/home/${owner}/.config/hypr/hyprlock.conf"
          machine.succeed("mv " + conf + " " + conf + ".away")
          super_l()
          unlock()
          machine.succeed("mv -f " + conf + ".away " + conf)

      with subtest("a lock screen that keeps dying at once comes back plain, still locked"):
          super_l()
          unlocked_before = count("unlocked")
          for _ in range(2):
              old = pid_of_lock()
              machine.succeed("kill -KILL " + old)
              machine.wait_until_succeeds(lock + " | grep -v -x " + old, timeout=30)
          machine.wait_until_succeeds("pgrep -u ${owner} -f 'hyprlock.*-c .*hyprlock-plain.conf'", timeout=30)
          assert count("unlocked") == unlocked_before, "the session unlocked while its lock screen kept dying"
          unlock()

      with subtest("a broken palette file does not keep it down"):
          theme = "/home/${owner}/.local/state/golem/theme/hyprlock.conf"
          machine.succeed("cp " + theme + " /tmp/theme.keep")
          machine.succeed("printf '%s\\n' '$golem_bg = )))(((' 'source = /nowhere/at/all.conf' 'input-field {' '  rounding = banana' 'label {{{' > " + theme)
          super_l()
          # The owner's config, not the plain one: hyprlock passes over what it cannot read.
          machine.fail("pgrep -u ${owner} -f 'hyprlock.*hyprlock-plain.conf'")
          unlock()
          machine.succeed("cp /tmp/theme.keep " + theme)

      with subtest("the lock screen stands on the wallpaper the dock wrote, under its veil; a missing one is the palette's ground"):
          import os, tempfile
          theme = "/home/${owner}/.local/state/golem/theme/hyprlock.conf"
          machine.succeed("cp " + theme + " /tmp/theme.keep")
          # A solid red picture, 16 x 16 (no tools in the VM: its bytes here).
          machine.succeed("echo iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mN4JidHEmIY1TCqYfhqAAD1FCIQPrrBgQAAAABJRU5ErkJggg== | base64 -d > /home/${owner}/wall.png && chown ${owner} /home/${owner}/wall.png")
          def colour_left():
              # The screen as QEMU has it, read at the left edge's middle (no
              # word or field there): (r, g, b).
              shot = os.path.join(tempfile.gettempdir(), "lock-bg.ppm")
              machine.send_monitor_command("screendump " + shot)
              data = open(shot, "rb").read()
              parts = data.split(b"\n", 3)
              w, h = map(int, parts[1].split())
              px = parts[3]
              i = ((h // 2) * w + w // 12) * 3
              return px[i], px[i + 1], px[i + 2]
          def locked_on(text):
              owner_file(theme, text)
              super_l()
              machine.sleep(3)
              c = colour_left()
              unlock()
              return c
          r, g, b = locked_on("$golem_wallpaper = /home/${owner}/wall.png\n$golem_veil = rgba(00000000)\n")
          assert r > 200 and g < 70 and b < 70, ("the wallpaper is not on the lock screen", (r, g, b))
          r, g, b = locked_on("$golem_wallpaper = /home/${owner}/wall.png\n$golem_veil = rgba(00000080)\n")
          assert 90 < r < 150 and g < 40, ("the veil is not over it", (r, g, b))
          # A picture that is gone: the palette's ground, and it still opens.
          r, g, b = locked_on("$golem_wallpaper = /home/${owner}/gone.png\n")
          assert r < 60 and g < 60 and b < 60, ("a missing wallpaper did not fall back to the ground", (r, g, b))
          machine.fail("pgrep -u ${owner} -f 'hyprlock.*hyprlock-plain.conf'")
          machine.succeed("cp /tmp/theme.keep " + theme)

      with subtest("a moving background plays while locked, and its player goes with the lock"):
          import time
          ff = "${pkgs.ffmpeg-headless}/bin/ffmpeg"
          # Red then blue, 0.4 s each, round and round.
          machine.succeed(ff + " -loglevel error -f lavfi -i color=c=red:s=64x64:d=0.4 -f lavfi -i color=c=blue:s=64x64:d=0.4 -filter_complex '[0][1]concat=n=2:v=1' /home/${owner}/anim.gif && chown ${owner} /home/${owner}/anim.gif")
          owner_file(theme, "$golem_wallpaper_live = /home/${owner}/anim.gif\n")
          super_l()
          machine.sleep(3)
          machine.succeed("pgrep -u ${owner} -f 'ffmpeg.*anim.gif'")
          # Moving from the lock's first frame (2026-11-28, Max: "it takes
          # half a second for the BG to start moving"): its player started
          # before the lock showed, its first frame on the lock's first.
          print(machine.succeed("grep -a 'background video' " + run + "/lock.log | head -6"))
          machine.succeed("grep -q 'background video: started early' " + run + "/lock.log")
          # (Taken over by the lock: "started N ms ago". Whether its first
          # frame was already out for the lock's first depends on the
          # machine's load: told, not asserted.)
          machine.succeed("grep -a -q -E 'background video: playing .* started [0-9]+ ms ago' " + run + "/lock.log")
          seen = set()
          for _ in range(14):
              r, g, b = colour_left()
              seen.add("red" if r > 150 and b < 90 else "blue" if b > 150 and r < 90 else "other")
              time.sleep(0.15)
          print("the moving background showed:", seen)
          assert "red" in seen and "blue" in seen, ("the background does not move", seen)
          unlock()
          machine.wait_until_fails("pgrep -u ${owner} -f 'ffmpeg.*anim.gif'", timeout=10)
          # A FILM: tried on the graphics chip first; this VM has none that
          # decodes, so it must go on in software, and still move.
          machine.succeed(ff + " -loglevel error -f lavfi -i color=c=red:s=64x64:d=0.4:r=25 -f lavfi -i color=c=blue:s=64x64:d=0.4:r=25 -filter_complex '[0][1]concat=n=2:v=1' -c:v mpeg4 /home/${owner}/anim.mp4 && chown ${owner} /home/${owner}/anim.mp4")
          owner_file(theme, "$golem_wallpaper_live = /home/${owner}/anim.mp4\n")
          super_l()
          machine.sleep(4)
          seen = set()
          for _ in range(14):
              r, g, b = colour_left()
              seen.add("red" if r > 150 and b < 90 else "blue" if b > 150 and r < 90 else "other")
              time.sleep(0.15)
          print("the film showed:", seen)
          print(machine.succeed("grep -a 'background video' " + run + "/lock.log | tail -3"))
          assert "red" in seen and "blue" in seen, ("the film does not move", seen)
          unlock()
          machine.wait_until_fails("pgrep -u ${owner} -f 'ffmpeg.*anim.mp4'", timeout=10)
          # Something that is no film: the ground, and the lock works as ever.
          machine.succeed("echo 'not a picture' > /home/${owner}/broken.gif && chown ${owner} /home/${owner}/broken.gif")
          r, g, b = locked_on("$golem_wallpaper_live = /home/${owner}/broken.gif\n")
          assert r < 60 and g < 60 and b < 60, ("a broken film did not leave the ground", (r, g, b))
          machine.fail("pgrep -u ${owner} -f 'ffmpeg.*broken.gif'")
          machine.succeed("cp /tmp/theme.keep " + theme)

      # THE STANDARD LOCK SCREEN (2026-11-27): what golem-lock-feed writes while
      # locked (hyprlock reads the files: file[] labels), and what it does.
      part = lambda p: machine.succeed("cat " + run + "/lock/" + p + " 2>/dev/null || true")
      with subtest("the Standard's parts: the day, whose computer, the network; Caps Lock shows while it is on"):
          super_l()
          machine.wait_until_succeeds("test -s " + run + "/lock/date", timeout=20)
          day = part("date")
          today = machine.succeed("date +%-d").strip()
          assert today in day, ("the day is not today", day, today)
          gecos = machine.succeed("getent passwd ${owner} | cut -d: -f5 | cut -d, -f1").strip()
          assert part("name") == (gecos or "${owner}"), ("whose computer", part("name"), gecos)
          # The account's picture: ~/.face, else the quiet figure.
          face = machine.succeed("readlink /home/${owner}/.cache/golem/lock-face").strip()
          has_face = machine.execute("test -s /home/${owner}/.face")[0] == 0
          assert face.endswith("/.face") if has_face else face.endswith("golem-lock-face.png"), face
          print("status:", part("status"))
          assert "\U000F0200" in part("status"), ("the cable's sign is not there", part("status"))
          # The curtain's clock is drawn (its time through the dock's variable,
          # `$golem_time`); before any key (a key brings the card).
          import os, tempfile
          shot = os.path.join(tempfile.gettempdir(), "lock-clock.ppm")
          t0 = time.time()
          while True:
              machine.send_monitor_command("screendump " + shot)
              data = open(shot, "rb").read()
              hdr = data.split(b"\n", 3)
              w, h = map(int, hdr[1].split())
              px = hdr[3]
              lit = 0
              # (The look is drawn for 1440×900: this screen shows it at its share.)
              F = min(w / 1440.0, h / 900.0)
              for y in range(int(240 * F), int(390 * F)):
                  for x in range(w // 2 - 150, w // 2 + 150):
                      i = (y * w + x) * 3
                      lit += px[i] > 170 and px[i + 1] > 170 and px[i + 2] > 170
              # (This VM draws in software: a frame making the words' soft
              # shadows takes seconds here.)
              if lit > 150 or time.time() - t0 > 15:
                  break
              time.sleep(1)
          print("the curtain's clock after", round(time.time() - t0, 1), "s")
          if lit <= 150:
              # What stood (a half-size grey picture, base64, for a person to look at).
              import base64
              g = bytes(max(px[(y * w + x) * 3:(y * w + x) * 3 + 3]) for y in range(0, h, 2) for x in range(0, w, 2))
              print("CURTAIN-PGM", base64.b64encode(b"P5\n%d %d\n255\n" % (w // 2, h // 2) + g).decode())
              print(machine.succeed("(grep -a -E 'stage:|onLock|gathered|ERR' " + run + "/lock.log | tail -20) 2>&1 || true"))
          assert lit > 150, ("no clock on the curtain", lit)
          assert part("caps") == ""
          machine.send_key("caps_lock")
          machine.wait_until_succeeds("grep -q 'Caps Lock' " + run + "/lock/caps", timeout=10)
          machine.send_key("caps_lock")
          machine.wait_until_succeeds("! test -s " + run + "/lock/caps", timeout=10)
          # No animation (no fade in or out, so no picture of the screen for one).
          machine.succeed("grep -q 'Skipping screencopy' " + run + "/lock.log")
          # The file labels are hyprlock's own reading: no program a second.
          lp = pid_of_lock()
          kids = machine.succeed("{ ps -o pid= --ppid " + lp + " || true; } | wc -l").strip()
          assert kids == "0", ("the lock screen starts programs while it stands", machine.succeed("ps -f --ppid " + lp + " || true"))
          unlock()
          machine.wait_until_fails("pgrep -u ${owner} -f golem-lock-feed", timeout=10)
          assert part("date") == "" and part("name") == "", "the parts were not emptied after the unlock"

      with subtest("what plays shows on the lock screen, and its button there pauses it"):
          ff = "${pkgs.ffmpeg-headless}/bin/ffmpeg"
          machine.succeed(ff + " -loglevel error -f lavfi -i sine=frequency=440:duration=600 -metadata title='Test Song' -metadata artist='Golem & Co' /home/${owner}/song.ogg && chown ${owner} /home/${owner}/song.ogg")
          machine.succeed(asowner % "nohup ${pkgs.mpv}/bin/mpv --no-config --no-video --ao=null --script=${pkgs.mpvScripts.mpris}/share/mpv/scripts/mpris.so /home/${owner}/song.ogg >/dev/null 2>&1 &")
          machine.wait_until_succeeds(asowner % "${pkgs.playerctl}/bin/playerctl status | grep -qx Playing", timeout=30)
          super_l()
          machine.wait_until_succeeds("grep -q 'Test Song' " + run + "/lock/media", timeout=20)
          media = part("media")
          assert "Golem &amp; Co" in media, ("the artist, written for the screen", media)
          assert part("play") != "" and part("prev") != "" and part("next") != ""
          machine.sleep(3)
          # The play/pause sign: the bright pixels at the foot's middle.
          import os, tempfile
          shot = os.path.join(tempfile.gettempdir(), "lock-media.ppm")
          machine.send_monitor_command("screendump " + shot)
          data = open(shot, "rb").read()
          parts3 = data.split(b"\n", 3)
          w, h = map(int, parts3[1].split())
          px = parts3[3]
          xs, ys = [], []
          F = min(w / 1440.0, h / 900.0)
          for y in range(int(436 * F), int(490 * F)):
              for x in range(w // 2 - 16, w // 2 + 16):
                  i = (y * w + x) * 3
                  if px[i] > 170 and px[i + 1] > 170 and px[i + 2] > 170:
                      xs.append(x); ys.append(y)
          assert xs, "no play/pause sign under the clock"
          cx, cy = (min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2
          print("the play/pause sign at", cx, cy, "of", w, h)
          # The pointer put there by the compositor (QEMU's monitor moves it
          # only by steps, through the pointer's acceleration), then a click.
          hypr("dispatch 'hl.dsp.cursor.move({ x = %d, y = %d })'" % (cx, cy))
          machine.sleep(1)
          machine.send_monitor_command("mouse_button 1")
          machine.send_monitor_command("mouse_button 0")
          machine.wait_until_succeeds(asowner % "${pkgs.playerctl}/bin/playerctl status | grep -qx Paused", timeout=15)
          machine.wait_until_succeeds("grep -q '\uf04b' " + run + "/lock/play", timeout=10)
          unlock()
          machine.wait_until_fails("pgrep -u ${owner} -f 'playerctl --follow'", timeout=10)
          machine.succeed("pkill -u ${owner} -x mpv || true")

      with subtest("a lock leaves the music playing; the lock before a sleep pauses it, and the lock screen shows it paused"):
          # (Max, 2026-12-09: it played on through the sleep, broken up, and
          # woke playing on the lock screen.)
          status = asowner % "${pkgs.playerctl}/bin/playerctl status"
          machine.succeed(asowner % "nohup ${pkgs.mpv}/bin/mpv --no-config --no-video --ao=null --script=${pkgs.mpvScripts.mpris}/share/mpv/scripts/mpris.so /home/${owner}/song.ogg >/dev/null 2>&1 &")
          machine.wait_until_succeeds(status + " | grep -qx Playing", timeout=30)
          super_l()
          machine.wait_until_succeeds("grep -q 'Test Song' " + run + "/lock/media", timeout=20)
          machine.sleep(2)
          assert machine.succeed(status).strip() == "Playing", "a plain lock paused the music"
          unlock()
          assert machine.succeed(status).strip() == "Playing"
          # The lock a sleep asks for (hypridle's before_sleep_cmd runs this).
          in_desktop("/etc/profiles/per-user/${owner}/bin/lock --sleep")
          machine.wait_until_succeeds(status + " | grep -qx Paused", timeout=10)
          wait_locked()
          # Paused on the lock screen: its button is the play sign.
          machine.wait_until_succeeds("grep -q 'Test Song' " + run + "/lock/media", timeout=20)
          machine.wait_until_succeeds("grep -q '' " + run + "/lock/play", timeout=10)
          # Already locked and playing again, a sleep still pauses it.
          machine.succeed(asowner % "${pkgs.playerctl}/bin/playerctl play")
          machine.wait_until_succeeds(status + " | grep -qx Playing", timeout=10)
          in_desktop("/etc/profiles/per-user/${owner}/bin/lock --sleep")
          machine.wait_until_succeeds(status + " | grep -qx Paused", timeout=10)
          unlock()
          machine.wait_until_fails("pgrep -u ${owner} -f 'playerctl --follow'", timeout=10)
          machine.succeed("pkill -u ${owner} -x mpv || true")

      with subtest("notifications that came while locked: app and count, newest first; no weather (gone)"):
          theme = "/home/${owner}/.local/state/golem/theme/hyprlock.conf"
          machine.succeed("cp " + theme + " /tmp/theme.keep2")
          owner_file(run + "/notified", "1\tOld news")
          super_l()
          machine.sleep(2)
          now = int(machine.succeed("date +%s%3N").strip())
          owner_file(run + "/notified", "1\tOld news\n%d\tSignal\n%d\tMail\n%d\tSignal" % (now, now + 1, now + 2))
          machine.wait_until_succeeds("grep -q Signal " + run + "/lock/notes", timeout=10)
          notes = part("notes").splitlines()
          print("notes:", notes)
          assert len(notes) == 2 and notes[0].startswith("Signal") and "2" in notes[0] and notes[1].startswith("Mail"), notes
          assert "Old" not in part("notes")
          # No weather: no part, no label.
          machine.fail("test -e " + run + "/lock/weather")
          unlock()
          machine.succeed("cp /tmp/theme.keep2 " + theme)

      with subtest("the curtain and the card: a key brings the card and is typed there; Escape, and 10 s with nothing typed, the curtain; the desktop's picture goes with the lock"):
          import os, tempfile
          def stage():
              return machine.succeed("grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1").strip()
          def centre(tag):
              shot = os.path.join(tempfile.gettempdir(), "lock-" + tag + ".ppm")
              machine.send_monitor_command("screendump " + shot)
              data = open(shot, "rb").read()
              hdr = data.split(b"\n", 3)
              w, h = map(int, hdr[1].split())
              px = hdr[3]
              return [px[((h // 2 + dy) * w + w // 2 + dx) * 3 + c] for dy in range(-100, 100, 8) for dx in range(-180, 180, 12) for c in range(3)]
          super_l()
          machine.wait_until_succeeds("ls " + run + "/lock/desktop-*.jpg", timeout=10)
          machine.sleep(3)
          assert stage() == "stage: rest", stage()
          rest = centre("rest")
          machine.send_key("x")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1)\" = 'stage: auth'", timeout=10)
          machine.sleep(1)
          card = centre("card")
          diff = sum(abs(a - b) for a, b in zip(rest, card)) / len(rest)
          print("the card against the curtain, mean difference in the middle:", diff)
          assert diff > 4, "the card does not show"
          # Nothing typed (the x taken back): the curtain after 10 s.
          machine.send_key("backspace")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1)\" = 'stage: rest'", timeout=25)
          machine.send_key("y")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1)\" = 'stage: auth'", timeout=10)
          machine.send_key("esc")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1)\" = 'stage: rest'", timeout=5)
          # The password typed on the curtain: its first key brings the card
          # and counts.
          unlock()
          machine.wait_until_fails("ls " + run + "/lock/desktop-*.jpg", timeout=10)

      with subtest("the lock before a sleep (lock --sleep) takes no picture of the desktop, and logind waits up to 15 s for it"):
          # (2026-12-03, the review's (d): the pictures were up to 2 s of the
          # 5 s logind waited; a slow machine slept first, and woke open.)
          assert machine.succeed("busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager InhibitDelayMaxUSec").strip() == "t 15000000"
          in_desktop("/etc/profiles/per-user/${owner}/bin/lock --sleep")
          wait_locked()
          machine.sleep(2)
          machine.fail("ls " + run + "/lock/desktop-*.jpg")
          unlock()

      with subtest("where fprintd is, the fingerprint stands beside the field: the password still opens it, a finger enrolled opens it, another does not"):
          # (Nowhere a session is opened: a finger opens the lock screen only,
          # hardware/fingerprint.nix; the text login keeps to the password.)
          machine.fail("grep -q fprintd /etc/pam.d/hyprlock /etc/pam.d/login /etc/pam.d/greetd")
          super_l()
          machine.succeed("pgrep -u ${owner} -f 'hyprlock.*hyprlock-fingerprint.conf'")
          unlock()
          # libfprint's virtual reader (FP_VIRTUAL_DEVICE below): a command a
          # connection, "SCAN <finger>".
          def touch(finger):
              machine.wait_until_succeeds("printf 'SCAN " + finger + "' | ${pkgs.socat}/bin/socat - UNIX-CONNECT:/run/fp-virtual.sock", timeout=30)
          machine.succeed("systemd-run --unit fp-enroll fprintd-enroll -f right-index-finger ${owner}")
          for _ in range(5):
              touch("golem-finger")
              time.sleep(0.4)
          machine.wait_until_succeeds("fprintd-list ${owner} | grep -q right-index-finger", timeout=30)
          super_l()
          machine.sleep(3)
          touch("someone-else")
          machine.sleep(3)
          machine.succeed(lock)
          machine.succeed(hyprctl("locked") + " | grep -qx true")
          touch("golem-finger")
          machine.wait_until_fails(lock, timeout=30)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)

      with subtest("a switch to a newer system while locked: a new lock screen, still locked"):
          super_l()
          old = pid_of_lock()
          unlocked_before = count("unlocked")
          # This system's hyprlock is "an older system's" for a refresh told another is current.
          print(machine.succeed(asowner % "${refresh} /nix/store/0000000000000000000000000000000-hyprlock-newer"))
          machine.wait_until_succeeds(lock + " | grep -v -x " + old, timeout=30)
          assert count("unlocked") == unlocked_before, "the session unlocked during the refresh"
          # And one that IS current is left alone.
          now = pid_of_lock()
          machine.succeed(asowner % "${refresh}")
          machine.sleep(2)
          assert pid_of_lock() == now
          unlock()

      countdown = "golem-lock-countdown"
      field_up = "pgrep -u ${owner} -f '/bin/hyprlock$|/bin/hyprlock -c .*hyprlock-(plain|fingerprint).conf'"
      countdown_up = "pgrep -u ${owner} -f '/bin/hyprlock -c .*hyprlock-countdown.conf'"

      def wrong(n):
          for _ in range(n):
              machine.send_chars("not-the-password\n")
              machine.sleep(4)

      with subtest("ten wrong passwords: the password is not asked for, a countdown stands in the field's place"):
          super_l()
          machine.sleep(8)
          wrong(9)
          # Nine: still the field.
          machine.succeed(field_up)
          machine.fail(countdown_up)
          assert machine.succeed(asowner % (countdown + " --left")).strip() == "0"
          wrong(1)
          machine.wait_until_succeeds(countdown_up, timeout=30)
          machine.wait_until_fails(field_up, timeout=30)
          left = int(machine.succeed(asowner % (countdown + " --left")).strip())
          assert 0 < left <= 45, left
          print("the countdown says: " + machine.succeed(asowner % countdown).strip())
          # Never open on the way.
          assert hypr("locked") == "true"
          sig = machine.succeed(live_sig).strip()
          machine.succeed("grep -q 'a relock: the desktop stays hidden' /run/user/$(id -u ${owner})/hypr/" + sig + "/hyprland.log")

      with subtest("during the lockout the right password opens nothing — not the lock screen, not a text login"):
          machine.send_chars("${password}\n")
          machine.sleep(6)
          assert hypr("locked") == "true"
          machine.succeed(countdown_up)
          # Another console: the same count (desktop/lockout.nix).
          machine.succeed("chvt 2")
          machine.wait_until_tty_matches("2", "login: ")
          machine.send_chars("${owner}\n")
          # Locked out, the text login does not even ask for the password
          # (pam_faillock's preauth ends it there).
          machine.wait_until_tty_matches("2", "(account is locked|Login incorrect)", timeout=30)
          machine.sleep(2)
          print(machine.succeed("journalctl -b -o cat | grep -E 'FAILED LOGIN|account is locked' | tail -2 || true"))
          machine.fail("pgrep -u ${owner} -t tty2 bash")
          print(machine.succeed("journalctl -b -o cat | grep -i -E 'faillock|account is locked|Consecutive login failures' | tail -5 || true"))
          machine.succeed("chvt 1")

      def first_try_opens():
          """The right password once; True if the screen opened."""
          machine.sleep(8)
          machine.send_chars("${password}\n")
          for _ in range(20):
              machine.sleep(1)
              if machine.execute(lock)[0] != 0:
                  machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)
                  return True
          return False

      # (Measured 2026-11-25: after a round trip to another console, the first
      # password typed at the lock screen fails — a keystroke lost on the way
      # back, not the lock screen's doing; after a lockout with no console
      # switch the first one opens it. So the first case may take two.)
      with subtest("the lockout over: the field is back and the first password opens it"):
          machine.wait_until_succeeds(field_up, timeout=90)
          machine.wait_until_fails(countdown_up, timeout=30)
          assert hypr("locked") == "true"
          ok = first_try_opens()
          print("after a lockout with a console switch in it, the first password opened: " + str(ok))
          if not ok:
              print(machine.succeed("tail -20 " + run + "/lock.log"))
              assert first_try_opens(), "the second try did not open either"
          # A second lockout, no console switch this time.
          super_l()
          machine.sleep(8)
          wrong(10)
          try:
              machine.wait_until_succeeds(countdown_up, timeout=30)
          except Exception:
              print(machine.execute("t=$(runuser -u ${owner} -- /etc/profiles/per-user/${owner}/bin/golem-lock-countdown --file); echo tally=$t; ls -la $t; echo left=$(runuser -u ${owner} -- /etc/profiles/per-user/${owner}/bin/golem-lock-countdown --left); ps -u ${owner} -o pid,args | grep -E 'lock|inotify|sleep' | grep -v grep; echo --- lock.log; tail -15 " + run + "/lock.log; echo --- countdown; tail -15 " + run + "/lock-countdown.log; echo --- journal; journalctl -b --since -3min -o cat | grep -E '^lock:|faillock' | tail -20")[1])
              raise
          machine.wait_until_succeeds(field_up, timeout=90)
          machine.wait_until_fails(countdown_up, timeout=30)
          ok2 = first_try_opens()
          print("after a lockout with no console switch, the first password opened: " + str(ok2))
          if not ok2:
              print(machine.succeed("tail -20 " + run + "/lock.log"))
              assert first_try_opens(), "the second try did not open either"
          assert ok2, "the first password after a lockout's end did not open the screen"
          # The right password cleared the count: one wrong one now locks nothing.
          super_l()
          machine.sleep(8)
          wrong(1)
          machine.sleep(3)
          machine.fail(countdown_up)
          unlock()

      usb_devices = "for d in /sys/bus/usb/devices/*; do [ -e $d/idVendor ] && readlink -f $d; done | sort"

      def plug(qemu_device):
          """device_add one; the sysfs folder of what came up."""
          before = set(machine.succeed(usb_devices).split())
          machine.send_monitor_command("device_add " + qemu_device)
          for _ in range(30):
              machine.sleep(1)
              new = set(machine.succeed(usb_devices).split()) - before
              if new:
                  machine.sleep(2)
                  return new.pop()
          raise Exception("nothing came up for " + qemu_device)

      def authorized(dev):
          return machine.succeed("cat " + dev + "/authorized").strip()

      with subtest("locked, a USB network adapter or stick plugged in waits; a keyboard connects; after the unlock it stays out and the owner is told"):
          nets_before = machine.succeed("ls /sys/class/net | wc -l").strip()
          super_l()
          # The lock screen told logind, and every bus brings new devices up unauthorized.
          machine.wait_until_succeeds("s=$(loginctl show-user ${owner} -p Display --value) && loginctl show-session $s -p LockedHint --value | grep -qx yes", timeout=30)
          machine.wait_until_succeeds("test -e /run/golem/usb-lock/locked && ! grep -qvx 0 /sys/bus/usb/devices/usb*/authorized_default", timeout=30)
          net = plug("usb-net,netdev=usbnet0,id=usbnet,bus=xhci.0")
          stick = plug("usb-storage,drive=stick0,id=stick,bus=xhci.0")
          kbd = plug("usb-kbd,id=kbd2,bus=xhci.0")
          assert authorized(net) == "0", "the network adapter connected while locked"
          assert authorized(stick) == "0", "the stick connected while locked"
          assert authorized(kbd) == "1", "the keyboard did not connect while locked"
          assert machine.succeed("ls /sys/class/net | wc -l").strip() == nets_before, "a network interface came up while locked"
          print(machine.succeed("journalctl -u golem-usb-lock -b -o cat | tail -6"))
          unlock()
          machine.wait_until_succeeds("! grep -qvx 1 /sys/bus/usb/devices/usb*/authorized_default", timeout=30)
          machine.wait_until_succeeds("test ! -e /run/golem/usb-lock/locked && test ! -e /run/golem/usb-lock/left-out", timeout=30)
          # Never by itself after the unlock.
          machine.sleep(3)
          assert authorized(net) == "0" and authorized(stick) == "0"
          print(machine.succeed("journalctl -b -o cat -t golem-usb-lock | tail -6"))
          machine.succeed("journalctl -b -o cat -t golem-usb-lock | grep -q 'left out: plugged in while the screen was locked'")
          machine.succeed("journalctl -b -o cat -t golem-usb-lock | grep -q 'connected: a keyboard'")
          # The owner was told, a notification a device left out.
          machine.wait_until_succeeds("journalctl -b -o cat -u golem-usb-lock | grep -c 'told the owner:' | grep -qx 2", timeout=30)
          # Plugged in again, with the screen open: it works.
          machine.send_monitor_command("device_del usbnet")
          machine.sleep(3)
          net = plug("usb-net,netdev=usbnet0,id=usbnet,bus=xhci.0")
          assert authorized(net) == "1"
          machine.wait_until_succeeds("test $(ls /sys/class/net | wc -l) -gt " + nets_before, timeout=30)
          machine.send_monitor_command("device_del usbnet")
          machine.send_monitor_command("device_del stick")
          machine.send_monitor_command("device_del kbd2")

      with subtest("unlock with your phone: refused until the password was typed once since the start, then it opens"):
          # (What the phone's KDE Connect runs: `lock --phone`.)
          desk = "runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$(" + live_sig + ") /etc/profiles/per-user/${owner}/bin/lock --phone"
          super_l()
          machine.succeed("test -e " + run + "/password-since-start")   # the login's password
          machine.succeed("mv " + run + "/password-since-start /tmp/pss.keep")
          rc, out = machine.execute(desk + " 2>&1")
          print(out)
          assert rc == 1, "lock --phone without the password since the start: exit " + str(rc)
          machine.sleep(3)
          assert hypr("locked") == "true", "the phone opened the screen before any password since the start"
          machine.succeed("mv /tmp/pss.keep " + run + "/password-since-start")
          # As KDE Connect runs it after a desktop crash: the signature of a
          # desktop that is gone (a user service keeps the one it started with).
          machine.succeed(desk.replace("$(" + live_sig + ")", "0000deaddesktop_1_1"))
          machine.wait_until_fails(lock, timeout=30)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)
          # Opened by the phone, not the password: the keys came back too.
          assert hypr("submap") == "default"

      with subtest("a hibernation forgets the password since the start: the wake's lock screen drops the fingerprint, the phone and a finger open nothing, the password opens and is remembered"):
          # (2026-12-03, the review's (a).) The system's sleep hook, as
          # systemd-sleep runs it (this VM cannot hibernate); then the wake,
          # as hypridle's after_sleep_cmd runs it.
          hook = "/etc/systemd/system-sleep/golem-lock-forget"
          finger_lock = "pgrep -u ${owner} -f 'hyprlock.*hyprlock-fingerprint.conf'"
          super_l()
          machine.succeed(finger_lock)
          machine.succeed("test -e " + run + "/password-since-start")
          # A suspend, and the suspend leg of suspend-then-hibernate (a lid
          # closed on an install): the password is kept.
          machine.succeed("SYSTEMD_SLEEP_ACTION=suspend " + hook + " pre suspend")
          machine.succeed("SYSTEMD_SLEEP_ACTION=suspend " + hook + " pre suspend-then-hibernate")
          machine.succeed(hook + " post hibernate")
          machine.succeed("test -e " + run + "/password-since-start")
          # The leg that goes to disk: forgotten.
          print(machine.succeed("SYSTEMD_SLEEP_ACTION=hibernate " + hook + " pre suspend-then-hibernate"))
          machine.fail("test -e " + run + "/password-since-start")
          old = pid_of_lock()
          unlocked_before = count("unlocked")
          print(machine.succeed(asowner % "/etc/profiles/per-user/${owner}/bin/lock --after-sleep 2>&1"))
          machine.wait_until_succeeds(lock + " | grep -v -x " + old, timeout=30)
          machine.fail(finger_lock)
          assert count("unlocked") == unlocked_before, "the session unlocked when the fingerprint's lock screen went"
          assert hypr("locked") == "true", "open after the fingerprint's lock screen went"
          machine.sleep(5)
          # (With no lock screen asking for a finger, fprintd may have let its
          # reader go: no socket to touch is as good as a touch refused.)
          print(machine.execute("printf 'SCAN golem-finger' | ${pkgs.socat}/bin/socat - UNIX-CONNECT:/run/fp-virtual.sock 2>&1")[1])
          machine.sleep(3)
          assert hypr("locked") == "true", "a finger opened the screen after a hibernation"
          rc, out = machine.execute(desk + " 2>&1")
          print(out)
          assert rc == 1, "lock --phone after a hibernation: exit " + str(rc)
          machine.sleep(2)
          assert hypr("locked") == "true", "the phone opened the screen after a hibernation"
          unlock()
          machine.succeed("test -e " + run + "/password-since-start")
          # A wake with the password remembered changes nothing.
          super_l()
          old = pid_of_lock()
          machine.succeed(asowner % "/etc/profiles/per-user/${owner}/bin/lock --after-sleep")
          machine.sleep(3)
          assert pid_of_lock() == old, "a wake after a suspend replaced the lock screen"
          unlock()

      with subtest("the owner's choice for the start (Controls) is followed; a desktop coming back always asks"):
          settings = "/home/${owner}/.config/golem/settings.json"
          machine.succeed(asowner % "mkdir -p ~/.config/golem; test -e ~/.config/golem/settings.json || echo {} > ~/.config/golem/settings.json")
          machine.succeed("cp " + settings + " /tmp/settings.keep")
          # A first start (no marker) with the choice off: no lock, and the
          # keys come back at once.
          owner_file(settings, '{\n  "lock_at_start": false\n}')
          machine.succeed("rm -f " + run + "/desktop-started")
          hypr("dispatch 'hl.dsp.submap(\"login\")'")
          assert hypr("submap") == "login"
          in_desktop("lock --login")
          machine.sleep(5)
          machine.fail(lock)
          assert hypr("submap") == "default", hypr("submap")
          # A desktop coming back (the marker is there now) asks anyway.
          in_desktop("lock --login")
          wait_locked()
          unlock()
          # A first start with the choice on asks.
          owner_file(settings, '{"lock_at_start":true}')
          machine.succeed("rm -f " + run + "/desktop-started")
          in_desktop("lock --login")
          wait_locked()
          unlock()
          machine.succeed("cp /tmp/settings.keep " + settings + "; chown ${owner} " + settings)

      with subtest("hypridle started again as the dock does (Controls → Lock screen) still locks when left alone"):
          # The dock's way (launcher gear_pages.rs apply_idle): Golem's config
          # copied with the owner's times, a drop-in running the unit's own
          # command (golem-hypridle) on it, a restart. Here: the lock at 15 s.
          owner_file("/tmp/dock-idle.sh", "\n".join([
              "set -e",
              "mkdir -p ~/.config/golem ~/.config/systemd/user/hypridle.service.d",
              "sed 's/^\\( *\\)timeout=300$/\\1timeout=15/' ~/.config/hypr/hypridle.conf > ~/.config/golem/hypridle.conf",
              "cmd=$(sed -n 's/^ExecStart=//p' \"$(systemctl --user show -p FragmentPath --value hypridle.service)\" | tail -1)",
              "printf '[Service]\\nExecStart=\\nExecStart=%s -c %s\\n' \"$cmd\" ~/.config/golem/hypridle.conf > ~/.config/systemd/user/hypridle.service.d/50-golem-idle.conf",
              "systemctl --user daemon-reload",
              "systemctl --user restart hypridle.service",
          ]))
          machine.succeed(asowner % "bash /tmp/dock-idle.sh")
          print(machine.succeed("cat /home/${owner}/.config/systemd/user/hypridle.service.d/50-golem-idle.conf; grep -n timeout /home/${owner}/.config/golem/hypridle.conf"))
          machine.wait_until_succeeds("pgrep -u ${owner} -a hypridle | grep -q golem/hypridle.conf", timeout=30)
          # Hands off: no key, no pointer, for longer than the 15 s.
          machine.wait_until_succeeds(lock, timeout=60)
          wait_locked()
          unlock()
          machine.succeed(asowner % "rm -rf ~/.config/systemd/user/hypridle.service.d ~/.config/golem/hypridle.conf && systemctl --user daemon-reload && systemctl --user restart hypridle.service")

      with subtest("a desktop that crashes while locked comes back locked, and nothing of the dead one is left"):
          super_l()
          old = machine.succeed(hyprland).split()[0]
          old_sig = machine.succeed(live_sig).strip()
          old_idle = machine.succeed("pgrep -u ${owner} -x hypridle").strip()
          machine.succeed("kill -SEGV " + old)
          machine.wait_until_succeeds(hyprland + " | grep -v -x " + old, timeout=120)
          machine.wait_until_succeeds("s=$(" + live_sig + ") && test \"$s\" != " + old_sig, timeout=120)
          new_sig = machine.succeed(live_sig).strip()
          machine.wait_until_succeeds(lock, timeout=120)
          # The lock screen up is the NEW desktop's.
          p = pid_of_lock()
          rc, _ = machine.execute("tr '\\0' '\\n' < /proc/" + p + "/environ | grep -qx HYPRLAND_INSTANCE_SIGNATURE=" + new_sig)
          if rc != 0:
              print(machine.execute("for q in $(pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'); do echo \"== $q parent $(ps -o ppid= $q)\"; tr '\\0' '\\n' < /proc/$q/environ | grep -E '^(HYPRLAND_INSTANCE_SIGNATURE|WAYLAND_DISPLAY)='; done; pgrep -u ${owner} -af '/bin/lock( |$)'; cat " + run + "/lock.died.log 2>/dev/null | tail -5")[1])
          assert rc == 0, "the lock screen up is not the new desktop's"
          machine.sleep(10)
          # The session still says locked (the USB lock follows it): nothing
          # of the dead desktop cleared it.
          machine.succeed("s=$(loginctl show-user ${owner} -p Display --value) && test \"$(loginctl show-session $s -p LockedHint --value)\" = yes")
          loops = machine.succeed("pgrep -u ${owner} -f '/bin/lock( |$)' | wc -l").strip()
          assert loops == "1", "lock loops running: " + loops
          assert hypr("submap") == "login", hypr("submap")
          # The idle lock and the lock before sleep live on: hypridle is back.
          machine.wait_until_succeeds(asowner % "systemctl --user is-active hypridle.service", timeout=60)
          machine.wait_until_succeeds("test $(pgrep -u ${owner} -x hypridle) != " + old_idle, timeout=60)
          wait_locked()
          unlock()
          machine.wait_until_succeeds("test \"$(runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$(" + live_sig + ") hyprctl submap)\" = default", timeout=10)
          machine.fail("test -e /run/golem/rollback-pending")

      print(machine.succeed("systemctl --failed --no-legend --plain || true"))

      with subtest("caffeine: no timed steps, but hypridle still runs and still holds the sleep for the lock"):
          print(machine.succeed(asowner % "caffeine on"))
          machine.wait_until_succeeds(asowner % "systemctl --user is-active hypridle.service", timeout=30)
          machine.succeed("pgrep -u ${owner} -a hypridle | grep -q hypridle-sleep-only.conf")
          machine.wait_until_succeeds("systemd-inhibit --list --no-legend --no-pager | grep hypridle | grep sleep | grep -q delay", timeout=30)
          # A machine with no idle steps has no ~/.config/hypr/hypridle.conf
          # (the dev box): hypridle 0.1.7 aborted there even with `-c` (a
          # crash loop, found live 2026-11-26). Without the file, it runs.
          machine.succeed(asowner % "mv ~/.config/hypr/hypridle.conf ~/hypridle.conf.away")
          machine.succeed(asowner % "systemctl --user restart hypridle.service")
          machine.sleep(12)
          machine.succeed(asowner % "systemctl --user is-active hypridle.service")
          assert machine.succeed(asowner % "systemctl --user show hypridle.service -p NRestarts --value").strip() == "0", "hypridle restarts with no default file"
          machine.wait_until_succeeds("systemd-inhibit --list --no-legend --no-pager | grep hypridle | grep sleep | grep -q delay", timeout=30)
          machine.succeed(asowner % "mv ~/hypridle.conf.away ~/.config/hypr/hypridle.conf")

      # LAST: the test driver's line into the VM does not come back from a
      # sleep (the VM does: "PM: suspend exit"), so what follows is read off
      # the console, in order, and nothing is asked of the VM after it.
      # Only a real S3 ("deep"): QEMU's system_wakeup brings that back.
      if machine.execute("grep -qw mem /sys/power/state && grep -q deep /sys/power/mem_sleep")[0] == 0:
          with subtest("a sleep under caffeine locks first, and the machine sleeps only once it is locked"):
              machine.succeed("echo deep > /sys/power/mem_sleep")
              machine.succeed("echo LOCK-TEST-SLEEPS-NOW > /dev/kmsg")
              machine.wait_for_console_text("LOCK-TEST-SLEEPS-NOW")
              machine.succeed("systemctl --no-block suspend")
              # In this order, or a wait runs past the line it wants and fails:
              machine.wait_for_console_text("Got PrepareForSleep from dbus with sleep true", timeout=60)
              machine.wait_for_console_text("Wayland session got locked", timeout=60)
              machine.wait_for_console_text("Releasing the sleep inhibitor", timeout=60)
              machine.wait_for_console_text("PM: suspend entry", timeout=60)
              time.sleep(5)
              machine.send_monitor_command("system_wakeup")
              machine.wait_for_console_text("PM: suspend exit", timeout=120)
          # (The end: with no line into the VM, a clean shutdown would wait
          # for ever. Pull the plug.)
          machine.crash()
      else:
          print("this VM cannot sleep deep (S3): the sleep itself is not tried")
    '';
}
