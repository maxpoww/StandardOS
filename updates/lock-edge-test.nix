# updates/lock-edge-test — THE LOCK SCREEN'S LOOK at its edges (2026-11-28,
# Max: "nail it down, debug the whole thing"): what the moving background,
# the curtain and the card do where the lock test does not go.
#
#   1. screens of other sizes (a turned one, a big one), plugged in and taken
#      out WHILE locked: each its own player and its own clock; the player of
#      a screen taken out goes with it; nothing is left after the unlock;
#   2. the player killed while locked (the out-of-memory killer, the graphics
#      chip after a sleep): the lock stays, opens, and the film moves again;
#   3. a lock screen killed while it comes up leaves no player behind;
#   4. a lock screen of still things rests: it draws nothing while nothing
#      changes (a laptop's battery);
#   5. the curtain: Space only wakes it (a space before the password would
#      make it wrong), a click brings the card, a click off the card brings
#      the curtain back (what was typed cleared, as Escape), one on it not;
#   6. the lock's sizes: Ctrl + / Ctrl − / Ctrl 0 size what shows — the
#      curtain or the card, each its own, half to a fifth more —
#      never typed, the film playing on, kept for the next lock; a kept size
#      not made by the lock is only ever one of its steps; the card's words
#      all still there after its size changed fast;
#   7. the banner: the system's strip and the dock's strip of readings, drawn
#      by the dock while locked (the network, the battery and its figure,
#      Bluetooth only while connected), gone with the lock.
#
# Run by hand before a merge that touches the lock screen's look:
#   nix build .#lock-edge-test -L
{ pkgs, modules, specialArgs }:

pkgs.testers.runNixOSTest {
  name = "golem-lock-edge";
  node.pkgsReadOnly = false;
  globalTimeout = 1500;
  node.specialArgs = specialArgs;

  nodes.machine = { config, lib, pkgs, ... }: {
    imports = modules;
    home-manager.users.${config.standard.owner} = {
      standard.home.hyprlandExtra = "hl.config({ debug = { disable_logs = false } })";
    };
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
      import os, time

      hyprland = "pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'"
      socket = "ls /run/user/$(id -u ${owner})/hypr/*/.socket.sock"
      lock = "pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'"
      live_sig = "for d in /run/user/$(id -u ${owner})/hypr/*/; do p=$(head -1 $d/hyprland.lock 2>/dev/null) && kill -0 $p 2>/dev/null && basename $d; done | tail -1 | grep ."
      run = "/run/user/$(id -u ${owner})/golem"
      lock_log = run + "/lock.log"
      theme = "/home/${owner}/.local/state/golem/theme/hyprlock.conf"
      ff = "${pkgs.ffmpeg-headless}/bin/ffmpeg"
      grim = "${pkgs.grim}/bin/grim"

      def hyprctl(args):
          return ("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$("
                  + live_sig + ") hyprctl " + args)

      def hypr(args):
          return machine.succeed(hyprctl(args)).strip()

      def owner_file(path, text):
          # (Whole, in one step: the dock watches its settings and puts a
          # half-written file aside as corrupt — lock-test, 2026-12-01.)
          machine.succeed("cat > " + path + ".new <<'EOF'\n" + text + "\nEOF")
          machine.succeed("chown ${owner}: " + path + ".new && mv -f " + path + ".new " + path)

      def wait_locked():
          machine.wait_until_succeeds(lock, timeout=60)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx true", timeout=60)

      def pid_of_lock():
          return machine.succeed(lock).split()[0]

      def unlock():
          machine.sleep(4)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=60)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)

      def super_l():
          machine.send_key("meta_l-l")
          wait_locked()

      def players():
          return machine.execute("pgrep -u ${owner} -x ffmpeg")[1].split()

      def zombies():
          """A dead player not reaped: a zombie the lock screen (its parent) left. (Given a moment:
          a player killed is reaped by the lock's reader as it notices.)"""
          ask = "for l in $(pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'); do ps -o stat=,pid=,comm= --ppid $l | grep '^Z' || true; done"
          for _ in range(10):
              left = machine.succeed(ask).strip()
              if left == "":
                  return ""
              time.sleep(0.5)
          return left

      def logged(pattern):
          return machine.succeed("grep -a -c -E \"" + pattern + "\" " + lock_log + " || true").strip()

      def shot(output):
          """The lock screen on OUTPUT, through the compositor (grim): (w, h, rgb bytes)."""
          path = "/tmp/shot-" + output + ".ppm"
          machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) WAYLAND_DISPLAY=wayland-1 "
                          + grim + " -t ppm -o " + output + " " + path)
          machine.succeed("cp " + path + " /tmp/shared/")
          data = (machine.shared_dir / os.path.basename(path)).read_bytes()
          hdr = data.split(b"\n", 3)
          w, h = map(int, hdr[1].split())
          return w, h, hdr[3]

      def clock_lit(output):
          """Bright pixels where the curtain's clock stands (drawn for 1440×900, at the screen's share)."""
          w, h, px = shot(output)
          F = min(w / 1440.0, h / 900.0)
          lit = 0
          for y in range(int(240 * F), int(390 * F)):
              for x in range(max(0, w // 2 - int(170 * F)), min(w, w // 2 + int(170 * F))):
                  i = (y * w + x) * 3
                  lit += px[i] > 170 and px[i + 1] > 170 and px[i + 2] > 170
          return lit, w, h

      def left_colour(output):
          w, h, px = shot(output)
          i = ((h // 2) * w + w // 12) * 3
          r, b = px[i], px[i + 2]
          return "red" if r > 150 and b < 90 else "blue" if b > 150 and r < 90 else "other"

      def moving(output):
          seen = set()
          for _ in range(12):
              seen.add(left_colour(output))
              time.sleep(0.2)
          return seen

      machine.wait_for_unit("greetd.service")
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=120)
      # The login's lock screen (the first screen): opened.
      wait_locked()
      unlock()

      # Red then blue, 0.4 s each, round and round: a film.
      machine.succeed(ff + " -loglevel error -f lavfi -i color=c=red:s=64x64:d=0.4:r=25 -f lavfi -i color=c=blue:s=64x64:d=0.4:r=25 -filter_complex '[0][1]concat=n=2:v=1' -c:v mpeg4 /home/${owner}/anim.mp4 && chown ${owner} /home/${owner}/anim.mp4")
      owner_file(theme, "$golem_wallpaper_live = /home/${owner}/anim.mp4\n")
      first = machine.succeed(hyprctl("monitors") + " | grep -m1 -o '^Monitor [^ ]*' | cut -d' ' -f2").strip()
      print("the first screen:", first)

      with subtest("screens of other sizes, plugged in and taken out while locked: each its own player and clock; nothing left after"):
          # A big one before the lock.
          hypr("output create headless BIG")
          hypr("eval 'hl.monitor({ output = \"BIG\", mode = \"2560x1440\", position = \"auto\", scale = 1 })'")
          machine.wait_until_succeeds(hyprctl("monitors") + " | grep -q 'BIG'", timeout=10)
          super_l()
          machine.sleep(3)
          print(machine.succeed("grep -a -E 'background video|design_height' " + lock_log))
          assert logged("started early for") == "2", "not every screen's player was started before the lock"
          # This VM's graphics chip decodes no film: each early player fell
          # back to software BEFORE the lock showed (its first frame: the
          # first "design_height" line) — found by the reader after, the lock
          # stood still while software began. (Whether every first frame was
          # out by the lock's 500 ms wait depends on the machine's load.)
          before = machine.succeed("sed -n '1,/design_height/p' " + lock_log + " | grep -a -c 'could not play' || true").strip()
          assert before == "2", ("the early players did not fall back before the lock showed", before)
          print("first frames on the lock's first:", logged("on the lock's first"), "of 2")
          assert logged("design_height 900: 2560x1440 draws at 1.6") == "1", "the big screen is not drawn at its share"
          assert len(players()) == 2, ("one player a screen", players())
          print("the first screen's film:", moving(first), "the big one's:", moving("BIG"))
          assert {"red", "blue"} <= moving("BIG"), "the big screen's film does not move"
          lit, w, h = clock_lit("BIG")
          print("the big screen's clock:", lit, "lit at", w, "x", h)
          assert lit > 300, "no clock on the big screen"
          # A turned one (taller than wide), plugged in while locked.
          lp = pid_of_lock()
          hypr("eval 'hl.monitor({ output = \"TALL\", mode = \"800x1280\", position = \"auto\", scale = 1 })'")
          hypr("output create headless TALL")
          try:
              machine.wait_until_succeeds("grep -a -q 'background video: playing .* on TALL' " + lock_log, timeout=20)
              machine.wait_until_succeeds("grep -a -q 'design_height 900: 800x1280' " + lock_log, timeout=20)
          finally:
              print(machine.succeed("grep -a -E 'design_height|background video|changed|onLock|configure|output' " + lock_log + " | tail -30"))
              print(hypr("monitors"))
          machine.sleep(3)
          assert len(players()) == 3, ("one player a screen", players())
          assert {"red", "blue"} <= moving("TALL"), "the screen plugged in while locked has no moving film"
          # The clock is a label hyprlock draws by itself, some frames after
          # the film already moves: on a loaded machine the fixed 3 s above
          # were once not enough (2026-12-23, seven VM tests at a time: 0 lit,
          # and 1541 on the same commit alone). Wait for it, up to 20 s; what
          # is asked of it stays the same.
          lit, w, h = clock_lit("TALL")
          waited = 0
          while lit <= 60 and waited < 20:
              machine.sleep(1)
              waited += 1
              lit, w, h = clock_lit("TALL")
          print("the turned screen's clock:", lit, "lit at", w, "x", h, "after", waited, "more seconds")
          assert lit > 60, "no clock on the turned screen"
          # Taken out while locked: its player goes, the lock stays.
          hypr("output remove TALL")
          machine.wait_until_succeeds("test $(pgrep -u ${owner} -x ffmpeg | wc -l) -eq 2", timeout=10)
          assert pid_of_lock() == lp, "the lock screen did not stay"
          assert (left := zombies()) == "", ("a dead player was left", left)
          assert {"red", "blue"} <= moving("BIG"), "the big screen's film stopped when another screen went"
          # A screen's resolution changed while locked (docked, or set
          # again): the lock is laid out again at its new share, its film
          # with it, one player still.
          hypr("eval 'hl.monitor({ output = \"BIG\", mode = \"1920x1200\", position = \"auto\", scale = 1 })'")
          try:
              machine.wait_until_succeeds("grep -a -q 'design_height 900: 1920x1200 draws at 1.333' " + lock_log, timeout=20)
          finally:
              print(machine.succeed("grep -a -E 'design_height|background video|changed' " + lock_log + " | tail -8"))
          machine.sleep(3)
          assert len(players()) == 2, ("one player a screen after the change", players())
          assert {"red", "blue"} <= moving("BIG"), "the film does not move after the screen's change"
          lit, w, h = clock_lit("BIG")
          print("the changed screen's clock:", lit, "lit at", w, "x", h)
          assert (w, h) == (1920, 1200) and lit > 200, "no clock on the changed screen"
          assert pid_of_lock() == lp, "the lock screen did not stay"
          assert (left := zombies()) == "", ("a dead player was left", left)
          unlock()
          machine.wait_until_succeeds("test -z \"$(pgrep -u ${owner} -x ffmpeg)\"", timeout=10)
          hypr("output remove BIG")
          assert (left := zombies()) == "", ("a dead player was left", left)

      with subtest("the player killed while locked: the lock stays, opens, and the film moves again"):
          super_l()
          machine.sleep(3)
          lp = pid_of_lock()
          before = players()
          assert len(before) == 1, before
          machine.succeed("kill -KILL " + before[0])
          machine.sleep(4)
          print(machine.succeed("grep -a 'background video' " + lock_log + " | tail -4"))
          assert pid_of_lock() == lp, "the lock screen went with its player"
          assert (left := zombies()) == "", ("a dead player was left", left)
          after = players()
          assert len(after) == 1 and after != before, ("the film did not come back", before, after)
          assert {"red", "blue"} <= moving(first), "the film does not move after its player died"
          unlock()
          machine.wait_until_succeeds("test -z \"$(pgrep -u ${owner} -x ffmpeg)\"", timeout=10)

      with subtest("a lock screen killed while it comes up leaves no player behind"):
          machine.succeed(": > " + lock_log)
          machine.send_key("meta_l-l")
          machine.wait_until_succeeds("grep -a -q 'started early' " + lock_log, timeout=30)
          dying = pid_of_lock()
          machine.succeed("kill -KILL " + dying)
          # The lock script starts it again: one lock screen, one player.
          machine.wait_until_succeeds(lock + " | grep -v -x " + dying, timeout=30)
          wait_locked()
          machine.sleep(3)
          assert len(players()) == 1, ("the killed lock screen's player stayed", players())
          unlock()
          machine.wait_until_succeeds("test -z \"$(pgrep -u ${owner} -x ffmpeg)\"", timeout=10)
          assert (left := zombies()) == "", ("a dead player was left", left)

      with subtest("the curtain: Space only wakes it, and the password typed after opens it; a click brings the card, a click off the card the curtain"):
          def stage():
              return machine.succeed("grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1").strip()
          super_l()
          machine.sleep(3)
          assert stage() == "stage: rest", stage()
          machine.send_key("spc")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1)\" = 'stage: auth'", timeout=10)
          machine.sleep(1)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=30)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)
          def cursor_to(x, y):
              # (A dispatcher: the compositor warps it and tells the lock
              # screen as a motion.)
              said = machine.succeed(hyprctl("dispatch 'hl.dsp.cursor.move({ x = %d, y = %d })'" % (x, y))).strip()
              pos = machine.succeed(hyprctl("cursorpos")).strip().replace(" ", "")
              assert pos == "%d,%d" % (x, y), ("the pointer could not be put there", pos, said)
          def click():
              machine.send_monitor_command("mouse_button 1")
              machine.send_monitor_command("mouse_button 0")
          def wait_stage(want):
              machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1)\" = 'stage: " + want + "'", timeout=10)
          # A click (a touch is one too) on the curtain, away from its buttons.
          super_l()
          machine.sleep(3)
          assert stage() == "stage: rest", stage()
          cursor_to(80, 400)
          click()
          wait_stage("auth")
          # On the card: a click away from it (the left of the screen) brings
          # the curtain back; one on it (its middle) does not.
          machine.sleep(1)
          click()
          wait_stage("rest")
          machine.succeed("grep -a -q 'stage: a click away from the card' " + lock_log)
          machine.send_key("x")
          wait_stage("auth")
          cursor_to(640, 400)
          click()
          machine.sleep(1)
          assert stage() == "stage: auth", ("a click on the card left it", stage())
          # What was typed goes with a click away (the x): the password typed
          # after it alone opens the lock.
          cursor_to(80, 400)
          click()
          wait_stage("rest")
          machine.sleep(1)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=30)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)

      with subtest("the lock's sizes: Ctrl + / Ctrl − size what shows, the curtain or the card, each its own; never typed, the film playing on; kept; Ctrl 0 its own"):
          zoomfile = "/home/${owner}/.local/state/golem/lock-zoom"
          cardfile = "/home/${owner}/.local/state/golem/lock-zoom-card"
          machine.succeed("rm -f " + zoomfile + " " + cardfile)
          owner_file(theme, "$golem_wallpaper_live = /home/${owner}/anim.mp4\n")
          def stage_is(want):
              machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1)\" = 'stage: " + want + "'", timeout=10)
          def lit_words():
              # Bright pixels of the curtain's words (the top two thirds, the
              # middle third across): bigger words, more of them.
              w, h, px = shot(first)
              n = 0
              for y in range(0, 2 * h // 3, 2):
                  for x in range(w // 3, 2 * w // 3, 2):
                      i = (y * w + x) * 3
                      n += px[i] > 200 and px[i + 1] > 200 and px[i + 2] > 200
              return n
          def name_lit():
              # The card's name: the screen's middle, 28 of the design above it
              # (at the card's size).
              w, h, px = shot(first)
              F = min(w / 1440.0, h / 900.0) * card_zoom[0]
              cy = h // 2 - int(28 * F)
              n = 0
              for y in range(cy - int(14 * F), cy + int(14 * F)):
                  for x in range(w // 2 - int(80 * F), w // 2 + int(80 * F)):
                      i = (y * w + x) * 3
                      n += px[i] > 170 and px[i + 1] > 170 and px[i + 2] > 170
              return n
          card_zoom = [1.0]
          # The curtain a step bigger: its words grow, the film plays on, the
          # card's size untouched.
          super_l()
          machine.sleep(6)
          plays = logged("background video: playing")
          player = players()
          before = lit_words()
          machine.send_key("ctrl-equal")
          machine.wait_until_succeeds("grep -a -q 'zoom: curtain 1.10' " + lock_log, timeout=10)
          machine.wait_until_succeeds("grep -a -q 'draws at 0.889 (curtain 1.10, card 1.00)' " + lock_log, timeout=10)
          machine.sleep(6)
          bigger = lit_words()
          print("the curtain's words, bright pixels: as designed", before, "a step bigger", bigger)
          assert bigger > before * 1.1, ("the curtain did not grow", before, bigger)
          assert logged("background video: playing") == plays and players() == player, "the film was started again"
          assert machine.succeed("cat " + zoomfile).strip() == "1.10"
          machine.fail("test -e " + cardfile)
          machine.send_key("ctrl-minus")
          machine.send_key("ctrl-minus")
          machine.wait_until_succeeds("grep -a -q 'zoom: curtain 0.90' " + lock_log, timeout=10)
          # The card its own: to 1.2 at most, the curtain's kept.
          machine.send_key("x")
          stage_is("auth")
          machine.send_key("backspace")
          for _ in range(3):
              machine.send_key("ctrl-equal")
              time.sleep(0.5)
          machine.wait_until_succeeds("grep -a -q 'zoom: card 1.20' " + lock_log, timeout=10)
          assert logged("zoom: card 1.30") == "0", "the card grew past its biggest"
          assert machine.succeed("cat " + cardfile).strip() == "1.20"
          assert machine.succeed("cat " + zoomfile).strip() == "0.90", "the card's size moved the curtain's"
          assert logged("background video: playing") == plays and players() == player, "the film was started again"
          # Never typed: the password alone opens it.
          unlock()
          # Both kept for the next lock; Ctrl 0 the one that shows.
          super_l()
          machine.wait_until_succeeds("grep -a -q 'draws at 0.889 (curtain 0.90, card 1.20)' " + lock_log, timeout=20)
          machine.send_key("ctrl-0")
          machine.wait_until_succeeds("grep -a -q 'zoom: curtain 1.00' " + lock_log, timeout=10)
          assert machine.succeed("cat " + cardfile).strip() == "1.20"
          machine.send_key("spc")
          stage_is("auth")
          machine.send_key("ctrl-0")
          machine.wait_until_succeeds("grep -a -q 'zoom: card 1.00' " + lock_log, timeout=10)
          assert machine.succeed("cat " + cardfile).strip() == "1.00"
          # The card at its smallest (half): its field still opens it.
          for _ in range(6):
              machine.send_key("ctrl-minus")
              time.sleep(0.4)
          machine.wait_until_succeeds("grep -a -q 'zoom: card 0.50' " + lock_log, timeout=10)
          assert logged("zoom: card 0.40") == "0", "the card went smaller than half"
          unlock()
          machine.succeed("rm -f " + cardfile)
          # Sizes changed fast with the card up (the MacBook, 2026-11-29: its
          # name stood empty for good after that): every word of the card
          # still there after.
          super_l()
          machine.sleep(3)
          machine.send_key("spc")
          stage_is("auth")
          machine.sleep(4)
          named = name_lit()
          for k in ["ctrl-equal", "ctrl-equal", "ctrl-minus", "ctrl-equal", "ctrl-minus", "ctrl-minus", "ctrl-minus", "ctrl-equal", "ctrl-0", "ctrl-equal", "ctrl-minus", "ctrl-minus", "ctrl-0"]:
              machine.send_key(k)
              time.sleep(0.2)
          machine.sleep(3)
          # (A slow machine can pass the card's 10 s of rest before the
          # picture: then the curtain is up — Space only brings the card back.)
          if machine.succeed("grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1").strip() != "stage: auth":
              machine.send_key("spc")
              stage_is("auth")
              machine.sleep(3)
          again = name_lit()
          print("the card's name, bright pixels: before", named, "after the sizes", again)
          assert named > 20 and again > named * 0.6, ("a word of the card went missing", named, again)
          unlock()
          # Sizes not made by the lock: only ever one of its steps.
          owner_file(zoomfile, "1.6")
          owner_file(cardfile, "1.6")
          super_l()
          machine.wait_until_succeeds("grep -a -q '(curtain 1.20, card 1.20)' " + lock_log, timeout=20)
          unlock()
          owner_file(zoomfile, "x; rm -rf ~")
          owner_file(cardfile, "-3")
          super_l()
          machine.wait_until_succeeds("grep -a -q 'design_height 900: 1280x800 draws at 0.889$' " + lock_log, timeout=20)
          assert "curtain" not in machine.succeed("grep -a design_height " + lock_log), "a broken size file was taken"
          unlock()
          machine.succeed("rm -f " + zoomfile + " " + cardfile)

      with subtest("the banner: the system's strip and, drawn by the dock, its strip of readings — the network, the battery and its figure; Bluetooth only while connected"):
          # (A battery for the VM: the kernel's test one, 50 %, discharging;
          # the palette's plain ground behind, so the bell's colour is its own.)
          machine.succeed("modprobe test_power")
          owner_file(theme, "$golem_wallpaper = \n$golem_wallpaper_live = \n")
          super_l()
          machine.wait_until_succeeds("grep -q '50%' " + run + "/lock/status", timeout=20)
          status = machine.succeed("cat " + run + "/lock/status")
          assert "\U000F0200" in status and " 50%" in status, ("the feeder's readings", status)
          assert "\U000F00B1" not in status, "Bluetooth with nothing connected"
          # The dock draws the strip (its own renderer) into the lock's folder.
          machine.wait_until_succeeds("test -s " + run + "/lock/pills.png", timeout=40)
          print(machine.succeed("file " + run + "/lock/pills.png || true"))
          machine.sleep(4)
          machine.screenshot("banner-dock")
          w, h, px = shot(first)
          def mean(x0, x1, y0, y1):
              v = [px[(y * w + x) * 3 + c] for y in range(y0, y1) for x in range(x0, x1) for c in range(3)]
              return sum(v) / len(v)
          strip, bare = mean(8, 20, 6, 18), mean(500, 512, 6, 18)
          print("the banner, the dock's strip against the bare strip:", strip, bare)
          assert strip > bare + 4, ("the dock's strip is not on the lock screen", strip, bare)
          # On its other side, the bar's bell: its pill, in the accent once a
          # notification came unread.
          machine.wait_until_succeeds("test -s " + run + "/lock/bell.png", timeout=20)
          def bell():
              w, h, px = shot(first)
              v = [(px[(y * w + x) * 3], px[(y * w + x) * 3 + 1], px[(y * w + x) * 3 + 2]) for y in range(8, 22) for x in range(w - 22, w - 10)]
              return [sum(c[i] for c in v) / len(v) for i in range(3)]
          quiet = bell()
          print("the bell, quiet (r, g, b):", quiet)
          assert sum(quiet) / 3 > bare + 4, ("no bell on the lock screen", quiet, bare)
          before = machine.succeed("stat -c %Y " + run + "/lock/bell.png").strip()
          machine.succeed("su - ${owner} -c 'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus ${pkgs.libnotify}/bin/notify-send Mail \"A letter\"'")
          machine.wait_until_succeeds("test $(stat -c %Y " + run + "/lock/bell.png) != " + before, timeout=20)
          machine.sleep(3)
          lit = bell()
          print("the bell, a notification unread (r, g, b):", lit)
          # (Its "amber" is the palette's accent — this VM's a grey: the pill
          # takes it on, lighter here, the accent's hue on a coloured one.)
          assert sum(abs(a - b) for a, b in zip(lit, quiet)) > 20, ("the bell did not take the accent", quiet, lit)
          unlock()
          machine.wait_until_fails("test -e " + run + "/lock/pills.png", timeout=10)
          machine.fail("test -e " + run + "/lock/bell.png")
          machine.succeed("rmmod test_power")

      with subtest("a lock screen of still things rests: it draws nothing while nothing changes"):
          machine.succeed("echo iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR42mN4JidHEmIY1TCqYfhqAAD1FCIQPrrBgQAAAABJRU5ErkJggg== | base64 -d > /home/${owner}/wall.png && chown ${owner} /home/${owner}/wall.png")
          owner_file(theme, "$golem_wallpaper = /home/${owner}/wall.png\n")
          def clear_of_the_minute(need):
              # (The clock's minute changing draws two frames and makes its
              # words' shadows again — seconds of work in this VM's software
              # drawing: the window measured stays clear of it.)
              s = int(machine.succeed("date +%S").strip())
              if not 3 <= s <= 57 - need:
                  machine.sleep((63 - s) % 60)
          def busy(seconds):
              lp = pid_of_lock()
              t = lambda: sum(map(int, machine.succeed("cut -d' ' -f14,15 /proc/" + lp + "/stat").split()))
              a = t()
              time.sleep(seconds)
              return (t() - a) / seconds  # ticks (1/100 s) a second
          super_l()
          # (Its pictures in, the hidden card made ahead — told in its log —:
          # then nothing more. A slow machine takes longer to get there.)
          machine.wait_until_succeeds("grep -a -q 'warm: the hidden parts made ahead' " + lock_log, timeout=90)
          print(machine.succeed("grep -a 'warm: the hidden parts made ahead' " + lock_log))
          machine.sleep(3)
          clear_of_the_minute(20)
          rest = busy(20)
          clear_of_the_minute(9)
          machine.send_key("x")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + lock_log + " | tail -1)\" = 'stage: auth'", timeout=10)
          machine.sleep(3)
          card = busy(5)
          print("the lock's work, in hundredths of a second a second: the curtain", rest, "the card", card)
          if rest >= 2 or card >= 3:
              lp = pid_of_lock()
              print(machine.succeed("(grep -a -E 'pace|stage|background|ERR|WARN|gathered' " + lock_log + " | tail -40; top -b -n1 -H -p " + lp + " | head -20) 2>&1 || true"))
          assert rest < 2, ("the curtain keeps drawing", rest)
          assert card < 3, ("the card keeps drawing", card)
          machine.send_key("backspace")
          unlock()
    '';
}
