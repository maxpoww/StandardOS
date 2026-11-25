# base/home-network-vm-test — PORTS THAT OPEN ONLY AT HOME, on two real
# computers with the real firewall: `cafe` tries to reach `home`'s sharing
# port before, while and after the network between them is marked as home.
# (What NetworkManager would say is played by a made-up nmcli that reads
# /run/test-nm; which interface gets the ports for which answer is
# ./home-network-test.nix's.)
#
#   nix build .#checks.x86_64-linux.home-network-vm
{ pkgs }:

let
  # /run/test-nm: one line a connection, `<uuid>:<interface> <zone>` (each is
  # told as a cable).
  nmcli = pkgs.writeShellScript "nmcli" ''
    [ -e /run/nm-down ] && exit 8
    case "$*" in
      "-t -f UUID,DEVICE,TYPE connection show --active") cut -d' ' -f1 /run/test-nm 2> /dev/null | sed 's/$/:802-3-ethernet/' ;;
      "-g connection.zone connection show uuid "*)
        while read -r who zone; do
          case "$who" in "$6":*) echo "$zone" ;; esac
        done < /run/test-nm ;;
      *) exit 2 ;;
    esac
  '';
  uuid = "11111111-2222-3333-4444-555555555555";
  listen = port: {
    wantedBy = [ "multi-user.target" ];
    serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server ${toString port}";
  };
in
pkgs.testers.runNixOSTest {
  name = "golem-home-network";

  nodes.home = { lib, ... }: {
    imports = [ ./home-network.nix ];
    standard.homePorts.tcp = [ 53317 ];
    standard.homePorts.tcpRanges = [ { from = 1714; to = 1764; } ];
    standard.homePorts.nmcli = "${nmcli}";
    # The same computer once its last sharing program is taken out (an
    # uninstall in the dock): no port opens only at home any more.
    system.switch.enable = true;
    specialisation.no-home-ports.configuration = {
      standard.homePorts.tcp = lib.mkForce [ ];
      standard.homePorts.tcpRanges = lib.mkForce [ ];
    };
    # What listens: a home port, one in a home range, and one nobody opened.
    systemd.services.listen-share = listen 53317;
    systemd.services.listen-range = listen 1720;
    systemd.services.listen-other = listen 9999;
  };

  nodes.cafe = { ... }: {
    environment.systemPackages = [ pkgs.curl ];
  };

  testScript = ''
    start_all()
    home.wait_for_unit("firewall.service")
    for port in (53317, 1720, 9999):
        home.wait_for_open_port(port)
    cafe.wait_for_unit("multi-user.target")

    def reach(port):
        return cafe.execute(f"curl -s -m 3 -o /dev/null http://home:{port}/")[0] == 0

    def mark(text):
        home.succeed(f"echo '{text}' > /run/test-nm; standard-home-sync")

    with subtest("a network nobody marked: every sharing port is shut"):
        home.succeed(": > /run/test-nm; standard-home-sync")
        assert not reach(53317) and not reach(1720) and not reach(9999)

    with subtest("marked as home: the home ports open, and nothing else"):
        mark("${uuid}:eth1 home")
        assert reach(53317), "the home port"
        assert reach(1720), "a port of a home range"
        assert not reach(9999), "a port nobody opened"

    with subtest("the firewall started again, or read again, still knows home"):
        home.succeed("systemctl restart firewall")
        assert reach(53317) and not reach(9999)
        home.succeed("systemctl reload firewall")
        assert reach(53317) and not reach(9999)

    with subtest("no longer home: shut again"):
        mark("${uuid}:eth1 ")
        assert not reach(53317) and not reach(1720)

    with subtest("any zone but the word home is not home"):
        for zone in ("public", "Home", "homework"):
            mark(f"${uuid}:eth1 {zone}")
            assert not reach(53317), zone

    with subtest("home on another interface is not home on this one"):
        mark("${uuid}:eth0 home")
        assert not reach(53317)

    with subtest("NetworkManager stops answering: shut, and it stays shut through a firewall restart"):
        mark("${uuid}:eth1 home")
        assert reach(53317)
        home.succeed("touch /run/nm-down; standard-home-sync")
        assert not reach(53317)
        home.succeed("systemctl restart firewall")
        assert not reach(53317)
        home.succeed("rm /run/nm-down; standard-home-sync")
        assert reach(53317)

    with subtest("the firewall stopped and started: no rule of ours is left doubled"):
        home.succeed("systemctl stop firewall; systemctl start firewall")
        assert reach(53317) and not reach(9999)
        rules = home.succeed("iptables -S standard-home-if").strip().splitlines()
        assert rules == ["-N standard-home-if", "-A standard-home-if -i eth1 -j standard-home"], rules
        jumps = home.succeed("iptables -S nixos-fw | grep -c standard-home-if").strip()
        assert jumps == "1", jumps

    # (Found by review, 2026-11-25: our chain pointed at NixOS's own accept
    # chain, which the next system's firewall then could not delete and make
    # again; its start failed, and a failed start leaves EVERYTHING open.)
    with subtest("the last sharing program is taken out: the firewall stays up, and nothing of ours is left in it"):
        mark("${uuid}:eth1 home")
        assert reach(53317) and not reach(9999)
        home.succeed("/run/current-system/specialisation/no-home-ports/bin/switch-to-configuration test 2>&1 || true")
        print(home.succeed("iptables -S INPUT; systemctl status firewall --no-pager -n 20 || true"))
        assert "-A INPUT -j nixos-fw" in home.succeed("iptables -S INPUT"), "the firewall's own jump is gone: every port is open"
        assert not reach(9999), "a port nobody opened can be reached: the firewall is off"
        assert not reach(53317), "the sharing port is open with no program asking for it"
        home.fail("iptables -S standard-home")
        home.fail("iptables -S standard-home-if")
        home.fail("ip6tables -S standard-home")

    with subtest("…and put back: its port opens at home again"):
        home.succeed("/run/booted-system/bin/switch-to-configuration test 2>&1")
        home.succeed("standard-home-sync")
        assert reach(53317) and reach(1720) and not reach(9999)
  '';
}
