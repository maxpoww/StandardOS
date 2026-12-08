# updates/lockout-reboot-test — TEN WRONG PASSWORDS SURVIVE A RESTART
# (2026-12-04). The manual promises it (Expert → Security: the count "survives
# a restart (/var/lib/faillock)"), and no test had ever restarted in the middle
# of a lockout: a laptop taken and switched off and on again must come back to
# the countdown, not to a fresh field and ten more tries.
#
#   1. at the login's lock screen, ten wrong passwords: the countdown;
#   2. the machine restarted in the middle of it: the login's lock screen is
#      the countdown again (the count is on disk, not in the session);
#   3. the right password opens nothing while it lasts;
#   4. when it ends, the field is back and the password opens.
#
# Run by hand with the lock's tests, on the charger (its timings):
#   nix build .#lockout-reboot-test -L
{ pkgs, modules, specialArgs }:

pkgs.testers.runNixOSTest {
  name = "golem-lockout-reboot";
  node.pkgsReadOnly = false;
  globalTimeout = 1500;
  node.specialArgs = specialArgs;

  nodes.machine = { config, lib, ... }: {
    imports = modules;
    # Long enough to outlast a restart of this VM (60–120 s under load),
    # short enough to wait out here (the real one: ten minutes).
    standard.lockout.seconds = 240;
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
      asowner = "su - ${owner} -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u); %s'"
      live_sig = "for d in /run/user/$(id -u ${owner})/hypr/*/; do p=$(head -1 $d/hyprland.lock 2>/dev/null) && kill -0 $p 2>/dev/null && basename $d; done | tail -1 | grep ."
      countdown = "/etc/profiles/per-user/${owner}/bin/golem-lock-countdown"
      field_up = "pgrep -u ${owner} -f '/bin/hyprlock$|/bin/hyprlock -c .*hyprlock-(plain|fingerprint).conf'"
      countdown_up = "pgrep -u ${owner} -f '/bin/hyprlock -c .*hyprlock-countdown.conf'"

      def hypr(args):
          sig = machine.succeed(live_sig).strip()
          return machine.succeed("runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=" + sig
                                 + " hyprctl " + args).strip()

      def left():
          return int(machine.succeed(asowner % (countdown + " --left")).strip())

      def the_login():
          machine.wait_for_unit("greetd.service")
          machine.wait_until_succeeds(hyprland, timeout=300)
          machine.wait_until_succeeds(socket, timeout=300)
          machine.wait_until_succeeds(live_sig, timeout=120)
          machine.wait_until_succeeds(lock, timeout=120)

      def wrong(n):
          for _ in range(n):
              machine.send_chars("not-the-password\n")
              machine.sleep(4)

      the_login()

      with subtest("at the login's lock screen, ten wrong passwords: the countdown"):
          # (The lock screen takes a moment to listen.)
          machine.sleep(10)
          wrong(10)
          machine.wait_until_succeeds(countdown_up, timeout=60)
          machine.wait_until_fails(field_up, timeout=30)
          n = left()
          print("the countdown says " + str(n) + " s left")
          assert n > 150, n

      with subtest("restarted in the middle of the lockout: the count is kept, the login's lock screen is the countdown"):
          machine.shutdown()
          machine.start()
          the_login()
          machine.wait_until_succeeds(countdown_up, timeout=60)
          machine.fail(field_up)
          n = left()
          print("after the restart, " + str(n) + " s left")
          assert n > 0, n
          assert hypr("locked") == "true"

      with subtest("while it lasts, the right password opens nothing"):
          machine.sleep(8)
          machine.send_chars("${password}\n")
          machine.sleep(6)
          assert hypr("locked") == "true", "the password opened the screen during a lockout kept over a restart"
          machine.succeed(countdown_up)

      with subtest("the lockout over: the field is back and the password opens"):
          machine.wait_until_succeeds(field_up, timeout=left() + 90)
          machine.wait_until_fails(countdown_up, timeout=30)
          opened = False
          for attempt in range(2):
              machine.sleep(8)
              machine.send_chars("${password}\n")
              for _ in range(20):
                  machine.sleep(1)
                  if machine.execute(lock)[0] != 0:
                      opened = True
                      break
              if opened:
                  break
              print("the password did not open it on try " + str(attempt + 1))
          assert opened, "the password did not open the field after the lockout"
          machine.wait_until_succeeds("test \"$(runuser -u ${owner} -- env XDG_RUNTIME_DIR=/run/user/$(id -u ${owner}) HYPRLAND_INSTANCE_SIGNATURE=$(" + live_sig + ") hyprctl locked)\" = false", timeout=30)
    '';
}
