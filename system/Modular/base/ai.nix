# base/ai — ASK GOLEM's machine half (A1 of the build plan): the model, sealed.
#
# OFF BY DEFAULT. `standard.ai.enable = true;` puts the pieces on the machine;
# none of them runs until the owner asks, and the owner's own switch
# (Controls → AI, `ai on`) is a second yes. The model thinks, Golem acts: the
# model never gets the keys.
#
#   golem-model.service        llama-server (the Vulkan build) as a system user
#                              of its own. NO NETWORK (a private one with only
#                              a loopback), NO VIEW OF /home or /root, the
#                              whole system read-only, no capabilities, only
#                              Unix sockets. It listens on ONE socket,
#                              /run/golem-model/llama.sock, which is handed to
#                              the owner (mode 0600: the owner and root talk to
#                              it, nobody else). Started only when asked; after
#                              `idleSeconds` without a question it unloads the
#                              model (--sleep-idle-seconds) and wakes on the
#                              next one.
#   golem-model-fetch.service  root's download of the chosen model into
#                              /var/lib/golem/models, verified against the
#                              catalogue's sha256 before it is put in place (a
#                              file that does not match is thrown away). A
#                              download is asked for like an install.
#   ai-models.json             THE CATALOGUE: each model with its file, where it
#                              comes from, its size and its fingerprint. Our
#                              own question set (launcher tools/ai-eval) decides
#                              what is in it: Qwen3.5 4B, thinking off, 25 of 25
#                              on a laptop's built-in graphics (2026-11-25).
#   /etc/golem/ai.json         what the owner's programs read (the gate, the
#                              dock): the model, the socket, the units.
#   ai "question"              the answer in the terminal (golem-gate, from the
#                              dock's workspace); `ai on|off|download`, `ai`;
#                              `ai use local|claude` — where it thinks (the
#                              owner's choice: Claude is asked through the
#                              owner's own Claude Code, at Anthropic).
#
# The owner starts, stops and downloads WITHOUT A PASSWORD: polkit opens these
# two units to the owner alone (start and stop), as `update hold` opens its
# two (desktop/care.nix). Nothing else of root's is reachable from here.
#
#   nix build .#checks.x86_64-linux.ai-model-vm   (updates/ai-model-test.nix)
{ config, lib, pkgs, ... }:

let
  cfg = config.standard.ai;
  owner = config.standard.owner;
  model = cfg.catalogue.${cfg.model};
  modelsDir = "/var/lib/golem/models";
  socket = "/run/golem-model/llama.sock";
  modelPath = "${modelsDir}/${model.file}";
  # (A machine that imports this without the diary keeps none.)
  hasDiary = config.standard ? diary;
  diaryLine = line: lib.optionalString hasDiary "${line} || true";

  # What the owner's programs read: no secret in it, world-readable.
  facts = pkgs.writeText "golem-ai.json" (builtins.toJSON {
    version = 1;
    model = {
      id = cfg.model;
      inherit (model) name file size sha256;
      path = modelPath;
    };
    inherit socket;
    models_dir = modelsDir;
    units = { model = "golem-model.service"; fetch = "golem-model-fetch.service"; };
  });

  # After the server started, AS ITS OWN USER: wait for its socket and close
  # it to everyone but that user (UMask 0077 made it so already; 0600 says
  # it). Until it is handed over nobody else can connect.
  socketReady = pkgs.writeShellScript "golem-model-socket-ready" ''
    export PATH=${lib.makeBinPath [ pkgs.coreutils ]}
    i=0
    while [ ! -S ${socket} ]; do
      i=$((i + 1))
      [ "$i" -gt 2400 ] && { echo "golem-model: the server never opened its socket" >&2; exit 1; }
      sleep 0.1
    done
    chmod 0600 ${socket}
  '';

  # Root, then: the socket handed to the owner — and nothing else. Its folder
  # is the model user's, so what stands at the socket's name may be a link
  # that user put there: `chown -h` changes a link itself, never what it
  # points at, and root does no chmod at all (NX-7, the night audit: root's
  # chown and chmod followed links — a model user taken over could have made
  # /etc/shadow the owner's).
  handOver = pkgs.writeShellScript "golem-model-hand-over" ''
    export PATH=${lib.makeBinPath [ pkgs.coreutils ]}
    chown -h ${owner}:root ${socket}
  '';

  fetch = pkgs.writeShellScript "golem-model-fetch" ''
    set -eu
    export PATH=${lib.makeBinPath ([ pkgs.coreutils pkgs.curl ] ++ lib.optional hasDiary config.standard.diary.command)}
    name=${lib.escapeShellArg model.name}
    dir=${modelsDir}
    file=${lib.escapeShellArg modelPath}
    part="$dir/.partial/"${lib.escapeShellArg model.file}
    want=${model.sha256}
    if [ -f "$file" ] && [ "$(cat "$file.verified" 2>/dev/null || true)" = "$want" ]; then
      echo "golem-model-fetch: ${model.file} is here and verified"
      exit 0
    fi
    # A file root put here by hand (a copy from another computer, from a
    # stick) is taken when its fingerprint is right: nothing to download.
    if [ -f "$file" ] && [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$want" ]; then
      chown root:root "$file"
      chmod 0644 "$file"
      echo "$want" > "$file.verified"
      chmod 0644 "$file.verified"
      echo "golem-model-fetch: ${model.file} was here already; its fingerprint is right"
      exit 0
    fi
    install -d -m 0755 -o root -g root "$dir/.partial"
    rm -f "$file" "$file.verified"
    # (--continue-at -: a download cut short goes on where it stopped; the
    # fingerprint below is what decides, whatever was resumed.)
    curl --fail --location --silent --show-error \
      --proto ${lib.escapeShellArg cfg.fetchProtocols} --proto-redir ${lib.escapeShellArg cfg.fetchProtocols} \
      --retry 5 --retry-delay 5 --connect-timeout 30 \
      --continue-at - --output "$part" ${lib.escapeShellArg model.url}
    got=$(sha256sum "$part" | cut -d' ' -f1)
    if [ "$got" != "$want" ]; then
      rm -f "$part"
      echo "golem-model-fetch: ${model.file} does not match its fingerprint ($got, not $want); thrown away" >&2
      ${diaryLine ''golem-diary "The AI model {0} did not match its fingerprint and was thrown away" "$name" -- job=other who=you ok=no''}
      exit 1
    fi
    chmod 0644 "$part"
    mv -f "$part" "$file"
    echo "$want" > "$file.verified"
    chmod 0644 "$file.verified"
    ${diaryLine ''golem-diary "Downloaded the AI model {0}" "$name" -- job=other who=you''}
  '';

  # The owner's word for it. The gate (golem-gate) comes with the dock.
  ai = pkgs.writeShellScriptBin "ai" ''
    if ! command -v golem-gate >/dev/null 2>&1; then
      echo "ai: the gate (golem-gate) is not on this computer." >&2
      exit 1
    fi
    case "''${1:-}" in
      "") exec golem-gate status ;;
      on | off | status) exec golem-gate "$1" ;;
      download) exec golem-gate fetch ;;
      # (Where it thinks: said to the gate, not asked as a question.)
      use) shift; exec golem-gate use "$@" ;;
      -h | --help)
        echo "ai \"question\"   the answer"
        echo "ai on | off      Ask Golem on or off (Controls → AI)"
        echo "ai use local     answers made on this computer: nothing leaves it"
        echo "ai use claude    answers made by Claude, at Anthropic, through your Claude Code"
        echo "ai download      download the model"
        echo "ai               what the AI is doing"
        exit 0 ;;
      *) exec golem-gate ask -- "$*" ;;
    esac
  '';

  units = [ "golem-model.service" "golem-model-fetch.service" ];
in
{
  options.standard.ai = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Ask Golem: the local model's service, its download, the `ai` command.
        Nothing runs until the owner asks; the owner's switch in Controls → AI
        is a second yes. The model runs on this computer and nothing leaves
        it, unless the owner chooses Claude (`ai use claude`, Controls → AI →
        Where it thinks), which is asked through the owner's own Claude Code.
      '';
    };
    model = lib.mkOption {
      type = lib.types.str;
      default = "qwen3.5-4b";
      description = "Which model of the catalogue (ai-models.json) is downloaded and run.";
    };
    idleSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 120;
      description = "After this many seconds without a question the model is unloaded (it wakes on the next one).";
    };
    catalogue = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = lib.importJSON ./ai-models.json;
      internal = true;
      description = "The models Standard offers, each with its file, URL, size and sha256 (ai-models.json).";
    };
    server = lib.mkOption {
      type = lib.types.str;
      default = "${pkgs.llama-cpp-vulkan}/bin/llama-server";
      defaultText = lib.literalExpression ''"''${pkgs.llama-cpp-vulkan}/bin/llama-server"'';
      internal = true;
      description = "The server program (llama.cpp's, the Vulkan build). The VM check puts a stand-in here.";
    };
    fetchProtocols = lib.mkOption {
      type = lib.types.str;
      default = "=https";
      internal = true;
      description = "curl --proto for the download (the VM check serves its made-up model over http).";
    };
    socket = lib.mkOption {
      type = lib.types.str;
      default = socket;
      readOnly = true;
      description = "Where the model listens: a Unix socket only the owner may open.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = cfg.catalogue ? ${cfg.model};
      message = "standard.ai.model: ${cfg.model} is not in the catalogue (${lib.concatStringsSep ", " (builtins.attrNames cfg.catalogue)})";
    }];

    users.users.golem-model = {
      isSystemUser = true;
      group = "golem-model";
      description = "Golem's model (Ask Golem)";
    };
    users.groups.golem-model = { };

    environment.etc."golem/ai.json".source = facts;
    environment.systemPackages = [ ai ];

    # /var/lib/golem is root's alone (0700: the owner's secrets are in it).
    # The model's user and the owner may PASS THROUGH it, by name, to the
    # models' folder (they cannot list it); as the diary lets the owner in.
    systemd.tmpfiles.rules = [
      "d /var/lib/golem 0700 root root -"
      # (The mask is said too: every activation runs `install -d -m 0700` on
      # this folder (users.nix), which empties the mask, and `a+` alone keeps
      # an existing mask — after the first restart nobody passed through any
      # more; found on the dev box, 2026-11-26.)
      "a+ /var/lib/golem - - - - u:golem-model:--x,u:${owner}:--x,m::--x"
      "d ${modelsDir} 0755 root root -"
    ];

    systemd.services.golem-model = {
      description = "Golem's model: the local AI, sealed (Ask Golem)";
      # Nobody starts it at boot: the owner's first question does.
      restartIfChanged = false;
      unitConfig.AssertPathExists = "${modelPath}.verified";
      serviceConfig = {
        ExecStart = lib.escapeShellArgs ([
          cfg.server
          "-m" modelPath
          "--host" socket
          "--alias" cfg.model
          "--jinja"
          "-ngl" "99"
          "--sleep-idle-seconds" (toString cfg.idleSeconds)
          "--no-ui"
          "--offline"
        ] ++ (model.args or [ ]));
        ExecStartPost = [ "${socketReady}" "+${handOver}" ];
        TimeoutStartSec = 300;
        User = "golem-model";
        Group = "golem-model";
        # The graphics card (Vulkan): the render node, and NVIDIA's devices
        # where there are some. Nothing else of /dev.
        SupplementaryGroups = [ "render" "video" ];
        DevicePolicy = "closed";
        DeviceAllow = [ "char-drm rw" "char-nvidia-frontend rw" "char-nvidia-uvm rw" ];
        RuntimeDirectory = "golem-model";
        RuntimeDirectoryMode = "0755";
        UMask = "0077";
        # Its one writable place: the graphics driver's shader cache (else
        # every start compiles the shaders again).
        CacheDirectory = "golem-model";
        CacheDirectoryMode = "0700";
        Environment = [ "HOME=/var/empty" "LLAMA_OFFLINE=1" "XDG_CACHE_HOME=/var/cache/golem-model" ];
        # THE SEAL.
        PrivateNetwork = true;
        RestrictAddressFamilies = [ "AF_UNIX" ];
        IPAddressDeny = "any";
        ProtectHome = true;
        ProtectSystem = "strict";
        PrivateTmp = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        AmbientCapabilities = "";
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        ProtectProc = "invisible";
        PrivateUsers = false; # (the render group must stay a real group)
        RemoveIPC = true;
        SystemCallArchitectures = "native";
      };
    };

    systemd.services.golem-model-fetch = {
      description = "Download Golem's model and check its fingerprint (Ask Golem)";
      restartIfChanged = false;
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = fetch;
        # (Root's, but it writes only the models' folder.)
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ modelsDir "-/var/lib/golem-diary" ];
        PrivateTmp = true;
        NoNewPrivileges = true;
      };
    };

    # Only the owner, only these two units, only start and stop.
    security.polkit.enable = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            ${builtins.toJSON units}.indexOf(action.lookup("unit")) >= 0 &&
            (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
            subject.user == "${owner}") {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
