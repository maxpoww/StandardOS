# base/home-network-sync — which interfaces lead HOME right now, from
# NetworkManager into the firewall (./home-network.nix says what for). A
# program of its own so that the check runs it against a made-up nmcli and
# iptables (checks.home-network: ./home-network-test.nix).
#
# CLOSED WHEN IN DOUBT. An interface gets the home ports only when
# NetworkManager itself says a connection whose zone is exactly `home` is
# active on it, the connection is a Wi-Fi or a cable, and its name is an
# interface's name. No answer, a strange name, another kind of connection,
# no chain yet: the chain is left empty and the ports stay shut.
#
# (Only a Wi-Fi or a cable: a VPN marked home would be told with the
# interface UNDER it — the café's Wi-Fi — and the ports would open there.
# The dock offers the switch on those two kinds only. Review, 2026-11-25.)
{ pkgs, lib
, ipv6 ? true
, nmcli ? "${pkgs.networkmanager}/bin/nmcli"
, iptables ? "${pkgs.iptables}/bin/iptables"
, ip6tables ? "${pkgs.iptables}/bin/ip6tables"
}:

pkgs.writeShellApplication {
  name = "standard-home-sync";
  bashOptions = [ "nounset" "pipefail" ];
  runtimeInputs = [ pkgs.coreutils pkgs.util-linux ];
  text = ''
    chain=standard-home-if
    # One at a time, from the asking to the writing: two that crossed (a
    # network going, the firewall starting) could leave the older answer in
    # the firewall. (GOLEM_HOME_SYNC_LOCK: the test's own.)
    # Root's own file (nobody else can hold it), and a sync that cannot have
    # it in a minute goes on without: better late and doubled than not at all.
    lock="''${GOLEM_HOME_SYNC_LOCK:-/run/standard-home-sync.lock}"
    ( umask 077; : >> "$lock" ) 2> /dev/null || true
    if { exec 9>> "$lock"; } 2> /dev/null; then
      flock -w 60 9 || true
    fi
    ipt() {
      ${iptables} -w "$@" || return 1
      ${lib.optionalString ipv6 ''${ip6tables} -w "$@" || return 1''}
    }

    # The chain is the firewall's to make (its start script). Not there: the
    # firewall is off, or still starting and will call this itself.
    ${iptables} -w -n -L "$chain" > /dev/null 2>&1 || exit 0

    # Every active connection as NetworkManager tells it:
    # `uuid:interface:kind`. Its zone is asked for by its uuid; only the word
    # `home` counts, and only on a Wi-Fi or a cable.
    home=()
    active=$(timeout 10 ${nmcli} -t -f UUID,DEVICE,TYPE connection show --active 2> /dev/null) || active=""
    while IFS=: read -r uuid dev kind rest; do
      [ -z "''${rest:-}" ] || continue
      [[ "''${uuid:-}" =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || continue
      [[ "''${dev:-}" =~ ^[a-zA-Z0-9_.-]{1,15}$ ]] || continue
      case "''${kind:-}" in 802-11-wireless | 802-3-ethernet) ;; *) continue ;; esac
      zone=$(timeout 10 ${nmcli} -g connection.zone connection show uuid "$uuid" 2> /dev/null) || continue
      if [ "$zone" = home ]; then home+=("$dev"); fi
    done <<< "$active"

    # Emptied first: for a moment the ports are shut, never open by mistake.
    ipt -F "$chain" || exit 1
    for dev in "''${home[@]}"; do
      ipt -A "$chain" -i "$dev" -j standard-home || true
    done
    if [ "''${#home[@]}" -gt 0 ]; then
      echo "standard-home-sync: home is on ''${home[*]}"
    else
      echo "standard-home-sync: no network here is marked as home"
    fi
  '';
}
