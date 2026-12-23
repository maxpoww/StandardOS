# test/setup-vm — "FINISHING THE INSTALLATION", RUN FOR REAL (../setup-screen.nix;
# proyectos/pantalla-terminando-de-instalar.md §2.17). Two computers:
#
#   machine   a Standard desktop of the /etc/nixos layout (fixtures/
#             qemu-desktop, as machine-boot-test) with the screen on, as the
#             medium's bake has it, and a test unit that leaves the
#             installer's pending file once. Its language is es_MX (the
#             seeded settings.json): the screen is read in Spanish.
#   upstream  the internet: a binary cache (a directory nginx serves, slowed
#             by limit_rate so a download lasts long enough to cut) holding
#             paths of random content BUILT AT TEST TIME (so the machine
#             must really download them), HTTPS hosts with a test CA standing
#             for cache.nixos.org and GitHub, and an NTP server (chrony).
#
# ONE thing is a stand-in: `update` (standard.machine.updateCommand, as
# machine-apply-vm stands in for standard.rebuild). It does a REAL `nix build
# --log-format internal-json` of those paths and of one local derivation, with
# update's exit codes. Real nix, real network, real NetworkManager, real
# systemd, real tty1 — read as text (/dev/vcs1); only the NixOS rebuild is
# not real. The VM boots its kernel directly (no boot menu), so the restart
# the screen asks for comes back to the same system: the pending file gone,
# the screen is skipped and the owner's desktop starts.
#
#   nix build .#checks.x86_64-linux.setup-vm        (variant "main")
#   nix build .#checks.x86_64-linux.setup-vm-2gb    (variant "2gb")
#   nix build .#checks.x86_64-linux.setup-vm-wifi   (variant "wifi")
#
# THE WI-FI VARIANT: no cable to the upstream. Three simulated radios
# (mac80211_hwsim): radio 0 is the access point «Casa» (WPA2, hostapd) in a
# network namespace of its own that holds the machine's cable too and
# routes to the upstream; radio 2 is «Sin Ruta», open, with no route
# anywhere; radio 1 is the machine's, managed by NetworkManager. Every
# program started is logged (bpftrace, exec): the password must never be on a
# command line.
{ pkgs, machine, variant ? "main" }:

let
  lib = pkgs.lib;
  m = machine ../fixtures/qemu-desktop;
  owner = m.system.config.standard.owner;
  home = m.system.config.users.users.${owner}.home;

  # The test's CA and one certificate for the upstream's three names.
  certs = pkgs.runCommand "golem-setup-test-certs" { nativeBuildInputs = [ pkgs.minica ]; } ''
    minica --ca-key ca.key.pem --ca-cert ca.cert.pem --domains cache.test,github.test,upstream
    mkdir -p $out
    cp ca.cert.pem $out/ca.pem
    cp cache.test/cert.pem $out/cert.pem
    cp cache.test/key.pem $out/key.pem
  '';
  # The binary cache's signing key.
  keys = pkgs.runCommand "golem-setup-test-keys" { nativeBuildInputs = [ pkgs.nix ]; } ''
    export HOME=$TMPDIR NIX_STATE_DIR=$TMPDIR/state NIX_STORE_DIR=$TMPDIR/store
    mkdir -p $out
    nix-store --generate-binary-cache-key golem-setup-test-1 $out/secret $out/public
  '';
  # bash and coreutils as the expressions below see them, evaluated inside a
  # VM from a plain file: builtins.storePath gives the string its store
  # context, so the sandboxed build has them (a bare "/nix/store/…" string
  # has none, and the builder was "No such file or directory").
  tools = ''
    bash = builtins.storePath "${pkgs.bash}";
    coreutils = builtins.storePath "${pkgs.coreutils}";
  '';
  # Four paths of random content, a new seed each time; of 1, 3, 6 and 9 MiB,
  # so that downloaded side by side (one connection each, limit_rate each)
  # they finish one after another: a cut after the first one is a cut in the
  # middle of the others.
  randomPaths = pkgs.writeText "golem-setup-random-paths.nix" ''
    seed: let ${tools} in map (mib: derivation {
      name = "golem-setup-random-''${toString mib}";
      system = "${pkgs.stdenv.hostPlatform.system}";
      builder = "''${bash}/bin/bash";
      args = [ "-c" "''${coreutils}/bin/head -c ''${toString (mib * 1048576)} /dev/urandom > $out" ];
      inherit seed;
    }) [ 1 3 6 9 ]
  '';
  # One local derivation: the build the screen shows as "building".
  localBuild = pkgs.writeText "golem-setup-local-build.nix" ''
    { seed }: let ${tools} in derivation {
      name = "golem-setup-local-system";
      system = "${pkgs.stdenv.hostPlatform.system}";
      builder = "''${bash}/bin/bash";
      args = [ "-c" "''${coreutils}/bin/mkdir -p $out/sw/bin && echo $seed > $out/seed" ];
      inherit seed;
    }
  '';
  # The installer's medium as it is on a stick: an ISO 9660 image labelled
  # STANDARD_INST (Installer/preinstall/iso.nix), written whole to the disk.
  # (A FAT label cannot be that name: 11 characters at most.)
  medium = pkgs.runCommand "golem-setup-test-medium.iso" { nativeBuildInputs = [ pkgs.xorriso ]; } ''
    mkdir empty
    xorriso -as mkisofs -V STANDARD_INST -o $out empty
  '';
  # The upstream's binary cache: a plain directory (nix copy --to file://…)
  # that nginx serves, slowed. (nix-serve no longer starts on this nixpkgs:
  # "Can't locate Nix/Config.pm".)
  cache = "/var/lib/golem-test/cache";

  # THE STAND-IN FOR `update`: what the upstream's /mode.txt says (set by the
  # test before the machine starts: the build begins at once).
  #   ok        r1 and r2 build
  #   nocache   r1 finds no published pieces (76); r2 builds
  #   fail      r1 does not build (1); r2 builds
  #   fail-all  neither builds
  #   hog       (2 GB) holds 1.1 GB while it "prepares"; its first try asks
  #             for more than the machine has (the kernel's OOM kill); a try
  #             with max-jobs 1 builds
  standIn = pkgs.writeShellScriptBin "update" ''
    set -u
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.gnugrep pkgs.python3 ]}:/run/current-system/sw/bin
    t=/var/lib/golem-test; mkdir -p "$t"
    mode=$(curl -sf --max-time 10 http://upstream/mode.txt || echo ok)
    echo "$* NEED_CACHE=''${GOLEM_REBUILD_NEED_CACHE:-} NIX_CONFIG=$(echo "''${NIX_CONFIG:-}" | tr '\n' ',')" >> "$t/calls"
    installed=0; for a in "$@"; do [ "$a" = --as-installed ] && installed=1; done
    if [ "$installed" = 0 ]; then
      # (update fetches the branch from GitHub first: 75 when it cannot.)
      curl -sf --max-time 10 -o /dev/null https://github.test:8443/ || { echo "update: GitHub could not be reached" >&2; exit 75; }
      if [ "$mode" = nocache ] && [ "''${GOLEM_REBUILD_NEED_CACHE:-}" = published ]; then exit 76; fi
      if [ "$mode" = fail ]; then echo "update: does not build here" >&2; exit 1; fi
    fi
    [ "$mode" != fail-all ] || { echo "update: does not build here" >&2; exit 1; }
    if [ "$mode" = hog ]; then
      if grep -q 'max-jobs = 1' <<< "''${NIX_CONFIG:-}"; then
        python3 -c 'import time; b = b"\1" * (1100 << 20); time.sleep(20)'
      else
        # Grows 64 MiB at a time until the kernel (or oomd) kills it: one
        # 6 GiB request would only be refused (MemoryError, exit 1) by the
        # kernel's overcommit check — not an out-of-memory kill.
        python3 -c 'import itertools; l = [b"\1" * (64 << 20) for _ in itertools.count()]'
      fi
    fi
    paths=$(curl -sf --max-time 10 http://upstream/paths.txt) || { echo "update: the cache could not be reached" >&2; exit 75; }
    out=''${GOLEM_REBUILD_LOG:-/dev/stderr}
    opts=(--option substituters http://upstream --option trusted-public-keys "$(cat ${keys}/public)")
    nix build --no-link --log-format internal-json "''${opts[@]}" $paths 2>> "$out" || exit 1
    sys=$(nix build --no-link --print-out-paths --log-format internal-json -f ${localBuild} --argstr seed "$(date +%s%N)" 2>> "$out") || exit 1
    ln -sfn "$sys" "$t/profile"
    echo "update: this machine is on its own system from its next start" >&2
  '';

  rate = if variant == "2gb" then "512k" else "96k";
  wifi = variant == "wifi";

  # The access points (the wifi variant): each radio in a namespace of its
  # own, so what the machine sends goes over the (simulated) air.
  accessPoints = pkgs.writeShellScript "golem-test-access-points" ''
    set -eux
    export PATH=${lib.makeBinPath [ pkgs.iproute2 pkgs.iw pkgs.hostapd pkgs.dnsmasq pkgs.iptables pkgs.procps pkgs.coreutils pkgs.gawk ]}
    ip=$(ip -4 -o addr show dev eth1 | awk '{ print $4 }')
    ip netns add ap; ip netns add noroute
    iw phy phy0 set netns name ap
    iw phy phy2 set netns name noroute
    ip link set eth1 netns ap
    ip -n ap addr add "$ip" dev eth1; ip -n ap link set eth1 up; ip -n ap link set lo up
    ip -n ap addr add 10.0.0.1/24 dev wlan0; ip -n ap link set wlan0 up
    ip -n noroute addr add 10.0.1.1/24 dev wlan2; ip -n noroute link set wlan2 up
    ip netns exec ap sysctl -w net.ipv4.ip_forward=1
    ip netns exec ap iptables -t nat -A POSTROUTING -o eth1 -j MASQUERADE
    printf 'interface=wlan0\ndriver=nl80211\nssid=Casa\nhw_mode=g\nchannel=1\nwpa=2\nwpa_key_mgmt=WPA-PSK\nrsn_pairwise=CCMP\nwpa_passphrase=la clave secreta\n' > /run/hostapd-casa.conf
    printf 'interface=wlan2\ndriver=nl80211\nssid=Sin Ruta\nhw_mode=g\nchannel=6\n' > /run/hostapd-sinruta.conf
    ip netns exec ap hostapd -B /run/hostapd-casa.conf
    ip netns exec noroute hostapd -B /run/hostapd-sinruta.conf
    ip netns exec ap dnsmasq --interface=wlan0 --bind-interfaces --port=0 --no-resolv --dhcp-range=10.0.0.10,10.0.0.50,12h --dhcp-leasefile=/run/dnsmasq-ap.leases --pid-file=/run/dnsmasq-ap.pid
    ip netns exec noroute dnsmasq --interface=wlan2 --bind-interfaces --port=0 --no-resolv --dhcp-range=10.0.1.10,10.0.1.50,12h --dhcp-option=3 --dhcp-leasefile=/run/dnsmasq-noroute.leases --pid-file=/run/dnsmasq-noroute.pid
  '';
in
pkgs.testers.runNixOSTest {
  name = "golem-setup-vm${lib.optionalString (variant != "main") "-${variant}"}";
  node.pkgsReadOnly = false;
  node.specialArgs = m.specialArgs;
  globalTimeout = 5400;

  nodes.upstream = { ... }: {
    nix.enable = true;
    nix.settings.experimental-features = [ "nix-command" ];
    services.nginx = {
      enable = true;
      virtualHosts."upstream" = {
        default = true;
        root = cache;
        locations."= /paths.txt".alias = "/var/lib/golem-test/paths.txt";
        locations."= /mode.txt".alias = "/var/lib/golem-test/mode.txt";
        locations."/".extraConfig = "limit_rate ${rate};";
      };
      virtualHosts."cache.test" = {
        onlySSL = true; sslCertificate = "${certs}/cert.pem"; sslCertificateKey = "${certs}/key.pem";
        root = cache;
      };
      virtualHosts."github.test" = {
        onlySSL = true; sslCertificate = "${certs}/cert.pem"; sslCertificateKey = "${certs}/key.pem";
        listen = [ { addr = "0.0.0.0"; port = 8443; ssl = true; } ];
        locations."/".return = "200 'github'";
      };
    };
    services.chrony = { enable = true; extraConfig = "allow all\nlocal stratum 8\n"; };
    networking.firewall.allowedTCPPorts = [ 80 443 8443 ];
    networking.firewall.allowedUDPPorts = [ 123 ];
    system.extraDependencies = [ pkgs.bash pkgs.coreutils ];
    systemd.tmpfiles.rules = [ "d /var/lib/golem-test 0755 root root -" "d ${cache} 0755 root root -" ];
  };

  nodes.machine = { config, nodes, ... }: {
    imports = m.modules;
    standard.setup.screen.enable = true;
    standard.setup.notBefore = 1796465000;
    standard.machine.updateCommand = lib.mkForce standIn;
    virtualisation.writableStoreUseTmpfs = false;   # what was downloaded survives crash()
    virtualisation.graphics = false;
    virtualisation.qemu.options = [ "-vga none" "-device virtio-gpu-pci" ];
    virtualisation.forwardPorts = lib.mkForce [ ];
    virtualisation.emptyDiskImages = [ 64 ];        # the "memory stick" (usb-stick)
    virtualisation.memorySize = if variant == "2gb" then 2048 else 4096;
    # Room for every subtest's downloads (the store's writable layer is on
    # this disk); 1 GiB left less than the 512 MiB below which a failed
    # build counts as a full disk (run.sh, classify).
    virtualisation.diskSize = 8192;
    # The machine's network is the test's cable (eth1, its address set by the
    # test framework) — or, in the Wi-Fi variant, its radio. eth0 is QEMU's
    # user network, the test driver's and no internet: left to
    # NetworkManager it would be a wired connection "without internet", a
    # case none of these subtests is. And NetworkManager left alone with
    # eth1 would start DHCP on it and could take the test's address away.
    networking.networkmanager.unmanaged = [ "eth0" "eth1" ] ++ lib.optionals wifi [ "wlan0" "wlan2" ];
    # A computer's clock: test VMs turn timesyncd off (they take the host's
    # time); a Standard install has it, and clock-ntp needs it.
    services.timesyncd.enable = lib.mkForce true;
    networking.hostName = lib.mkForce "machine";
    boot.consoleLogLevel = lib.mkForce 3;           # the screen is read from tty1: no kernel lines over it
    networking.extraHosts = "${nodes.upstream.networking.primaryIPAddress} cache.test github.test upstream";
    networking.timeServers = lib.mkForce [ "upstream" ];
    security.pki.certificateFiles = [ "${certs}/ca.pem" ];
    environment.systemPackages = [ pkgs.util-linux pkgs.iptables ] ++ lib.optional wifi pkgs.bpftrace;
    # The internet is the upstream (and what was cut, the test says).
    systemd.services.golem-setup.environment = {
      GOLEM_SETUP_CACHE_URL = "https://cache.test";
      GOLEM_SETUP_CACHE_HTTP = "http://upstream";
      GOLEM_SETUP_GITHUB_URL = "https://github.test:8443";
      GOLEM_SETUP_PROFILE = "/var/lib/golem-test/profile";
      GOLEM_SETUP_GITHUB_WAIT = "90";
    };
    systemd.services.golem-setup-build.environment.GOLEM_SETUP_PROFILE = "/var/lib/golem-test/profile";
    # The installer's doing, once: the pending file and the owner's language.
    systemd.services.golem-test-seed = {
      wantedBy = [ "multi-user.target" ];
      before = [ "golem-setup.service" "golem-setup-finished.service" ];
      after = [ "local-fs.target" ];
      unitConfig.ConditionPathExists = "!/var/lib/golem-test/seeded";
      serviceConfig.Type = "oneshot";
      script = ''
        mkdir -p /var/lib/golem /var/lib/golem-test
        : > /var/lib/golem/first-boot.pending
        # (Both named: install -d leaves a parent it creates root's.)
        install -d -o ${owner} ${home}/.config ${home}/.config/golem
        echo '{ "language": "es_MX.UTF-8" }' > ${home}/.config/golem/settings.json
        chown ${owner} ${home}/.config/golem/settings.json
        : > /var/lib/golem-test/seeded
      '';
    };
    # What a subtest asks to be cut at the next start, before the screen.
    # (The wifi variant.)
    boot.kernelModules = lib.mkIf wifi [ "mac80211_hwsim" ];
    boot.extraModprobeConfig = lib.mkIf wifi "options mac80211_hwsim radios=3";
    # NetworkManager's Wi-Fi is wpa_supplicant, which every test VM has turned
    # off (qemu-vm.nix: networking.wireless.enable = mkVMOverride false, at
    # priority 10); a Standard install has it. Without it the radio is
    # "unavailable" and the screen rightly says there is no Wi-Fi.
    networking.wireless.enable = lib.mkIf wifi (lib.mkOverride 5 true);
    systemd.services.golem-test-access-points = lib.mkIf wifi {
      wantedBy = [ "multi-user.target" ];
      after = [ "network-addresses-eth1.service" "systemd-modules-load.service" ];
      wants = [ "network-addresses-eth1.service" ];
      serviceConfig = { Type = "oneshot"; RemainAfterExit = true; ExecStart = accessPoints; };
    };
    systemd.services.golem-test-execsnoop = lib.mkIf wifi {
      wantedBy = [ "multi-user.target" ];
      before = [ "golem-setup.service" ];
      # (Appended: the next start's own run must not wipe what the screen's
      # start logged.)
      # Every program started, its whole command line: bpftrace on the exec
      # tracepoint, one line each as it comes. (bcc's execsnoop cannot run
      # here: it compiles against the kernel's headers, and a NixOS kernel
      # has neither kheaders nor its build tree — "Unable to find kernel
      # headers".) Its folder made here: at the first start nothing has made
      # it yet.
      script = ''
        mkdir -p /var/lib/golem-test
        exec ${pkgs.bpftrace}/bin/bpftrace -B line -e 'tracepoint:syscalls:sys_enter_execve { printf("%s: ", comm); join(args.argv); }' >> /var/lib/golem-test/execsnoop.log 2>&1
      '';
    };
    systemd.services.golem-test-cut = {
      wantedBy = [ "multi-user.target" ];
      before = [ "golem-setup.service" ];
      after = [ "network-pre.target" "firewall.service" ];
      serviceConfig.Type = "oneshot";
      path = [ pkgs.iptables ];
      # (NTP is cut at the upstream instead — its chronyd stopped: timesyncd
      # starts long before this unit could, and would win the race.)
      script = ''
        if [ -e /var/lib/golem-test/block-github ]; then
          for t in iptables ip6tables; do $t -I OUTPUT -p tcp --dport 8443 -j REJECT --reject-with tcp-reset; done
        fi
      '';
    };
  };

  testScript = ''
    import base64, os, re, time
    from datetime import timedelta

    upstream.start()
    upstream.wait_for_unit("nginx.service")
    upstream.wait_for_open_port(80)

    def new_paths(mode="ok"):
        # New random content: the machine must really download it — signed
        # and published in the upstream's cache. And what the stand-in for
        # `update` does this time.
        upstream.succeed(f"nix-build --no-out-link -E 'import ${randomPaths} \"{time.time_ns()}\"' > /var/lib/golem-test/paths.txt")
        upstream.succeed(
            "nix store sign --key-file ${keys}/secret $(cat /var/lib/golem-test/paths.txt) && "
            "nix copy --no-check-sigs --to 'file://${cache}?compression=none' $(cat /var/lib/golem-test/paths.txt)"
        )
        upstream.succeed(f"echo {mode} > /var/lib/golem-test/mode.txt")

    def tty():
        """tty1 as the person reads it. /dev/vcsu1 is the screen in Unicode;
        the driver's get_tty_text reads /dev/vcs1, the console font's glyph
        numbers, where "está" or "Batería" never match. Rows and columns from
        /dev/vcsa1's head."""
        raw = base64.b64decode(machine.succeed("{ head -c 4 /dev/vcsa1; cat /dev/vcsu1; } | base64 -w0"))
        text = raw[4:].decode("utf-32-le", errors="replace")
        cols = len(text) // raw[0] if raw[0] else 80
        return "\n".join(text[i:i + cols].rstrip() for i in range(0, len(text), cols))

    def screen(regexp, timeout=600, every=2.0):
        """Waits until tty1 shows regexp; what it shows then."""
        deadline = time.time() + timeout
        while True:
            text = tty()
            if re.search(regexp, text):
                return text
            if time.time() >= deadline:
                raise Exception(f"tty1 never showed /{regexp}/ in {timeout} s; it shows:\n{text}")
            time.sleep(every)

    def inhibitor():
        """What the screen's inhibitor holds back (logind lists it in its own
        order — sleep:idle:…, not as asked)."""
        for line in machine.succeed("systemd-inhibit --list --no-legend --no-pager").splitlines():
            if "Finishing the installation" in line:
                return set(next(w for w in line.split() if "sleep" in w).split(":"))
        return set()

    def boot(qemu_opts=""):
        """The next start, with options of QEMU's own (a clock in 2009)."""
        os.environ["QEMU_OPTS"] = qemu_opts
        machine.start()
        os.environ["QEMU_OPTS"] = ""

    def again(mode="ok", cut=()):
        """From a running machine: back to "just installed", then off. (A new
        install has no date saved by timesyncd either — stopped first: it
        saves the date again as it stops.)"""
        new_paths(mode)
        machine.succeed(
            "systemctl stop systemd-timesyncd.service; "
            "rm -rf /var/lib/golem/first-boot.built /var/lib/golem/setup.* /var/lib/golem/setup "
            "/var/lib/golem-test/block-* /var/lib/golem-test/calls /var/lib/golem-test/profile "
            "/var/lib/systemd/timesync/clock /var/lib/private/systemd/timesync/clock; "
            ": > /var/lib/golem/first-boot.pending"
        )
        for c in cut:
            machine.succeed(f"touch /var/lib/golem-test/block-{c}")
        machine.shutdown()

    def finishes(timeout=1200):
        """The screen says "Listo", with the pending file gone, and restarts by
        itself (the VM stops: -no-reboot). Every bar read on the way never
        went back."""
        seen = []
        deadline = time.time() + timeout
        while time.time() < deadline:
            text = tty()
            p = re.findall(r"(\d+)%", text)
            if p:
                seen.append(int(p[-1]))
            if "Listo" in text:
                break
            time.sleep(2)
        assert "Listo" in tty(), f"never finished: {tty()}"
        assert seen == sorted(seen), f"the bar went back: {seen}"
        machine.succeed("test ! -e /var/lib/golem/first-boot.pending")
        machine.wait_for_shutdown(timeout=timedelta(seconds=300))
        return seen

    def downloading():
        screen(r"Descargando \d+ de \d+ MB", timeout=600)

    def calls():
        return machine.succeed("cat /var/lib/golem-test/calls 2>/dev/null || true")

    def desktop_after():
        machine.start()
        machine.wait_for_unit("greetd.service", timeout=300)
        assert "no" in machine.succeed("systemctl show -p ConditionResult --value golem-setup.service"), "the screen ran again"
        machine.wait_until_succeeds("pgrep -u ${owner} -f '(^|/)\\.?Hyprland(-wrapped)?( |$)'", timeout=300)

    ${if wifi then ''
    with subtest("wifi: the list, the radio turned back on, a network with no route, a wrong password, the right one, done"):
        new_paths()
        machine.start()
        screen("Sin internet. Conecta un cable de red o elige una red Wi-Fi", timeout=300)
        screen("Casa", timeout=180)
        screen("Sin Ruta", timeout=60)
        # A radio switched off in software: the screen turns it back on. The
        # machine's own radio only — rfkill is not per network namespace, and
        # "block wifi" also switched off the access points' simulated radios,
        # which did not come back (as a laptop's key never reaches the
        # neighbours' routers).
        own = machine.succeed("cat /sys/class/net/wlan1/phy80211/rfkill*/index").strip()
        machine.succeed(f"rfkill block {own}")
        # …and "No Wi-Fi found" is never said of this machine meanwhile: the
        # list stays, and the radio, back on, is asked for its networks at once.
        deadline = time.time() + 20
        while time.time() < deadline:
            text = tty()
            assert "No se encontró Wi-Fi" not in text, text
            time.sleep(0.5)
        machine.wait_until_fails(f"rfkill list {own} | grep -q 'Soft blocked: yes'", timeout=60)
        # (A scan while it was off empties the list, and the screen says "no
        # Wi-Fi" until the next one: keys typed then are not the list's.)
        screen("Sin Ruta", timeout=120)
        # An access point that leads nowhere: named for what it is.
        machine.send_chars("sin\n")
        screen("pero sin internet", timeout=120)
        machine.send_chars("casa\n")
        screen("Contraseña de «Casa»", timeout=60)
        machine.send_chars("mal\n")
        screen("Esa contraseña no funcionó", timeout=120)
        machine.send_chars("la clave secreta\n")
        screen("Descargando", timeout=300)
        finishes()

    with subtest("wifi: the network is the owner's at the next start, its password root's alone and never on a command line"):
        machine.start()
        machine.wait_for_unit("multi-user.target", timeout=300)
        # The programs started while the screen ran (and this start's, until
        # now) — read first, the log stopped: the checks below put the
        # password on their own command lines.
        machine.succeed("systemctl stop golem-test-execsnoop.service")
        snoop = machine.succeed("cat /var/lib/golem-test/execsnoop.log")
        assert "nmcli" in snoop, "the exec log saw nothing"
        leaks = [line for line in snoop.splitlines() if "secreta" in line or " mal" in line]
        assert not leaks, f"a password was on a command line: {leaks[:5]}"
        files = machine.succeed("grep -l '^ssid=Casa$' /etc/NetworkManager/system-connections/*.nmconnection").split()
        assert len(files) == 1, files
        assert machine.succeed(f"stat -c '%a %U' {files[0]}").strip() == "600 root"
        machine.succeed(f"grep -qx 'psk=la clave secreta' {files[0]}")
        machine.succeed(f"grep -qx 'id=Casa' {files[0]}")
        machine.fail("grep -l 'psk=mal' /etc/NetworkManager/system-connections/*")
        machine.wait_until_succeeds("nmcli -t -f NAME connection show --active | grep -qx Casa", timeout=120)
    '' else if variant == "2gb" then ''
    with subtest("2 GB: a build that runs out of memory: the screen survives, one build at a time, done"):
        new_paths("hog")
        machine.start()
        screen("Terminando de instalar")
        finishes(timeout=1800)
        machine.start()
        machine.wait_for_unit("multi-user.target", timeout=300)
        # The try that ran out of memory, as the screen classed it — from its
        # unit's Result=oom-kill, systemd's own word for a kill by the kernel
        # or by oomd (most likely oomd here: the kernel logged no OOM of its
        # own, and the hog fills the zram past oomd's SwapUsedLimit in
        # seconds). No log line on this machine names the kill: Standard
        # starts with systemd.log_level=0, which PID 1 and oomd both obey.
        out = machine.succeed("journalctl -b -1 -u golem-setup --no-pager")
        assert re.search(r"the try ended: exit \d+ — oom.*?try \d+: r1, one build at a time", out, re.S), out[-2000:]
        assert "max-jobs = 1" in calls(), calls()
        assert machine.succeed("journalctl -b -1 -u golem-setup --no-pager | grep -c 'started again' || true").strip() in ("", "0"), "the screen itself was killed"
        machine.succeed("journalctl -b -1 --no-pager | grep -q -i 'swap' || true")
    '' else ''
    with subtest("golden: the screen in Spanish, Plymouth gone, the desktop held, the bar never back, the restart by itself"):
        new_paths()
        machine.start()
        screen("Terminando de instalar", timeout=300)
        screen("Ya casi está. No apagues la computadora.")
        machine.fail("plymouth --ping")
        assert machine.execute("systemctl is-active greetd.service")[1].strip() != "active", "the desktop started under the screen"
        machine.succeed("test -e /run/golem-setup/active")
        downloading()
        seen = finishes()
        assert max(seen) >= 85, seen
        assert "--converge NEED_CACHE=published" in calls(), calls()
        assert "stalled-download-timeout = 90" in calls(), calls()

    with subtest("normal-boot: no pending file: the screen is skipped, the desktop at once"):
        desktop_after()
        machine.fail("test -e /run/golem-setup/active")
        # (The screen's start, the one before this: nothing on its journal
        # about a file that is not there — no Wi-Fi list on a wired machine.)
        machine.fail("journalctl -b -1 -u golem-setup --no-pager | grep -i -E 'no existe el fichero|no such file'")

    with subtest("inhibitors and gates: on the charger the lid keeps building; the background jobs are held"):
        again()
        machine.start()
        downloading()
        assert inhibitor() == {"idle", "sleep", "handle-lid-switch"}, inhibitor()
        for unit in ("golem-autoupdate", "nix-gc", "golem-store-check", "seam-update"):
            machine.succeed(f"systemctl start {unit}.service || true")
            assert "no" in machine.succeed(f"systemctl show -p ConditionResult --value {unit}.service"), unit

    with subtest("kill-tui: the screen killed is back within a second, the build untouched"):
        build_pid = machine.succeed("systemctl show -p MainPID --value golem-setup-build.service").strip()
        # The screen is the orchestrator's child running screen.sh (by its
        # parent: a bare `pgrep -f screen.sh` also matches the test's own
        # shell, whose command line holds the pattern).
        main = machine.succeed("systemctl show -p MainPID --value golem-setup.service").strip()
        def tui():
            return machine.execute(f"pgrep -P {main} -f 'screen\\.sh$'")[1].split()
        before = tui()
        assert len(before) == 1, before
        machine.succeed(f"kill -KILL {before[0]}")
        machine.sleep(duration=timedelta(seconds=1.5))
        after = tui()
        assert len(after) == 1 and after != before, f"the screen is not back: {before} -> {after}"
        assert machine.succeed("systemctl show -p MainPID --value golem-setup-build.service").strip() == build_pid
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("no-network: no cable: the screen says so, stays, and goes on when the link is back"):
        again()
        machine.start()
        machine.block()
        screen("No se encontró Wi-Fi. Conecta un cable de red", timeout=300)
        machine.sleep(130)
        screen("ESC")                                   # the offer (decision 2)
        assert "Terminando de instalar" in tty()
        machine.unblock()
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("cable: a cable with no internet behind it: the cable is named (never «»), and it goes on when the internet is back"):
        # A cable to a router with no way out: QEMU's user network (eth0:
        # DHCP, nothing behind it), given to NetworkManager for this start
        # only; the test's own cable to the upstream (eth1) is pulled. This
        # machine has no Wi-Fi card: the router and the phone are the actions.
        machine.succeed("mkdir -p /etc/NetworkManager/conf.d && printf '[keyfile]\\nunmanaged-devices=interface-name:eth1\\n' > /etc/NetworkManager/conf.d/99-golem-test-cable.conf")
        again()
        machine.start()
        machine.block()
        text = screen("Conectada por cable, pero sin internet: revisa el router", timeout=300)
        assert "«»" not in text and "Wi-Fi «" not in text and "escribe para filtrar" not in text, text
        machine.succeed("rm -f /etc/NetworkManager/conf.d/99-golem-test-cable.conf")
        machine.unblock()
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("drop: a download refused half-way: it waits, says so, and goes on; what came down is not fetched again"):
        again()
        machine.start()
        downloading()
        # What came down: the paths nix holds as valid (one being downloaded
        # is already in /nix/store, and its .lock beside it).
        valid = "for p in $(${pkgs.curl}/bin/curl -sf http://upstream/paths.txt); do nix-store --check-validity $p 2>/dev/null && echo $p; done; true"
        machine.wait_until_succeeds(f"test -n \"$({valid})\"", timeout=600)
        had = machine.succeed(valid).split()
        assert 1 <= len(had) < 4, had
        # Refused over both families: "upstream" has an IPv6 address too
        # (the test network's /etc/hosts), and nix's downloads take it.
        machine.succeed("for t in iptables ip6tables; do $t -I OUTPUT -p tcp -d upstream -j REJECT --reject-with tcp-reset; done")
        screen("Esperando internet", timeout=300)
        machine.succeed("for t in iptables ip6tables; do $t -D OUTPUT -p tcp -d upstream -j REJECT --reject-with tcp-reset; done")
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)
        nixlog = machine.succeed("cat /var/lib/golem/setup/nix.log 2>/dev/null || true")
        for path in had:
            assert f"copying path '{path}'" not in nixlog, f"{path} was downloaded again"

    with subtest("stall: the link gone mid-download (a hang): the slow-or-stopped line within a minute"):
        again()
        machine.start()
        downloading()
        machine.block()
        screen("La conexión está muy lenta o detenida", timeout=120)
        machine.unblock()
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("reset: the power cut mid-download: the next start continues where it left off"):
        again()
        machine.start()
        downloading()
        machine.crash()
        machine.start()
        screen("Sigue donde quedó", timeout=300)
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("poweroff: a clean power-off mid-build (the long press): the same"):
        again()
        machine.start()
        downloading()
        machine.shutdown()
        machine.start()
        screen("Sigue donde quedó", timeout=300)
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("battery: the line at 41 %, the build stopped at 6 %, the charger resumes it; 4 % unplugged turns it off"):
        again()
        machine.start()
        machine.succeed("modprobe test_power ac_online=off usb_online=off battery_status=discharging battery_capacity=41")
        screen("Con batería \\(41 %\\)", timeout=300)
        deadline = time.time() + 30
        while inhibitor() != {"idle", "sleep"} and time.time() < deadline:
            time.sleep(2)
        assert inhibitor() == {"idle", "sleep"}, inhibitor()
        downloading()
        machine.succeed("echo 6 > /sys/module/test_power/parameters/battery_capacity")
        screen("Batería baja \\(6 %\\)", timeout=120)
        # (The build is a oneshot: "activating" while it runs, never "active".)
        build_state = "systemctl show -p ActiveState --value golem-setup-build.service | grep -qx"
        machine.wait_until_succeeds(f"{build_state} 'inactive\\|failed'", timeout=120)
        machine.succeed("echo on > /sys/module/test_power/parameters/ac_online; echo charging > /sys/module/test_power/parameters/battery_status")
        machine.wait_until_succeeds(f"{build_state} activating", timeout=120)
        machine.succeed("echo off > /sys/module/test_power/parameters/ac_online; echo discharging > /sys/module/test_power/parameters/battery_status; echo 4 > /sys/module/test_power/parameters/battery_capacity")
        screen("Se apaga para cuidar la batería", timeout=120)
        machine.wait_for_shutdown(timeout=timedelta(seconds=300))
        machine.start()
        machine.succeed("rmmod test_power || true")
        screen("Sigue donde quedó", timeout=300)
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("clock-ntp: a clock in 2009: set by NTP, then done"):
        # NTP answers once the screen is waiting for it (answering from the
        # start, timesyncd would set the clock before the screen looked).
        again()
        upstream.succeed("systemctl stop chronyd.service")
        boot(qemu_opts="-rtc base=2009-06-01")
        screen("Poniendo la hora", timeout=300)
        upstream.succeed("systemctl start chronyd.service")
        finishes()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)
        assert int(machine.succeed("date +%Y")) >= 2026
        out = machine.succeed("journalctl -b -1 -u golem-setup --no-pager")
        assert "the clock: set by NTP" in out, out[-2000:]

    with subtest("clock-http: a clock in 2009 with NTP blocked: a plain HTTP Date, forward only"):
        again()
        upstream.succeed("systemctl stop chronyd.service")
        boot(qemu_opts="-rtc base=2009-06-01")
        screen("Poniendo la hora", timeout=300)
        finishes()
        upstream.succeed("systemctl start chronyd.service")
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)
        out = machine.succeed("journalctl -b -1 -u golem-setup --no-pager")
        assert "from an HTTP Date" in out, out[-2000:]

    with subtest("github-down: GitHub unreachable, the cache answering: the version as installed (r2)"):
        again(cut=("github",))
        machine.start()
        screen("Esperando internet", timeout=600)
        finishes(timeout=1500)
        assert "--as-installed" in calls(), calls()
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("ladder: neither version builds: r1 twice, r2 twice, then the desktop — no restart loop"):
        again(mode="fail-all")
        machine.start()
        # (Up about 3 s before the screen ends and greetd takes the console.)
        screen("No se pudo terminar de instalar ahora", timeout=1200, every=0.3)
        machine.wait_for_unit("greetd.service", timeout=300)
        machine.succeed("test -e /var/lib/golem/setup.handed-over")
        machine.succeed("test -e /var/lib/golem/first-boot.pending")
        # …and the owner's desktop says so: the hand-over's notice, taken by
        # the session's notification server (its id, kept as "seen").
        machine.succeed("test -e /var/lib/golem-notices/setup-later")
        machine.wait_until_succeeds("grep -qxE '[0-9]+' ${home}/.local/state/golem/setup-later-seen", timeout=240)
        # The screen's tries (its worker's NIX_CONFIG): r1 twice, r2 twice. (The
        # background job the hand-over starts calls the stand-in too.)
        tries = [c for c in calls().splitlines() if "stalled-download-timeout = 90" in c]
        assert [t.split()[0] for t in tries] == ["--converge", "--converge", "--as-installed", "--as-installed"], calls()
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("greetd.service", timeout=300)
        assert "no" in machine.succeed("systemctl show -p ConditionResult --value golem-setup.service")
        machine.succeed("rm -f /var/lib/golem/setup.handed-over")

    with subtest("slowdisk: the build's writes at 2 MB/s: the screen still moves every second"):
        again()
        machine.start()
        machine.succeed("systemctl set-property --runtime golem-setup-build.service 'IOWriteBandwidthMax=/dev/vda 2M' 'IOReadBandwidthMax=/dev/vda 2M'")
        screen("Preparando|Descargando", timeout=600)
        # The screen keeps drawing what the build does: the frame changes
        # (the dots while it prepares, the megabytes as they come; at 96 KB/s
        # a megabyte takes up to 11 s).
        a = tty(); moved = False
        for _ in range(20):
            time.sleep(1)
            b = tty()
            if b != a or "Listo" in b:
                moved = True
                break
        assert moved, f"the screen did not move in 20 s: {a}"
        finishes(timeout=1800)
        machine.start(); machine.wait_for_unit("multi-user.target", timeout=300)

    with subtest("usb-stick: the installer's stick still in: it says so, and restarts only once it is out"):
        again()
        machine.start()
        machine.succeed("dd if=${medium} of=/dev/vdb bs=1M conv=fsync status=none && udevadm trigger --action=change /dev/vdb && udevadm settle")
        machine.succeed("test -e /dev/disk/by-label/STANDARD_INST")
        screen("Quita la memoria USB", timeout=1200)
        machine.sleep(5)
        assert machine.execute("true")[0] == 0, "it restarted with the stick in"
        machine.succeed("wipefs -a /dev/vdb && udevadm trigger --action=change /dev/vdb && udevadm settle")
        machine.wait_for_shutdown(timeout=timedelta(seconds=300))
    ''}
  '';
}
