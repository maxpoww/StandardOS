# updates/boot-test — a version must BOOT, not only build.
#
# The gate (gate.nix) builds every Standard system, but a build proves nothing
# about a kernel that panics, an initrd that cannot find its disk, or a
# desktop that never comes up; and the lab meets a version first only when
# its laptops are on (audit, 2026-10-29). This boots Standard's desktop stage
# (standard-desktop-vm: the composition and desktop every install runs, on a
# QEMU machine) and waits for the owner's desktop to come up and stay up.
# It is a flake check, so the lane runs it before every publish; installs
# never run it.
{ pkgs, modules, specialArgs, name ? "golem-boot" }:

pkgs.testers.runNixOSTest {
  inherit name;
  node.pkgsReadOnly = false;   # Standard's modules set nixpkgs.config and overlays
  node.specialArgs = specialArgs;

  nodes.machine = { lib, ... }: {
    imports = modules;
    # Headless: no window, no GL (hosts/vm.nix adds its GTK display only
    # with graphics). Mesa renders in software, as on a machine without a
    # working GPU driver. Never mkForce qemu.options: qemu-vm puts the
    # kernel, initrd and command line there (it booted nothing, 2026-10-29).
    virtualisation.graphics = false;
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci" ];
    virtualisation.forwardPorts = lib.mkForce [ ];
    networking.hostName = lib.mkForce "machine";   # the test network's name for it
    boot.consoleLogLevel = lib.mkForce 7;           # the test driver reads the console
  };

  testScript = { nodes, ... }:
    let owner = nodes.machine.standard.owner; in ''
      machine.wait_for_unit("multi-user.target")
      machine.wait_for_unit("greetd.service")
      # The owner's desktop, up and still up a while later: a crash loop
      # would roll the machine back, a dead desktop would leave Standard's
      # last-resort screen (desktop/crash-recovery.nix).
      # By its command line: nixpkgs wraps the binary, so the process is
      # named .Hyprland-wrapped. Its IPC socket says it is really serving.
      hyprland = "pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'"
      socket = "ls /run/user/$(id -u ${owner})/hypr/*/.socket.sock"
      machine.wait_until_succeeds(hyprland, timeout=300)
      machine.wait_until_succeeds(socket, timeout=120)
      machine.sleep(30)
      machine.succeed(hyprland)
      machine.succeed(socket)
      machine.fail("test -e /run/golem/rollback-pending")
      print(machine.succeed("systemctl --failed --no-legend --plain || true"))

      # GOLEM'S BACKGROUND JOBS GIVE WAY (base/update-wait.nix), on the system
      # as built: the jobs are in their slice, and whatever runs in that slice
      # has only the processor time nobody else wants — asked of the kernel,
      # not of the configuration.
      for unit in ["golem-autoupdate", "nix-gc", "golem-store-check", "seam-update"]:
          if machine.execute(f"systemctl cat {unit}.service >/dev/null 2>&1")[0] == 0:
              where = machine.succeed(f"systemctl show -p Slice --value {unit}.service").strip()
              assert where == "golem.slice", f"{unit} runs in {where}"
      # The rebuild lock is root's alone (base/update-wait.nix).
      assert machine.succeed("stat -c '%a %U' /run/golem-rebuild.lock").strip() == "600 root"
      machine.fail("runuser -u ${owner} -- sh -c 'exec 9< /run/golem-rebuild.lock'")
      machine.succeed("systemd-run --quiet --unit=golem-slice-probe --slice=golem.slice sleep 30")
      assert machine.succeed("cat /sys/fs/cgroup/golem.slice/cpu.idle").strip() == "1", "golem.slice is not on idle time"
      machine.succeed("systemctl stop golem-slice-probe.service")
    '';
}
