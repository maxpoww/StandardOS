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
# THE GATE (when the dock's flake carries golem-gate — the pin, or
# `--override-input waverunner <launcher checkout>`): the owner's whole road,
# `ai on`, `ai download`, `ai "question"` — the gate starts the model through
# its unit, asks it, runs the tool the stand-in asks for (get_status, for real,
# as the owner) and prints the answer; the activity record is the owner's
# alone; the other account's gate cannot reach the model.
#
# WHAT IT DOES NOT COVER: the real llama-server (a stand-in plays it here, a
# few lines of Python that answer on the socket — a VM has no graphics card
# and the real model is 2.7 GB); the GPU's devices inside the seal; the
# real download from Hugging Face (a made-up model of a few bytes, from
# `shop`); the dock (the launcher's own tests).
{ pkgs, gate ? null }:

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
            body = json.loads(self.rfile.read(n) or b"{}")
            told = [m.get("content", "") for m in body.get("messages", []) if m.get("role") == "tool"]
            if not body.get("stream"):
                self.reply({"choices": [{"message": {"role": "assistant", "content": "a stand-in answer"}}]})
                return
            # Streamed, as the gate asks: first a call to get_status, then
            # an answer that quotes what the tool gave back.
            if told:
                delta = {"content": "a stand-in answer: " + told[-1][:300]}
            else:
                delta = {"tool_calls": [{"index": 0, "id": "c1", "type": "function",
                                         "function": {"name": "get_status", "arguments": "{}"}}]}
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for chunk in ({"choices": [{"delta": delta}]}, {"choices": [{"delta": {}, "finish_reason": "stop"}]}):
                self.wfile.write(("data: " + json.dumps(chunk) + "\n\n").encode())
            self.wfile.write(b"data: [DONE]\n\n")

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
      environment.systemPackages = [ pkgs.curl pkgs.jq pkgs.acl ] ++ pkgs.lib.optional (gate != null) gate;
      environment.etc."os-release".text = pkgs.lib.mkForce "NAME=StandardOS\nPRETTY_NAME=\"StandardOS check\"\n";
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

    with subtest("a model put in place by hand is taken when its fingerprint is right"):
        # (`shop` serves nothing now: this one is not downloaded.)
        computer.succeed(f"rm {MODELS}/tiny.gguf.verified && chmod 0600 {MODELS}/tiny.gguf")
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model-fetch.service"))
        computer.succeed(f"grep -qx ${builtins.hashString "sha256" tinyText} {MODELS}/tiny.gguf.verified")
        computer.succeed(f"stat -c '%a %U' {MODELS}/tiny.gguf | grep -x '644 root'")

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

    with subtest("root's hand-over follows no link the model user put at the socket's name (NX-7)"):
        hand_over = computer.succeed(
            "systemctl show -p ExecStartPost --value golem-model.service | grep -o '/nix/store/[^ ;]*golem-model-hand-over' | head -1"
        ).strip()
        assert hand_over, "the hand-over step is in the unit"
        computer.succeed("systemctl stop golem-model.service")
        computer.succeed("install -d -o golem-model -g golem-model -m 0755 /run/golem-model")
        # A link to ANOTHER socket passes the old `-S` wait (it follows links):
        # root then gave the system bus's socket to the owner, closed to all
        # others — no race needed.
        bus = "/run/dbus/system_bus_socket"
        before = computer.succeed(f"stat -c '%U %G %a' {bus}").strip()
        computer.succeed(f"runuser -u golem-model -- ln -s {bus} /run/golem-model/llama.sock")
        computer.succeed(hand_over)
        after = computer.succeed(f"stat -c '%U %G %a' {bus}").strip()
        assert after == before, f"the system bus's socket was changed: {before} -> {after}"
        computer.succeed("stat -c '%U' /run/golem-model/llama.sock | grep -x ana")
        computer.succeed("rm -rf /run/golem-model")
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model.service"))
        computer.succeed(f"stat -c '%U %a' {SOCK} | grep -x 'ana 600'")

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

    if ${if gate == null then "False" else "True"}:
        with subtest("the gate: off until the owner turns it on"):
            out = computer.fail(as_user("ana", "ai 'Which version am I on?' 2>&1"))
            assert "off" in out, out
            status = json.loads(computer.succeed(as_user("ana", "golem-gate status --json")))
            assert status["state"] == "off", status
            computer.succeed(as_user("ana", "ai on"))
            status = json.loads(computer.succeed(as_user("ana", "golem-gate status --json")))
            assert status["state"] == "running", status

        with subtest("the gate: the owner's question, a real tool, the answer"):
            computer.succeed(as_user("ana", "systemctl --no-ask-password stop golem-model.service"))
            status = json.loads(computer.succeed(as_user("ana", "golem-gate status --json")))
            assert status["state"] == "ready", status
            out = computer.succeed(as_user("ana", "ai 'Which version am I on?' 2>&1"))
            print(out)
            assert "StandardOS check" in out, out
            computer.succeed("systemctl is-active golem-model.service")
            lines = computer.succeed(as_user("ana", "golem-gate ask --json 'And the disk?'")).strip().splitlines()
            kinds = [json.loads(l)["kind"] for l in lines]
            assert kinds[0] == "tool" and kinds[-1] == "done" and "text" in kinds, kinds
            act = "/home/ana/.local/state/golem/ai-activity.jsonl"
            computer.succeed(f"stat -c '%U %a' {act} | grep -x 'ana 600'")
            record = json.loads(computer.succeed(f"tail -n 1 {act}"))
            assert record["asked"] == "And the disk?" and record["tools"][0]["name"] == "get_status", record

        with subtest("the gate: another account's gate cannot reach the model"):
            computer.succeed(as_user("bob", "mkdir -p ~/.config/golem && echo '{\"on\":true}' > ~/.config/golem/ai.json"))
            out = computer.fail(as_user("bob", "golem-gate ask --json 'hello'"))
            # (It cannot even see the model's file: not in the owner's way.)
            assert '"code":"not_downloaded"' in out or '"code":"unreachable"' in out, out

        with subtest("the gate: where it thinks — `ai use claude`, `ai use local`"):
            # (Said to the gate, not asked as a question: the activity record
            # does not grow.)
            act = "/home/ana/.local/state/golem/ai-activity.jsonl"
            before = computer.succeed(f"wc -l < {act}").strip()
            out = computer.succeed(as_user("ana", "ai use claude 2>&1"))
            assert "at Anthropic" in out, out
            status = json.loads(computer.succeed(as_user("ana", "golem-gate status --json")))
            assert status["provider"] == "claude" and status["state"] == "ready", status
            # No Claude Code on this computer: the question goes nowhere.
            out = computer.fail(as_user("ana", "golem-gate ask --json 'hello'"))
            assert '"code":"no_claude"' in out, out
            out = computer.succeed(as_user("ana", "ai use local 2>&1"))
            assert "Nothing leaves" in out, out
            status = json.loads(computer.succeed(as_user("ana", "golem-gate status --json")))
            assert status["provider"] == "local", status
            assert computer.succeed(f"wc -l < {act}").strip() == before, "`ai use` was asked as a question"

        with subtest("the gate: off stops the model"):
            computer.succeed(as_user("ana", "ai off"))
            computer.fail("systemctl is-active golem-model.service")
            computer.succeed(as_user("ana", "ai on"))
            computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model.service"))

    with subtest("only the owner stops it"):
        computer.fail(as_user("bob", "systemctl --no-ask-password stop golem-model.service"))
        computer.succeed("systemctl is-active golem-model.service")
        computer.succeed(as_user("ana", "systemctl --no-ask-password stop golem-model.service"))
        computer.fail("systemctl is-active golem-model.service")

    with subtest("after a restart the owner still reaches the model (the activation empties the ACL mask)"):
        computer.shutdown()
        computer.start()
        computer.wait_for_unit("multi-user.target")
        computer.succeed(as_user("ana", f"ls {MODELS}"))
        computer.fail(as_user("ana", "ls /var/lib/golem"))
        computer.fail(as_user("bob", f"ls {MODELS}"))
        computer.succeed(as_user("ana", "systemctl --no-ask-password start golem-model.service"))
        computer.succeed("systemctl is-active golem-model.service")
        computer.succeed(as_user("ana", "systemctl --no-ask-password stop golem-model.service"))
  '';
}
