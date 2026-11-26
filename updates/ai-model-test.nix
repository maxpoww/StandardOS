# updates/ai-model-test — ASK GOLEM's model, SEALED (system/Modular/base/ai.nix),
# on two real computers.
#
#   nix build .#checks.x86_64-linux.ai-model-vm
#
# `computer` has the AI on (standard.ai.enable), an owner (ana) and another
# account (bob); `shop` serves the model's file over http. What it proves:
#
#   - the model does not start before its file is here and verified;
#   - a download whose fingerprint does not match is THROWN AWAY (nothing is
#     left in the models' folder), and the right one is put in place, with a
#     line in Golem's diary;
#   - the OWNER starts and stops the download and the model without a
#     password; another account can do neither;
#   - the model's socket is the owner's (0600): the owner talks to it, the
#     other account cannot;
#   - from INSIDE the running model (the server in its unit reports what it
#     can reach): only a loopback network, no Internet socket at all, no
#     /home, not root's folder nor its secrets, nothing writable on the
#     system, not even the models' folder; it reads its model; it was told to
#     sleep when idle and to stay offline;
#   - the owner may pass through /var/lib/golem to the models (not list it);
#     the other account may not.
#
# WHAT IT DOES NOT COVER: the real llama-server (a stand-in plays it here, a
# few lines of Python that answer on the socket — a VM has no graphics card
# and the real model is 2.7 GB); the GPU's devices inside the seal; the
# real download from Hugging Face (a made-up model of a few bytes, from
# `shop`); the dock and the gate (the launcher's own tests).
{ pkgs }:

let
  tiny = pkgs.writeText "tiny.gguf" "GGUF: a made-up model, a few bytes long, for the check.\n";
  tinyText = builtins.readFile tiny;

  # Plays llama-server: takes its arguments, reports what it can reach from
  # inside the unit, then answers on the Unix socket it was given.
  standIn = pkgs.writeScript "llama-server-stand-in" ''
    #!${pkgs.python3}/bin/python3
    import http.server, json, os, socket, socketserver, sys

    args = sys.argv[1:]
    host = args[args.index("--host") + 1]
    model = args[args.index("-m") + 1]
    probes = {}

    def probe(name, fn):
        try:
            fn()
            probes[name] = "allowed"
        except Exception as e:
            probes[name] = "denied: " + type(e).__name__

    probe("read_model", lambda: open(model, "rb").read(4))
    probe("read_home", lambda: open("/home/ana/secret.txt").read())
    probe("list_home", lambda: os.listdir("/home/ana"))
    probe("list_golem", lambda: os.listdir("/var/lib/golem"))
    probe("read_golem_secret", lambda: open("/var/lib/golem/secrets/owner").read())
    probe("inet_socket", lambda: socket.socket(socket.AF_INET, socket.SOCK_STREAM))
    probe("inet6_socket", lambda: socket.socket(socket.AF_INET6, socket.SOCK_STREAM))
    probe("write_etc", lambda: open("/etc/golem-probe", "w").write("x"))
    probe("write_models", lambda: open(os.path.dirname(model) + "/probe", "w").write("x"))
    probe("write_var", lambda: open("/var/lib/probe", "w").write("x"))
    probe("write_cache", lambda: open(os.environ["XDG_CACHE_HOME"] + "/probe", "w").write("x"))
    report = {"probes": probes, "interfaces": sorted(os.listdir("/sys/class/net")), "argv": args, "uid": os.getuid()}
    print("PROBE " + json.dumps(report), flush=True)

    class Handler(http.server.BaseHTTPRequestHandler):
        def address_string(self):
            return "unix"

        def reply(self, obj):
            data = json.dumps(obj).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path == "/health":
                self.reply({"status": "ok"})
            else:
                self.send_error(404)

        def do_POST(self):
            n = int(self.headers.get("Content-Length", "0"))
            self.rfile.read(n)
            self.reply({"choices": [{"message": {"role": "assistant", "content": "a stand-in answer"}}]})

    class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
        daemon_threads = True

    if os.path.exists(host):
        os.unlink(host)
    Server(host, Handler).serve_forever()
  '';
in
pkgs.testers.runNixOSTest {
  name = "golem-ai-model";

  nodes.shop = { ... }: {
    networking.firewall.allowedTCPPorts = [ 80 ];
    systemd.tmpfiles.rules = [ "d /srv/www 0755 root root -" ];
    systemd.services.shop = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = "${pkgs.python3}/bin/python3 -m http.server 80 --directory /srv/www";
    };
  };

  nodes.computer = { lib, ... }: {
    imports = [
      ../system/Modular/base/ai.nix
      ../system/Modular/base/diary.nix
    ];
    options.standard.owner = lib.mkOption { type = lib.types.str; default = "ana"; };
    config = {
      standard.ai.enable = true;
      standard.ai.model = "tiny";
      standard.ai.catalogue.tiny = {
        name = "Tiny";
        file = "tiny.gguf";
        url = "http://shop/tiny.gguf";
        sha256 = builtins.hashString "sha256" tinyText;
        size = builtins.stringLength tinyText;
        args = [ "--reasoning" "off" ];
      };
      standard.ai.server = "${standIn}";
      standard.ai.fetchProtocols = "=http,https";

      users.users.ana = { isNormalUser = true; };
      users.users.bob = { isNormalUser = true; };
      environment.systemPackages = [ pkgs.curl pkgs.jq pkgs.acl ];
      # What an installed computer has in root's folder (machine/layout.nix),
      # and something private in the owner's home.
      systemd.tmpfiles.rules = [
        "d /var/lib/golem/secrets 0700 root root -"
        "f /var/lib/golem/secrets/owner 0600 root root - not-for-the-model"
        "f /home/ana/secret.txt 0600 ana users - private"
      ];
    };
  };

  testScript = ''
    import json

    MODELS = "/var/lib/golem/models"
    SOCK = "/run/golem-model/llama.sock"

    def as_user(who, cmd):
        return f"su - {who} -c {json.dumps(cmd)}"

    start_all()
    shop.wait_for_unit("shop.service")
    shop.wait_for_open_port(80)
    computer.wait_for_unit("multi-user.target")

    with subtest("the AI's pieces are there, and nothing runs"):
        facts = json.loads(computer.succeed("cat /etc/golem/ai.json"))
        assert facts["socket"] == SOCK, facts
        assert facts["model"]["path"] == f"{MODELS}/tiny.gguf", facts
        computer.succeed("command -v ai")
        computer.fail("systemctl is-active golem-model.service")
        computer.succeed(f"stat -c '%a %U' {MODELS} | grep -x '755 root'")
        computer.succeed("stat -c '%a' /var/lib/golem | grep -x 7.0")

    with subtest("the model does not start before its file is here and verified"):
        computer.fail(as_user("ana", "systemctl --no-ask-password start golem-model.service"))

    with subtest("another account may not ask for the download"):
        out = computer.fail(as_user("bob", "systemctl --no-ask-password start golem-model-fetch.service 2>&1"))
        print(out)

    with subtest("a file that does not match its fingerprint is thrown away"):
        shop.succeed("echo 'not the model' > /srv/www/tiny.gguf")
        computer.fail(as_user("ana", "systemctl --no-ask-password start golem-model-fetch.service"))
        computer.succeed(f"test ! -e {MODELS}/tiny.gguf")
        computer.succeed(f"test ! -e {MODELS}/tiny.gguf.verified")
        computer.succeed(f"test ! -e {MODELS}/.partial/tiny.gguf")
        computer.succeed("grep -F 'did not match its fingerprint' /var/lib/golem-diary/diary.jsonl")

    with subtest("the right file is downloaded by the owner, verified and put in place"):
        shop.succeed("cp ${tiny} /srv/www/tiny.gguf")
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model-fetch.service"))
        computer.succeed(f"cmp {MODELS}/tiny.gguf ${tiny}")
        computer.succeed(f"stat -c '%a %U' {MODELS}/tiny.gguf | grep -x '644 root'")
        computer.succeed("grep -F 'Downloaded the AI model' /var/lib/golem-diary/diary.jsonl")
        # (A second ask finds it there and fetches nothing.)
        shop.succeed("rm /srv/www/tiny.gguf")
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model-fetch.service"))

    with subtest("the owner passes through /var/lib/golem to the models; nobody else does"):
        computer.succeed(as_user("ana", f"ls {MODELS}"))
        computer.fail(as_user("ana", "ls /var/lib/golem"))
        computer.fail(as_user("ana", "cat /var/lib/golem/secrets/owner"))
        computer.fail(as_user("ana", f"touch {MODELS}/mine"))
        computer.fail(as_user("bob", f"ls {MODELS}"))

    with subtest("another account may not start the model"):
        computer.fail(as_user("bob", "systemctl --no-ask-password start golem-model.service"))
        computer.fail("systemctl is-active golem-model.service")

    with subtest("the owner starts it without a password; the socket is the owner's alone"):
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model.service"))
        computer.succeed("systemctl is-active golem-model.service")
        computer.succeed(f"stat -c '%U %a' {SOCK} | grep -x 'ana 600'")
        computer.succeed(as_user("ana", f"curl -sf --unix-socket {SOCK} http://localhost/health") + " | grep -q ok")
        computer.succeed(f"curl -sf --unix-socket {SOCK} http://localhost/v1/chat/completions -d '{{}}' | grep -q 'stand-in'")
        computer.fail(as_user("bob", f"curl -sf --unix-socket {SOCK} http://localhost/health"))

    with subtest("from inside the model: no network, no home, nothing writable"):
        line = computer.succeed("journalctl -u golem-model.service -o cat | grep '^PROBE '").strip().splitlines()[-1]
        report = json.loads(line.split("PROBE ", 1)[1])
        print(json.dumps(report, indent=1))
        assert report["interfaces"] == ["lo"], report["interfaces"]
        assert report["probes"]["read_model"] == "allowed", report
        # (Its one writable place: the shader cache.)
        assert report["probes"]["write_cache"] == "allowed", report
        computer.succeed("stat -c '%U %a' /var/cache/golem-model | grep -x 'golem-model 700'")
        for what in ("read_home", "list_home", "list_golem", "read_golem_secret", "inet_socket",
                     "inet6_socket", "write_etc", "write_models", "write_var"):
            assert report["probes"][what].startswith("denied"), (what, report["probes"][what])
        assert report["uid"] != 0, report
        argv = report["argv"]
        for flag in ("--sleep-idle-seconds", "--offline", "--jinja"):
            assert flag in argv, (flag, argv)
        assert argv[argv.index("--reasoning") + 1] == "off", argv
        user = computer.succeed("systemctl show -p User --value golem-model.service").strip()
        assert user == "golem-model", user

    with subtest("only the owner stops it"):
        computer.fail(as_user("bob", "systemctl --no-ask-password stop golem-model.service"))
        computer.succeed("systemctl is-active golem-model.service")
        computer.succeed(as_user("ana", "systemctl --no-ask-password stop golem-model.service"))
        computer.fail("systemctl is-active golem-model.service")
  '';
}
