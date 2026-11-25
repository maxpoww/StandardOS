# updates/experiments/yield-topology — does "idle processor time" for a
# running update really give the processor to a game, ON THE REAL LAYOUT of a
# desktop? (Spike 4 of the build plan; its numbers are in ../RUNBOOK.md, "An
# update under way while the owner plays".)
#
# A real game runs in the owner's session (user.slice) and the update in
# system.slice: at the top of the tree those two slices share the processor
# by THEIR OWN weights, whatever is set on a unit inside one of them. So the
# "game" here runs in user.slice, and the build is tried these ways:
#
#   plain      a unit with nothing set (the worst case)
#   real       as the nightly update ran: Nice=19, CPUWeight=20
#   unit-idle  the same, then CPUWeight=idle set on the UNIT
#   slice-idle the unit in a slice of its own at the top of the tree, and
#              CPUWeight=idle set on that SLICE (what golem.slice is)
#
# Each time: what the game keeps of its speed alone, and what the build
# keeps of its own. An EXPERIMENT, not a check: the numbers move with the
# machine. How to run it is in the RUNBOOK.
{ pkgs }:

pkgs.testers.runNixOSTest {
  name = "spike-yield-topology";

  nodes.machine = { pkgs, lib, ... }: {
    virtualisation.cores = 4;
    virtualisation.memorySize = 2048;
    virtualisation.writableStore = true;
    nix.settings.substituters = lib.mkForce [ ];
    system.extraDependencies = [ pkgs.bash pkgs.coreutils ];
    users.users.alice = { isNormalUser = true; };

    # "The game": as many threads as cores, each counting as fast as it can.
    environment.etc."game.sh" = {
      mode = "0755";
      text = ''
        #!${pkgs.bash}/bin/bash
        secs=$1; threads=$2
        for ((t = 0; t < threads; t++)); do
          ( n=0; end=$((SECONDS + secs)); while [ $SECONDS -lt $end ]; do n=$((n+1)); done; echo $n ) &
        done
        wait
      '';
    };

    # "The update": a real nix-build whose builder burns every core and says
    # a letter every 50000 turns (its progress, read from its log).
    environment.etc."burn.nix".text = ''
      { n }: derivation {
        name = "burn-''${toString n}"; system = "x86_64-linux";
        builder = "''${builtins.storePath ${pkgs.bash}}/bin/bash";
        PATH = "''${builtins.storePath ${pkgs.coreutils}}/bin";
        args = [ "-c" "for t in 1 2 3 4; do ( n=0; while :; do n=$((n+1)); if [ $((n % 50000)) -eq 0 ]; then echo p; fi; done ) & done; sleep 900; echo done > $out" ];
      }
    '';

    systemd.slices.maintenance.description = "Work that gives way to the owner";
    systemd.services.burn-plain = {
      serviceConfig.Type = "oneshot";
      path = [ pkgs.nix ];
      script = "nix-build --no-out-link /etc/burn.nix --arg n 1 > /run/burn1.out 2> /run/burn1.err";
    };
    systemd.services.burn-real = {
      serviceConfig = { Type = "oneshot"; Nice = 19; CPUWeight = 20; IOSchedulingClass = "idle"; };
      path = [ pkgs.nix ];
      script = "nix-build --no-out-link /etc/burn.nix --arg n 2 > /run/burn2.out 2> /run/burn2.err";
    };
    systemd.services.burn-sliced = {
      serviceConfig = { Type = "oneshot"; Nice = 19; CPUWeight = 20; IOSchedulingClass = "idle"; Slice = "maintenance.slice"; };
      path = [ pkgs.nix ];
      script = "nix-build --no-out-link /etc/burn.nix --arg n 3 > /run/burn3.out 2> /run/burn3.err";
    };
  };

  testScript = ''
    import time
    from statistics import median

    SECS = 8

    def game_once():
        # in user.slice, as the owner's session is
        out = machine.succeed(f"systemd-run --quiet --wait --pipe --uid=alice --slice=user.slice /etc/game.sh {SECS} 4")
        total = sum(int(x) for x in out.split())
        assert total > 0, f"the game counted nothing: {out!r}"
        return total

    def progress(n):
        return int(machine.succeed(f"grep -c '^p$' /run/burn{n}.err || true").strip() or 0)

    def both(n, times=3):
        games, builds = [], []
        for _ in range(times):
            a = progress(n); g = game_once(); b = progress(n)
            games.append(g); builds.append(b - a)
        return median(games), median(builds)

    def build_alone(n, times=3):
        rates = []
        for _ in range(times):
            a = progress(n); time.sleep(SECS); b = progress(n)
            rates.append(b - a)
        return median(rates)

    def controllers():
        root = machine.succeed("cat /sys/fs/cgroup/cgroup.subtree_control").strip()
        system = machine.succeed("cat /sys/fs/cgroup/system.slice/cgroup.subtree_control").strip()
        return f"root [{root}] system.slice [{system}]"

    def start(unit, n):
        machine.succeed(f"systemctl start --no-block {unit}")
        machine.wait_until_succeeds(f"test $(grep -c '^p$' /run/burn{n}.err) -ge 4", timeout=180)
        time.sleep(2)

    def stop(unit):
        machine.succeed(f"systemctl stop {unit}")
        machine.succeed("systemctl reset-failed || true")
        time.sleep(2)

    machine.wait_for_unit("multi-user.target")
    time.sleep(5)
    rows = []

    alone = median([game_once() for _ in range(3)])
    print(f"YIELD the game alone: {alone}   controllers: {controllers()}")

    def say(name, n, g, r, r_alone):
        line = f"YIELD {name:<34} game keeps {100*g/alone:5.1f} %   the build keeps {100*r/max(r_alone,1):5.1f} % of its own speed   ({controllers()})"
        print(line); rows.append(line)

    with subtest("plain: a unit with nothing set"):
        start("burn-plain.service", 1)
        r1 = build_alone(1)
        g, r = both(1); say("plain unit", 1, g, r, r1)
        code, said = machine.execute("systemctl set-property --runtime burn-plain.service CPUWeight=idle 2>&1")
        g, r = both(1); say("plain unit, CPUWeight=idle on it", 1, g, r, r1)
        stop("burn-plain.service")

    with subtest("real: Nice=19 CPUWeight=20, as the nightly update runs"):
        start("burn-real.service", 2)
        r2 = build_alone(2)
        g, r = both(2); say("as the update runs (nice 19, w 20)", 2, g, r, r2)
        code, said = machine.execute("systemctl set-property --runtime burn-real.service CPUWeight=idle 2>&1")
        print(f"YIELD set-property on the running one-shot: exit {code} {said.strip()}  cpu.idle={machine.succeed('cat /sys/fs/cgroup/system.slice/burn-real.service/cpu.idle').strip()}")
        g, r = both(2); say("… CPUWeight=idle on the UNIT", 2, g, r, r2)
        stop("burn-real.service")

    with subtest("sliced: the unit in a slice of its own at the top of the tree"):
        start("burn-sliced.service", 3)
        r3 = build_alone(3)
        g, r = both(3); say("in maintenance.slice, as it runs", 3, g, r, r3)
        machine.succeed("systemctl set-property --runtime burn-sliced.service CPUWeight=idle")
        g, r = both(3); say("… CPUWeight=idle on the UNIT", 3, g, r, r3)
        machine.succeed("systemctl set-property --runtime burn-sliced.service CPUWeight=20")
        machine.succeed("systemctl set-property --runtime maintenance.slice CPUWeight=idle")
        print(f"YIELD slice cpu.idle={machine.succeed('cat /sys/fs/cgroup/maintenance.slice/cpu.idle').strip()}")
        g, r = both(3); say("… CPUWeight=idle on the SLICE", 3, g, r, r3)
        # and given back: the build has the machine again when the game ends
        machine.succeed("systemctl set-property --runtime maintenance.slice CPUWeight=100")
        after = build_alone(3, times=1)
        print(f"YIELD weight given back, no game: the build is at {100*after/max(r3,1):.0f} % of its own speed")
        machine.succeed("systemctl set-property --runtime maintenance.slice CPUWeight=idle")
        idle_alone = build_alone(3, times=1)
        print(f"YIELD slice still idle, no game: the build is at {100*idle_alone/max(r3,1):.0f} % of its own speed (idle time is all of it)")
        stop("burn-sliced.service")

    print("YIELD ---- summary ----")
    for line in rows:
        print(line)
  '';
}
