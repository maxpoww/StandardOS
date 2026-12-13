# test/apply-vm — THE ONE DOOR, RUN FOR REAL: waverunner-apply (../apps.nix)
# as root on a machine with a real owner, exactly the script an installed
# Standard runs, with ONE thing replaced: the rebuild (a stand-in that writes
# down what it was asked and the folder it was given, and answers with
# /run/stub-rc). The owner's two lists — apps and modules — good lines,
# hostile ones, a build that fails, a list cut off, a link planted where a
# list should be, a change while it builds, and the diary's lines.
#
#   nix build .#checks.x86_64-linux.machine-apply-vm
{ pkgs, machine }:

let
  desktop = (machine ../fixtures/thinkpad).system.extendModules {
    modules = [ ({ lib, pkgs, ... }: {
      standard.rebuild = lib.mkForce (pkgs.writeShellScriptBin "golem-rebuild" ''
        log=/var/lib/golem-test; mkdir -p "$log"
        echo "$*" >> "$log/calls"
        flake=""; prev=""
        for a in "$@"; do [ "$prev" = --flake ] && flake=$a; prev=$a; done
        d=''${flake#path:}; d=''${d%%#*}
        rm -rf "$log/try"; cp -a "$d" "$log/try"
        if [ -e /run/stub-sleep ]; then sleep "$(cat /run/stub-sleep)"; fi
        exit "$(cat /run/stub-rc 2>/dev/null || echo 0)"
      '');
    }) ];
  };
  apply = desktop.config.standard.machine.applyCommand;
  mark = "# --- Modules switched on in the dock (written by waverunner-apply: the lines below are replaced) ---";
in
pkgs.testers.runNixOSTest {
  name = "golem-apply";

  nodes.machine = { pkgs, lib, ... }: {
    # The fixture's owner, for real: the helper reads and writes AS them.
    users.users.ana = { isNormalUser = true; uid = 1000; home = "/home/ana"; };
    # The diary's folder as an installed machine has it (base/diary.nix).
    systemd.tmpfiles.rules = builtins.filter (lib.hasInfix "golem-diary") desktop.config.systemd.tmpfiles.rules;
    environment.systemPackages = [ apply pkgs.jq ];
    # The watch, as apps.nix has it: either list changing starts a run.
    systemd.services.waverunner-apply = {
      restartIfChanged = false;
      startLimitIntervalSec = 0;
      serviceConfig = { Type = "oneshot"; ExecStart = "${apply}/bin/waverunner-apply"; };
    };
    systemd.paths.waverunner-apply = {
      wantedBy = [ "multi-user.target" ];
      unitConfig.StartLimitIntervalSec = 0;
      pathConfig = {
        PathChanged = [ "/home/ana/.config/waverunner/packages.list" "/home/ana/.config/waverunner/modules.list" ];
        Unit = "waverunner-apply.service";
      };
    };
  };

  testScript = ''
    import json

    L = "/home/ana/.config/waverunner"
    M = "/etc/nixos/machine"
    MARK = "${mark}"

    def put(name, text):
        # the owner's file, written by the owner, in place (as the dock writes it)
        machine.succeed(f"cat > /tmp/w <<'XEOF'\n{text}XEOF\nrunuser -u ana -- sh -c 'cat /tmp/w > {L}/{name}'")

    def apply(want=0):
        code, out = machine.execute("waverunner-apply 2>&1")
        assert code == want, f"exit {code}, wanted {want}: {out}"
        return out

    def lines(path):
        return [l for l in machine.succeed(f"cat {path}").splitlines() if l and not l.startswith("#")]

    def diary():
        return [json.loads(l) for l in machine.succeed("cat /var/lib/golem-diary/diary.jsonl 2>/dev/null || true").splitlines()]

    def status():
        return json.loads(machine.succeed(f"cat {L}/apply-status.json"))

    machine.wait_for_unit("multi-user.target")
    machine.succeed("systemctl stop waverunner-apply.path")   # by hand first; the watch has its own test below
    machine.succeed("mkdir -p /etc/nixos/standard && echo '{ }' > /etc/nixos/flake.nix")
    machine.succeed(f"runuser -u ana -- mkdir -p {L}")

    with subtest("apps: each good name reaches the folder, a hostile line does not, and the build got that folder"):
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nkate   # the editor\nevil; rm -rf /\n$(reboot)\n../../etc/passwd\n")
        out = apply()
        assert lines(f"{M}/apps.list") == ["htop", "kate"], lines(f"{M}/apps.list")
        assert "rejected invalid entry" in out
        machine.fail(f"test -e {M}/modules.list")   # no modules file from the owner: the folder's modules are left alone
        assert "switch --flake path:/var/lib/golem/apply." in machine.succeed("cat /var/lib/golem-test/calls")
        assert lines("/var/lib/golem-test/try/machine/apps.list") == ["htop", "kate"]
        assert status()["ok"] is True and status()["phase"] == "done"
        assert machine.succeed(f"stat -c %U {L}/apply-status.json").strip() == "ana"
        d = diary()
        assert [(e["what"], e["values"], e["who"], e["undo"]) for e in d] == [
            ("Installed {0}", ["htop"], "you", {"kind": "app-remove", "name": "htop"}),
            ("Installed {0}", ["kate"], "you", {"kind": "app-remove", "name": "kate"}),
        ], d
        machine.succeed("runuser -u ana -- cat /var/lib/golem-diary/diary.jsonl > /dev/null")   # the owner may read it
        machine.fail("runuser -u nobody -- cat /var/lib/golem-diary/diary.jsonl")                # nobody else

    with subtest("modules: a module's name becomes its id with :chosen; what is no module is left out"):
        put("modules.list", "# waverunner modules — the modules switched on, one name per line.\nGaming\nMusic Production\nNot A Module\ngaming\nGaming:all\n{ evil = import /etc/passwd; }\n")
        out = apply()
        assert lines(f"{M}/modules.list") == ["gaming:chosen", "music-production:chosen"], lines(f"{M}/modules.list")
        assert MARK in machine.succeed(f"cat {M}/modules.list")
        assert out.count("left out") == 4, out
        assert lines("/var/lib/golem-test/try/machine/modules.list") == ["gaming:chosen", "music-production:chosen"]
        assert lines(f"{M}/apps.list") == ["htop", "kate"]
        d = diary()[2:]
        assert sorted((e["what"], e["values"][0], e["job"]) for e in d) == [
            ("Switched on the {0} module", "gaming", "modules"),
            ("Switched on the {0} module", "music-production", "modules"),
        ], d

    with subtest("what the owner of the machine wrote by hand above the dock's block stays"):
        machine.succeed(f"printf '%s\\n' '# mine' 'development.docker' '{MARK}' 'gaming:chosen' 'music-production:chosen' > {M}/modules.list")
        put("modules.list", "# waverunner modules — the modules switched on, one name per line.\nGaming\n")
        apply()
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen"], lines(f"{M}/modules.list")
        assert diary()[-1]["what"] == "Switched off the {0} module" and diary()[-1]["values"] == ["music-production"]

    with subtest("an app taken off the list is removed, and the diary says how to put it back"):
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\n")
        apply()
        assert lines(f"{M}/apps.list") == ["htop"]
        last = diary()[-1]
        assert (last["what"], last["values"], last["undo"]) == ("Removed {0}", ["kate"], {"kind": "app-install", "name": "kate"}), last

    with subtest("a system that does not build changes nothing in the folder"):
        machine.succeed("echo 1 > /run/stub-rc")
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nvlc\n")
        put("modules.list", "# waverunner modules — the modules switched on, one name per line.\nGaming\nOffice\n")
        n = len(diary())
        apply(want=1)
        assert lines(f"{M}/apps.list") == ["htop"], "the app list is the last that worked"
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen"], "and so are the modules"
        assert status()["ok"] is False
        assert lines("/var/lib/golem-test/try/machine/apps.list") == ["htop", "vlc"], "it was tried in the root-only copy"
        new = diary()[n:]
        assert len(new) == 1 and new[0]["what"] == "Could not change your apps" and new[0]["ok"] is False, new
        machine.succeed("echo 0 > /run/stub-rc")
        apply()
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen", "office:chosen"]

    with subtest("a list cut off (a full disk) changes nothing"):
        put("modules.list", "Gaming\n")                                   # no header
        apply()
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen", "office:chosen"]
        machine.succeed(f"runuser -u ana -- sh -c 'printf \"# waverunner declarative packages\\nhtop\" > {L}/packages.list'")   # no final newline
        apply()
        assert lines(f"{M}/apps.list") == ["htop", "vlc"], "nothing was uninstalled"
        assert "htop\nvlc" in machine.succeed(f"cat {L}/packages.list"), "the last list that applied was put back"

    with subtest("a link planted where a list should be leads root nowhere"):
        machine.succeed("echo 'root:secret' > /root/secret && chmod 600 /root/secret")
        machine.succeed(f"runuser -u ana -- sh -c 'rm {L}/modules.list && ln -s /root/secret {L}/modules.list'")
        out = apply()
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen", "office:chosen"], "the modules stay"
        assert "secret" not in out and "secret" not in machine.succeed(f"cat {M}/modules.list {M}/apps.list")
        machine.succeed(f"runuser -u ana -- sh -c 'rm {L}/modules.list {L}/packages.list && ln -s /root/secret {L}/packages.list'")
        out = apply()
        assert "cannot be read as its owner" in out, out
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]
        machine.succeed(f"runuser -u ana -- rm {L}/packages.list")

    # (Review, 2026-11-25: the read had no end. A pipe held the helper, and
    # the rebuild lock with it, for ever.)
    with subtest("a pipe put where a list should be does not hold root: twenty seconds, then nothing changes"):
        machine.succeed(f"runuser -u ana -- mkfifo {L}/packages.list")
        code, out = machine.execute("timeout 150 waverunner-apply 2>&1")
        assert code == 0 and "cannot be read as its owner" in out, (code, out)
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]
        machine.succeed(f"runuser -u ana -- rm {L}/packages.list")
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nvlc\n")
        machine.succeed(f"runuser -u ana -- mkfifo {L}/modules.list")
        code, out = machine.execute("timeout 150 waverunner-apply 2>&1")
        assert code == 0, (code, out)
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen", "office:chosen"], "the modules stay"
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]
        machine.succeed(f"runuser -u ana -- rm {L}/modules.list")

    with subtest("a list of megabytes is not read: nothing changes"):
        machine.succeed(f"runuser -u ana -- sh -c '( echo \"# waverunner declarative packages\"; yes htop | head -c 2000000 ) > {L}/packages.list'")
        out = apply()
        assert "cannot be read as its owner" in out, out
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]

    with subtest("a list rewritten whole is one line in the diary, not a flood"):
        before = len(diary())
        many = "".join(f"made-up-program-{i}\n" for i in range(30))
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nvlc\n" + many)
        apply()
        d = diary()
        assert len(d) == before + 1, f"{len(d) - before} lines for one run"
        assert (d[-1]["what"], d[-1]["values"], d[-1].get("undo")) == ("Changed your apps: {0} installed, {1} removed", ["30", "0"], None), d[-1]
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nvlc\n")
        apply()
        assert diary()[-1]["values"] == ["0", "30"], diary()[-1]
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]

    with subtest("a click while it builds is not lost: it applies once more"):
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\n")
        put("modules.list", "# waverunner modules — the modules switched on, one name per line.\nGaming\n")
        machine.succeed("echo 4 > /run/stub-sleep")
        machine.succeed(f"( sleep 3; runuser -u ana -- sh -c 'printf \"# waverunner modules\\nGaming\\nKids\\n\" > {L}/modules.list' ) >/dev/null 2>&1 &")
        out = apply()
        machine.succeed("rm /run/stub-sleep")
        assert "applying again" in out, out
        assert lines(f"{M}/modules.list") == ["development.docker", "gaming:chosen", "kids:chosen"], lines(f"{M}/modules.list")
        assert lines(f"{M}/apps.list") == ["htop"]

    with subtest("a run waiting for another rebuild (the first boot's) says it is building, so the dock waits for it"):
        # (2026-12-13, the ASUS: silent behind the first boot, it looked dead
        # to the dock, which called the install failed after two minutes.)
        machine.succeed("systemd-run --unit=holder ${pkgs.util-linux}/bin/flock /run/golem-rebuild.lock ${pkgs.coreutils}/bin/sleep 600")
        machine.wait_until_succeeds("systemctl is-active --quiet holder", timeout=30)
        calls = machine.succeed("wc -l < /var/lib/golem-test/calls").strip()
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nvlc\n")
        machine.succeed("systemctl start --no-block waverunner-apply.service")
        machine.wait_until_succeeds(f"jq -e '.phase == \"building\"' {L}/apply-status.json", timeout=30)
        machine.succeed("sleep 3")
        assert machine.succeed("systemctl show -p ActiveState --value waverunner-apply.service").strip() == "activating"
        assert status()["phase"] == "building", status()
        assert machine.succeed("wc -l < /var/lib/golem-test/calls").strip() == calls, "nothing built while the other rebuild holds the lock"
        assert lines(f"{M}/apps.list") == ["htop"]
        machine.succeed("systemctl stop holder")
        machine.wait_until_succeeds(f"jq -e '.phase == \"done\"' {L}/apply-status.json", timeout=60)
        assert status()["ok"] is True, status()
        assert lines(f"{M}/apps.list") == ["htop", "vlc"]

    with subtest("the watch: either list changing starts the helper"):
        machine.succeed("systemctl start waverunner-apply.path")
        before = int(status()["finished"])
        machine.succeed("sleep 1.2")
        put("modules.list", "# waverunner modules — the modules switched on, one name per line.\nWriting\n")
        machine.wait_until_succeeds(f"grep -qx 'writing:chosen' {M}/modules.list", timeout=60)
        assert lines(f"{M}/modules.list") == ["development.docker", "writing:chosen"]
        machine.wait_until_succeeds("! systemctl is-active --quiet waverunner-apply.service", timeout=60)
        put("packages.list", "# waverunner declarative packages — one nixpkgs attr per line.\nhtop\nkate\n")
        machine.wait_until_succeeds(f"grep -qx kate {M}/apps.list", timeout=60)
        assert int(status()["finished"]) >= before
  '';
}
