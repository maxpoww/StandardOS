# base/home-network-test — which interfaces get the home ports
# (./home-network-sync.nix), against a made-up NetworkManager and a made-up
# iptables that writes down what it is asked.
#
#   nix build .#checks.x86_64-linux.home-network
{ pkgs, lib }:

let
  # nmcli as the test wants it to answer: the active connections from
  # ./active (as `nmcli -t -f UUID,DEVICE,TYPE connection show --active` prints
  # them), each connection's zone from ./zone/<uuid>; ./nm-down makes it fail.
  nmcli = pkgs.writeShellScript "nmcli" ''
    [ -e nm-down ] && exit 8
    case "$*" in
      "-t -f UUID,DEVICE,TYPE connection show --active") cat active ;;
      "-g connection.zone connection show uuid "*) cat "zone/''${6}" 2> /dev/null || exit 10 ;;
      *) echo "nmcli stub: unexpected: $*" >&2; exit 2 ;;
    esac
  '';
  # iptables: `-n -L chain` answers whether ./chain is there; the rest is
  # written down.
  ipt = name: pkgs.writeShellScript name ''
    if [ "$2 $3" = "-n -L" ]; then [ -e chain ]; exit; fi
    echo "${name} $*" >> calls
    [ ! -e ipt-fails ]
  '';
  sync = import ./home-network-sync.nix {
    inherit pkgs lib;
    nmcli = "${nmcli}"; iptables = "${ipt "iptables"}"; ip6tables = "${ipt "ip6tables"}";
  };
  sync4 = import ./home-network-sync.nix {
    inherit pkgs lib;
    ipv6 = false;
    nmcli = "${nmcli}"; iptables = "${ipt "iptables"}"; ip6tables = "${ipt "ip6tables"}";
  };
in
pkgs.runCommand "golem-home-network" { nativeBuildInputs = [ pkgs.coreutils pkgs.gnugrep ]; }
  ''
    pass=0; fail=0
    ok()  { echo "ok   $*"; pass=$((pass + 1)); }
    bad() { echo "FAIL $*"; fail=$((fail + 1)); }
    is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
    export GOLEM_HOME_SYNC_LOCK=$PWD/lock
    run() { : > calls; ${sync}/bin/standard-home-sync > said 2>&1 && rc=0 || rc=$?; }
    added() { grep -c -- "-A standard-home-if" calls || true; }
    wifi=11111111-2222-3333-4444-555555555555
    cable=aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee
    vpn=99999999-8888-7777-6666-555555555555
    mkdir zone; : > chain

    # ── home is the connection's own zone, and nothing else ───────────────
    printf '%s\n' "$wifi:wlp2s0:802-11-wireless" "$cable:enp3s0:802-3-ethernet" "$vpn:tun0:vpn" > active
    echo home > zone/$wifi; echo "" > zone/$cable; echo work > zone/$vpn
    run
    is "one network marked home: its interface gets the ports, on both protocols, after the chain is emptied" "$rc $(tr '\n' '|' < calls)" \
      "0 iptables -w -F standard-home-if|ip6tables -w -F standard-home-if|iptables -w -A standard-home-if -i wlp2s0 -j standard-home|ip6tables -w -A standard-home-if -i wlp2s0 -j standard-home|"
    echo home > zone/$cable
    run
    is "two marked home: both interfaces" "$(added) $(grep -c 'enp3s0' calls)" "4 2"
    echo "" > zone/$wifi; echo "" > zone/$cable
    run
    is "none marked: the chain is emptied and stays empty" "$rc $(added) $(grep -c -- '-F standard-home-if' calls)" "0 0 2"

    # ── only the word home ────────────────────────────────────────────────
    for word in Home "home " homework public "home; reboot" trusted; do
      printf '%s\n' "$word" > zone/$wifi
      run
      is "a zone that says [$word] is not home" "$(added)" 0
    done

    # ── closed when in doubt ──────────────────────────────────────────────
    echo home > zone/$wifi
    : > nm-down; run; rm nm-down
    is "NetworkManager does not answer: emptied, nothing added" "$rc $(added) $(grep -c -- '-F standard-home-if' calls)" "0 0 2"
    rm chain; run; : > chain
    is "no chain (the firewall is off or starting): nothing is touched" "$rc $(wc -l < calls)" "0 0"
    w=802-11-wireless
    printf '%s\n' "$wifi:wlp2s0; reboot:$w" "$wifi::$w" "$wifi:this-name-is-far-too-long:$w" "$wifi:wl p2:$w" "not-a-uuid:wlp2s0:$w" "$wifi:wlp2s0:$w:extra" ":wlp2s0:$w" "$wifi:wlp2s0" "" > active
    run
    is "a line that is not a connection and an interface's name is left out" "$rc $(added)" "0 0"
    printf '%s\n' "$wifi:wlp2s0:$w" > active; rm zone/$wifi
    run
    is "a connection NetworkManager cannot show: left out" "$(added)" 0
    echo home > zone/$wifi

    # ── only a Wi-Fi or a cable can be home ───────────────────────────────
    # (A VPN is told with the interface under it: marked home, the ports
    # would open on the café's Wi-Fi.)
    for kind in vpn wireguard tun bridge bluetooth gsm "802-11-wireless " ""; do
      printf '%s\n' "$vpn:wlp2s0:$kind" > active; echo home > zone/$vpn
      run
      is "a connection of kind [$kind] marked home opens nothing" "$rc $(added)" "0 0"
    done
    printf '%s\n' "$vpn:wlp2s0:vpn" "$wifi:wlp2s0:$w" > active; echo "" > zone/$wifi
    run
    is "a VPN marked home over a Wi-Fi that is not: nothing opens on the Wi-Fi" "$(added)" 0
    printf '%s\n' "$wifi:wlp2s0:$w" > active; echo home > zone/$wifi; echo work > zone/$vpn
    : > ipt-fails; run; rm ipt-fails
    is "a firewall that cannot be emptied: nothing is added to it" "$rc $(added)" "1 0"

    # ── without IPv6 ──────────────────────────────────────────────────────
    : > calls; ${sync4}/bin/standard-home-sync > said 2>&1
    is "a system without IPv6 leaves ip6tables alone" "$(grep -c '^ip6tables' calls || true) $(added)" "0 1"

    echo "home-network: $pass passed, $fail failed" >&2
    [ "$fail" = 0 ] || exit 1
    echo "home-network: $pass checks" > $out
  ''
