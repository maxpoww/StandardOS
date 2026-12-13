# updates/battery-test — AN EMPTY BATTERY, end to end (2026-11-30: the dev box
# "wouldn't respond": at 2–5 % every wake hibernated it again seconds later,
# with nothing on the lock screen to say why; a held power button lost the
# session). The kernel's test battery (`test_power`) at 4 %, unplugged, and the
# real dock (waverunner battery.rs) and lock screen (home/idle.nix):
#
#   1. the countdown before the hibernate starts (after the dock's boot grace)
#      and its words — "Battery empty — connect the charger", the seconds
#      left — are in the lock screen's folder, counting down;
#   2. the charger ends it at once, words gone; unplugged again, it starts again;
#   3. on the lock screen the words show under the clock (the red symbol):
#      on the curtain, and on the card under its small clock — as big on a
#      card made half its size (Ctrl + −) as on the curtain;
#   4. an UNLOCK during it gives the whole minute again: the hibernate is asked
#      no sooner than a minute after the unlock;
#   5. a hibernate refused (this VM has no swap) is a suspend; a hibernate that
#      never happened is a suspend after the dock's patience (2 min), and the
#      countdown comes again;
#   6. a charger that does not keep up is NO charger (2026-12-04, the dev box: a
#      USB-C hub read online while the battery ran flat): plugged in and still
#      discharging with current flowing out, the countdown comes and the first
#      notice says the charger is not keeping up; plugged in, "Not charging" and
#      the percentage two points down, the same; a battery that charges ends it.
#
# The VM refuses every sleep: nothing in it comes back from a real one (S3) —
# tried 2026-12-01: the kernel resumed ("PM: suspend exit") and no program
# wrote a line after it, not the idle daemon nor the dock, and the driver's
# own line never comes back (lock-test ends at that line too). A wake's fresh
# countdown is the dock's unit tests' (battery.rs) and the real machine's.
#
# Run by hand before a merge that touches the battery's ladder:
#   nix build .#battery-test -L
{ pkgs, modules, specialArgs }:

pkgs.testers.runNixOSTest {
  name = "golem-battery";
  node.pkgsReadOnly = false;
  globalTimeout = 1800;
  node.specialArgs = specialArgs;

  nodes.machine = { config, lib, pkgs, ... }: {
    imports = modules;
    virtualisation.graphics = false;
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci" ];
    virtualisation.forwardPorts = lib.mkForce [ ];
    networking.hostName = lib.mkForce "machine";
    boot.consoleLogLevel = lib.mkForce 7;
    # No sleep at all until the test allows one (a drop-in in /run, step 5).
    systemd.sleep.settings.Sleep = {
      AllowSuspend = "no";
      AllowHibernation = "no";
      AllowSuspendThenHibernate = "no";
      AllowHybridSleep = "no";
    };
  };

  testScript = { nodes, ... }:
    let
      owner = nodes.machine.standard.owner;
      password = nodes.machine.users.users.${owner}.initialPassword;
    in ''
      from datetime import datetime

      hyprland = "pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'"
      socket = "ls /run/user/$(id -u ${owner})/hypr/*/.socket.sock"
      lock = "pgrep -u ${owner} -x 'hyprlock|\\.hyprlock-wrapp'"
      live_sig = "for d in /run/user/$(id -u ${owner})/hypr/*/; do p=$(head -1 $d/hyprland.lock 2>/dev/null) && kill -0 $p 2>/dev/null && basename $d; done | tail -1 | grep ."
      run = "/run/user/$(id -u ${owner})/golem"
      words = run + "/lock/battery"
      dock_log = "/home/${owner}/.local/state/waverunner/daemon.log"
      theme = "/home/${owner}/.local/state/golem/theme/hyprlock.conf"
      grim = "${pkgs.grim}/bin/grim"
      power = "/sys/module/test_power/parameters/"

      def hyprctl(args):
          return ("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$("
                  + live_sig + ") hyprctl " + args)

      def owner_file(path, text):
          # (Whole, in one step: the dock watches its settings and puts a
          # half-written file aside as corrupt — lock-test, 2026-12-01.)
          machine.succeed("cat > " + path + ".new <<'EOF'\n" + text + "\nEOF")
          machine.succeed("chown ${owner}: " + path + ".new && mv -f " + path + ".new " + path)

      def wait_locked():
          machine.wait_until_succeeds(lock, timeout=60)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx true", timeout=60)

      def unlock():
          machine.sleep(4)
          machine.send_chars("${password}\n")
          machine.wait_until_fails(lock, timeout=60)
          machine.wait_until_succeeds(hyprctl("locked") + " | grep -qx false", timeout=30)

      def super_l():
          machine.send_key("meta_l-l")
          wait_locked()

      def dock(pattern):
          """The dock's log lines matching PATTERN."""
          return machine.succeed("grep -a -E \"" + pattern + "\" " + dock_log + " || true").strip().splitlines()

      def wait_dock(pattern, count=1, timeout=120):
          machine.wait_until_succeeds("test $(grep -a -c -E \"" + pattern + "\" " + dock_log + ") -ge " + str(count), timeout=timeout)

      def when(line):
          return datetime.fromisoformat(line.split()[0].replace("Z", "+00:00"))

      def seconds_left():
          text = machine.succeed("cat " + words)
          assert "Battery empty" in text, ("the lock screen's words", text)
          return int(text.split("In ", 1)[1].split(" s", 1)[0])

      def battery(capacity, plugged):
          machine.succeed("echo " + str(capacity) + " > " + power + "battery_capacity")
          machine.succeed("echo " + ("on" if plugged else "off") + " > " + power + "ac_online")
          machine.succeed("echo " + ("charging" if plugged else "discharging") + " > " + power + "battery_status")

      def stage():
          return machine.succeed("grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1").strip()

      def card():
          """A key brings the card (and is typed there: taken back)."""
          machine.send_key("x")
          machine.wait_until_succeeds("test \"$(grep -a -o 'stage: [a-z]*' " + run + "/lock.log | tail -1)\" = 'stage: auth'", timeout=10)
          machine.send_key("backspace")
          machine.sleep(1)

      # Where the battery's words stand under the clock (idle.nix, a 1440×900
      # design): on the curtain in the music's place, on the card under its
      # small clock (px down from the top).
      UNDER = {"rest": (400, 470), "auth": (148, 218)}

      def red_under_clock(where):
          """Red pixels where the lock screen's battery words stand under the clock, the middle."""
          path = "/tmp/shot.ppm"
          machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) WAYLAND_DISPLAY=wayland-1 "
                          + grim + " -t ppm " + path + " && cp " + path + " /tmp/shared/")
          data = (machine.shared_dir / "shot.ppm").read_bytes()
          hdr = data.split(b"\n", 3)
          w, h = map(int, hdr[1].split())
          px = hdr[3]
          F = min(w / 1440.0, h / 900.0)
          n = 0
          top, bottom = UNDER[where]
          for y in range(int(top * F), int(bottom * F)):
              for x in range(w // 2 - int(320 * F), w // 2 + int(320 * F)):
                  i = (y * w + x) * 3
                  # The palette's red, whatever the palette: Standard's was #e05252;
                  # Morandi's (the default since 2026-12-13) is a salmon, #faa689 —
                  # warm: red well above green and blue.
                  n += px[i] > 150 and px[i] - px[i + 1] > 30 and px[i] - px[i + 2] > 60
          return n

      machine.wait_for_unit("greetd.service")
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=120)
      wait_locked()
      unlock()
      # The palette's plain ground behind the lock (no picture, no film).
      owner_file(theme, "$golem_wallpaper = \n$golem_wallpaper_live = \n")
      machine.wait_until_succeeds("test -s " + dock_log, timeout=60)

      with subtest("no battery, no words: under the lock screen's clocks no red"):
          super_l()
          machine.sleep(4)
          machine.fail("test -e " + words)
          quiet = red_under_clock("rest")
          card()
          quiet_card = red_under_clock("auth")
          print("red under the clock, no countdown:", quiet, "(the card's:", quiet_card, ")")
          unlock()

      with subtest("4 %, unplugged: the countdown starts, its words count down"):
          # (Charger and USB off: either counts as plugged in.)
          machine.succeed("modprobe test_power ac_online=off usb_online=off battery_status=discharging battery_capacity=4")
          # The dock's boot grace (3 min from its start) comes first.
          wait_dock("hibernating in 60 s unless plugged in", timeout=480)
          print("\n".join(dock("battery")))
          machine.wait_until_succeeds("test -s " + words, timeout=10)
          a = seconds_left()
          machine.sleep(3)
          b = seconds_left()
          print("the lock's words count down:", a, "then", b)
          assert 0 < b < a <= 60, ("the seconds do not count down", a, b)

      with subtest("the charger ends the countdown at once; unplugged, it starts again"):
          battery(4, True)
          wait_dock("the countdown is off", timeout=20)
          machine.wait_until_fails("test -e " + words, timeout=10)
          assert dock("hibernating to preserve the session") == [], "it hibernated on the charger"
          battery(4, False)
          wait_dock("hibernating in 60 s unless plugged in", count=2, timeout=40)

      with subtest("on the lock screen, the words under the clock (the curtain's, the card's); an unlock gives the whole minute again"):
          # A card made half its size (Ctrl + − on the card; Max's): read as the lock comes up.
          machine.succeed("runuser -u ${owner} -- mkdir -p /home/${owner}/.local/state/golem")
          owner_file("/home/${owner}/.local/state/golem/lock-zoom-card", "0.50")
          super_l()
          # (`lock` clears the folder as it comes up: the next tick writes them again.)
          machine.wait_until_succeeds("test -s " + words, timeout=10)
          machine.sleep(4)
          assert stage() == "stage: rest", stage()
          machine.screenshot("battery-countdown-locked")
          lit = red_under_clock("rest")
          print("red under the clock, counting down:", lit, "(none counting:", quiet, ")")
          assert lit > quiet + 15, ("no battery words under the lock screen's clock", quiet, lit)
          card()
          machine.screenshot("battery-countdown-card")
          lit_card = red_under_clock("auth")
          print("red under the card's clock, counting down:", lit_card, "(none counting:", quiet_card, ")")
          assert lit_card > quiet_card + 15, ("no battery words under the card's clock", quiet_card, lit_card)
          # The card made half its size (as Max keeps his): its words as big.
          assert lit_card > 0.7 * lit, ("the card's words shrank with the card", lit, lit_card)
          machine.sleep(3)
          unlock()
          wait_dock("unlocked during the countdown", timeout=20)
          unlocked = when(dock("unlocked during the countdown")[-1])
          started = when(dock("hibernating in 60 s unless plugged in")[-1])
          wait_dock("hibernating to preserve the session", timeout=120)
          asked = when(dock("hibernating to preserve the session")[-1])
          print("countdown from", started, "unlocked", unlocked, "hibernate asked", asked)
          assert (asked - unlocked).total_seconds() >= 59, ("hibernated too soon after the unlock", unlocked, asked)
          assert (asked - started).total_seconds() >= 65, ("the unlock did not move the countdown", started, asked)
          # This VM has no swap and refuses every sleep: a refused hibernate
          # is a suspend, refused too; the machine stays up, the words go.
          wait_dock("hibernate refused; suspending instead", timeout=20)
          machine.wait_until_fails("test -e " + words, timeout=10)

      with subtest("a hibernate that never happened is a suspend after the dock's patience; then the countdown again"):
          wait_dock("the hibernate did not happen; suspending instead", timeout=200)
          late = when(dock("the hibernate did not happen; suspending instead")[-1])
          print("hibernate asked", asked, "given up for a suspend", late)
          assert (late - asked).total_seconds() >= 119, ("the dock's patience was short", asked, late)
          wait_dock("hibernating in 60 s unless plugged in", count=3, timeout=30)
          machine.wait_until_succeeds("test -s " + words, timeout=10)

      with subtest("a charger that does not keep up is no charger; a battery that charges ends it"):
          def n(pattern):
              return len(dock(pattern))
          # (Plugged in, the dock's line says the charger: "… not keeping up
          # — hibernating in 60 s"; the count takes either line.)
          starts = "hibernating in 60 s"
          offs = "the countdown is off"
          # A charger that charges: the countdown ends.
          k = n(offs)
          battery(4, True)
          wait_dock(offs, count=k + 1, timeout=30)
          machine.wait_until_fails("test -e " + words, timeout=10)
          # The supply still online, the battery discharging with 1.6 A flowing
          # out: the hub of 2026-12-04. (test_power hands battery_current to
          # current_now as it is, and current_now is in µA: 1600000 = 1.6 A —
          # its own default, "1600", read as 1.6 mA and stayed calm.)
          k = n(starts)
          machine.succeed("echo 1600000 > " + power + "battery_current")
          machine.succeed("echo discharging > " + power + "battery_status")
          print(machine.succeed("grep -H . /sys/class/power_supply/test_ac/online /sys/class/power_supply/test_battery/status /sys/class/power_supply/test_battery/current_now"))
          wait_dock("notifying [(]the charger is not keeping up[)]", timeout=60)
          wait_dock(starts, count=k + 1, timeout=60)
          wait_dock("the charger is not keeping up — hibernating in 60 s", timeout=10)
          machine.wait_until_succeeds("test -s " + words, timeout=10)
          # The lock's words say the charger, not "connect the charger".
          machine.wait_until_succeeds("grep -q 'not keeping up' " + words, timeout=10)
          # Charging again: off.
          k = n(offs)
          battery(4, True)
          wait_dock(offs, count=k + 1, timeout=30)
          # "Not charging" with no current at all, the percentage steady: calm;
          # two points down: draining by the fall.
          k = n(starts)
          machine.succeed("echo 0 > " + power + "battery_current")
          machine.succeed("echo 7 > " + power + "battery_capacity")
          machine.succeed("echo not-charging > " + power + "battery_status")
          machine.sleep(15)
          assert n(starts) == k, "7 %, plugged in, not falling: no countdown yet"
          machine.succeed("echo 5 > " + power + "battery_capacity")
          wait_dock(starts, count=k + 1, timeout=60)
          machine.wait_until_succeeds("test -s " + words, timeout=10)
          print("\n".join(dock("battery")[-12:]))
    '';
}
