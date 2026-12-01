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
#   3. on the lock screen the words show at its foot (the red symbol);
#   4. an UNLOCK during it gives the whole minute again: the hibernate is asked
#      no sooner than a minute after the unlock;
#   5. a hibernate refused (this VM has no swap) is a suspend; a hibernate that
#      never happened is a suspend after the dock's patience — the VM sleeps
#      (S3), wakes, and the countdown starts afresh on the lock screen.
#
# The VM refuses every sleep until (5), so the dock's own sleeps cannot take
# the test driver's line away early. After the sleep the driver has no line
# into the VM: the dock's battery lines are copied to the console, read there.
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
      import time
      from datetime import datetime

      hyprland = "pgrep -u ${owner} -f '/bin/Hyprland( |$)'"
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
          machine.succeed("cat > " + path + " <<'EOF'\n" + text + "\nEOF")
          machine.succeed("chown ${owner}: " + path)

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

      def red_at_foot():
          """Red pixels where the lock screen's battery words stand: its foot, the middle."""
          path = "/tmp/shot.ppm"
          machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) WAYLAND_DISPLAY=wayland-1 "
                          + grim + " -t ppm " + path + " && cp " + path + " /tmp/shared/")
          data = (machine.shared_dir / "shot.ppm").read_bytes()
          hdr = data.split(b"\n", 3)
          w, h = map(int, hdr[1].split())
          px = hdr[3]
          F = min(w / 1440.0, h / 900.0)
          n = 0
          for y in range(h - int(190 * F), h - int(95 * F)):
              for x in range(w // 2 - int(320 * F), w // 2 + int(320 * F)):
                  i = (y * w + x) * 3
                  n += px[i] > 150 and px[i + 1] < 120 and px[i + 2] < 120
          return n

      machine.wait_for_unit("greetd.service")
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=120)
      wait_locked()
      unlock()
      # The palette's plain ground behind the lock (no picture, no film).
      owner_file(theme, "$golem_wallpaper = \n$golem_wallpaper_live = \n")
      machine.wait_until_succeeds("test -s " + dock_log, timeout=60)

      with subtest("no battery, no words: the lock screen's foot holds no red"):
          super_l()
          machine.sleep(4)
          machine.fail("test -e " + words)
          quiet = red_at_foot()
          print("red at the lock's foot, no countdown:", quiet)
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

      with subtest("on the lock screen, the words at its foot; an unlock gives the whole minute again"):
          super_l()
          # (`lock` clears the folder as it comes up: the next tick writes them again.)
          machine.wait_until_succeeds("test -s " + words, timeout=10)
          machine.sleep(4)
          machine.screenshot("battery-countdown-locked")
          lit = red_at_foot()
          print("red at the lock's foot, counting down:", lit, "(none counting:", quiet, ")")
          assert lit > quiet + 15, ("no battery words on the lock screen", quiet, lit)
          machine.sleep(6)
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

      # LAST: a sleep. The test driver's line into the VM does not come back
      # from it: the dock's battery lines go to the console, read there.
      if machine.execute("grep -qw mem /sys/power/state && grep -q deep /sys/power/mem_sleep")[0] == 0:
          with subtest("a hibernate that never happened is a suspend; woken, the countdown starts afresh"):
              machine.succeed("echo deep > /sys/power/mem_sleep")
              machine.succeed("mkdir -p /run/systemd/sleep.conf.d && printf '[Sleep]\\nAllowSuspend=yes\\n' > /run/systemd/sleep.conf.d/battery-test.conf")
              machine.succeed("systemd-run --unit dock-to-console ${pkgs.bash}/bin/bash -c '"
                              + "${pkgs.coreutils}/bin/tail -n0 -F " + dock_log + " | ${pkgs.gnugrep}/bin/grep --line-buffered battery: "
                              + "| while IFS= read -r l; do printf \"DOCK %s\\n\" \"$l\" > /dev/kmsg; done'")
              machine.succeed("echo BATTERY-TEST-SLEEPS-NEXT > /dev/kmsg")
              machine.wait_for_console_text("BATTERY-TEST-SLEEPS-NEXT")
              # The dock's patience (120 s after the hibernate was asked).
              machine.wait_for_console_text("the hibernate did not happen; suspending instead", timeout=200)
              machine.wait_for_console_text("PM: suspend entry", timeout=60)
              time.sleep(30)
              machine.send_monitor_command("system_wakeup")
              machine.wait_for_console_text("PM: suspend exit", timeout=120)
              machine.wait_for_console_text("battery: woke at 4%", timeout=60)
              machine.wait_for_console_text("hibernating in 60 s unless plugged in", timeout=60)
              time.sleep(8)
              machine.screenshot("battery-countdown-after-wake")
          machine.crash()
      else:
          print("this VM cannot sleep deep (S3): the wake is not tried")
    '';
}
