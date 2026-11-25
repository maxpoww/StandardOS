# base/home-network — PORTS THAT OPEN ONLY AT HOME.
#
# Some programs work only when other devices on the network can reach this
# computer: the phone's link, files shared across the room, a game streamed
# to the television. Their ports used to open with the program on EVERY
# network — the café's and the airport's too. Now they open only on a
# network the owner marked as home.
#
#   HOME IS THE OWNER'S WORD, kept where networks are kept: the connection's
#   own zone in NetworkManager, set to `home` (Controls → Wi-Fi; by hand,
#   `nmcli connection modify <name> connection.zone home`). No new door: an
#   owner may change their own connections already.
#
#   THE FIREWALL has one chain with the ports (standard-home) and one with
#   the interfaces that lead home right now (standard-home-if), filled by
#   ./home-network-sync.nix each time a connection comes or goes, and each
#   time the firewall starts. CLOSED WHEN IN DOUBT.
#
#   A CABLE has one connection for every wall socket ("Wired connection 1"):
#   marked as home, any cable is home. Said where it is marked.
#
# A module says which ports through `standard.homePorts`, and never through
# networking.firewall for these (modules/internet.nix, modules/gaming.nix).
# With none asked for, nothing here exists.
{ config, pkgs, lib, ... }:

let
  cfg = config.standard.homePorts;
  any = cfg.tcp != [ ] || cfg.udp != [ ] || cfg.tcpRanges != [ ] || cfg.udpRanges != [ ];
  sync = import ./home-network-sync.nix {
    inherit pkgs lib;
    inherit (cfg) nmcli;
    ipv6 = config.networking.enableIPv6;
  };
  range = r: "${toString r.from}:${toString r.to}";
  rule = proto: dport: "ip46tables -A standard-home -p ${proto} --dport ${dport} -j nixos-fw-accept";
  rules =
    map (p: rule "tcp" (toString p)) (lib.unique cfg.tcp)
    ++ map (r: rule "tcp" (range r)) (lib.unique cfg.tcpRanges)
    ++ map (p: rule "udp" (toString p)) (lib.unique cfg.udp)
    ++ map (r: rule "udp" (range r)) (lib.unique cfg.udpRanges);
  hook = pkgs.writeShellScript "standard-home-network-hook" ''
    # NetworkManager's word that a connection came, went or changed:
    # $1 the interface, $2 what happened.
    case "''${2:-}" in
      pre-up | up | down | reapply) ${sync}/bin/standard-home-sync || true ;;
    esac
  '';
  hasDesktop = config.services.greetd.enable or false;
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };
  # SAID ONCE, in the owner's session: these ports used to open everywhere.
  # A computer that had KDE Connect or LocalSend working at home stops
  # being found there until its network is marked — so the owner is told,
  # one time, where the switch is. Not said where a network is marked
  # already (the owner knows the switch), nor again.
  notice = pkgs.writeShellApplication {
    name = "standard-home-network-notice";
    runtimeInputs = [ pkgs.coreutils pkgs.libnotify pkgs.networkmanager golemSay ];
    text = ''
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/golem"
      [ -e "$state/home-network-told" ] && exit 0
      # (No answer from NetworkManager: asked again at the next start.)
      uuids=$(nmcli -t -f UUID connection show 2> /dev/null) || exit 0
      mkdir -p "$state"
      while IFS= read -r uuid; do
        [ -n "$uuid" ] || continue
        if [ "$(nmcli -g connection.zone connection show uuid "$uuid" 2> /dev/null)" = home ]; then
          touch "$state/home-network-told"
          exit 0
        fi
      done <<< "$uuids"
      notify-send -a Golem "$(golem-say "Sharing works on home networks only")" \
        "$(golem-say "The phone link, shared files and game streaming reach this computer only on a network you mark as home: Controls, Wi-Fi, Home network.")" \
        && touch "$state/home-network-told"
    '';
  };
  portRange = lib.types.submodule {
    options = {
      from = lib.mkOption { type = lib.types.port; description = "The first port."; };
      to = lib.mkOption { type = lib.types.port; description = "The last port."; };
    };
  };
in
{
  options.standard.homePorts = {
    tcp = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [ ];
      description = "TCP ports open only on a network the owner marked as home.";
    };
    udp = lib.mkOption {
      type = lib.types.listOf lib.types.port;
      default = [ ];
      description = "UDP ports open only on a network the owner marked as home.";
    };
    tcpRanges = lib.mkOption {
      type = lib.types.listOf portRange;
      default = [ ];
      description = "TCP port ranges open only on a network the owner marked as home.";
    };
    udpRanges = lib.mkOption {
      type = lib.types.listOf portRange;
      default = [ ];
      description = "UDP port ranges open only on a network the owner marked as home.";
    };
    nmcli = lib.mkOption {
      type = lib.types.str;
      internal = true;
      default = "${pkgs.networkmanager}/bin/nmcli";
      description = "The nmcli that is asked which connections are up (the test of two computers gives its own).";
    };
    syncCommand = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = sync;
      description = "standard-home-sync: the interfaces that lead home, from NetworkManager into the firewall.";
    };
  };

  config = lib.mkIf any {
    assertions = [{
      assertion = !config.networking.nftables.enable;
      message = "standard.homePorts is written for the iptables firewall (system/Modular/base/home-network.nix): with nftables it needs its own rules.";
    }];

    environment.systemPackages = [ sync ];

    networking.firewall.extraCommands = ''
      # PORTS THAT OPEN ONLY AT HOME (base/home-network.nix).
      # (Made if they are not there, then emptied: nothing here may fail,
      # for a firewall that stops half way lets everything in.)
      for chain in standard-home-if standard-home; do
        ip46tables -N "$chain" 2> /dev/null || true
        ip46tables -F "$chain" 2> /dev/null || true
      done
      ${lib.concatMapStringsSep "\n" (r: "${r} || true") rules}
      ip46tables -A nixos-fw -j standard-home-if || true
      ${sync}/bin/standard-home-sync || true
    '';
    # (nixos-fw may still point at the chains here: emptied, they let nothing
    # in; the next start removes nixos-fw first, then them.)
    networking.firewall.extraStopCommands = ''
      ip46tables -F standard-home-if 2> /dev/null || true
      ip46tables -F standard-home 2> /dev/null || true
    '';

    systemd.user.services.standard-home-network-notice = lib.mkIf hasDesktop {
      description = "Standard: say once that the sharing ports open only on a home network";
      serviceConfig = { Type = "oneshot"; ExecStart = "${notice}/bin/standard-home-network-notice"; };
    };
    systemd.user.timers.standard-home-network-notice = lib.mkIf hasDesktop {
      description = "Standard: the word about home networks, a few minutes into the session";
      wantedBy = [ "timers.target" ];
      timerConfig.OnStartupSec = "3min";
    };

    networking.networkmanager.dispatcherScripts = [
      { source = hook; type = "basic"; }
      # Before a new network is declared up: the interface loses the home
      # ports it had from the last one at once, not a moment later.
      { source = hook; type = "pre-up"; }
    ];
  };
}
