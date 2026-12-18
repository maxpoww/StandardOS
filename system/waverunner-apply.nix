# Privileged apply helper for waverunner's declarative installs — flake port.
#
# SECURITY MODEL (unchanged from the channel version)
# ---------------------------------------------------
# The ONLY user-writable surface is the DATA file
#   ~<user>/.config/waverunner/packages.list   (one nixpkgs attr per line)
# This script (root) PARSES that file as data — it never `import`s it — and
# strictly validates every line against ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ before
# emitting the real Nix. The generated file is root-owned; nothing but this
# service writes it.
#
# FLAKE TWIST: the generated waverunner-packages.nix lives INSIDE the flake
# checkout (system/home/) — flakes can't read outside their tree — and must
# be git-tracked or the build won't see it, so the script `git add`s it.
# Rebuilds run `nixos-rebuild switch --flake <flakeDir>#<standard.flakeAttr>`
# (standard-desktop on an install; `#golem` is the generic systemd-boot config
# and fails on a GRUB machine).
#
# TRIGGER: a systemd.path watches packages.list; writing it runs this once.
# FEEDBACK: result is written to apply-status.json (as the user, 18-Nov).
# ATOMIC: a failed switch never activates; last-good is restored so the tree
# always stays buildable.
#
# (The channel version also carried system.autoUpgrade — dropped here: on a
# flake system "upgrade" = bump flake inputs + rebuild, a deliberate act.
# The Standard upgrade story is an open S7 design item.)

{ config, pkgs, lib, ... }:

let
  flakeDir = config.standard.flakeDir;
  flakeAttr = config.standard.flakeAttr;
  user = config.standard.owner;
  userHome = "/home/${user}";
  listFile = "${userHome}/.config/waverunner/packages.list";
  statusFile = "${userHome}/.config/waverunner/apply-status.json";
  appsFile = config.standard.appsFile;
  generated = "${flakeDir}/${appsFile}";
  golemSay = pkgs.callPackage ./i18n/golem-say.nix { };
  ownerPut = import ./owner-put.nix pkgs;

  applyScript = pkgs.writeShellApplication {
    name = "waverunner-apply";
    # This script does its own error handling (it must always write a status
    # and restore the last-good file on a failed rebuild), so drop the
    # default `errexit` — keep nounset + pipefail.
    bashOptions = [ "nounset" "pipefail" ];
    runtimeInputs = [
      config.system.build.nixos-rebuild
      config.nix.package
      config.standard.seal.check
      config.standard.seal.heal
      config.standard.rebuild
      pkgs.gnugrep
      pkgs.gnutar
      pkgs.glibc.bin # getent: the connectivity wait
      pkgs.git
      pkgs.util-linux # runuser: git writes into the owner's checkout run as the owner
      pkgs.jq
      pkgs.libnotify # notify-send: why an install failed, in plain words
      golemSay       # … in the owner's language
      pkgs.coreutils
      pkgs.systemd # for the #61 reset-failed; a bare systemctl under a
                   # writeShellApplication's clean PATH would break silently.
    ];
    text = ''
      list=${lib.escapeShellArg listFile}
      status=${lib.escapeShellArg statusFile}
      gen=${lib.escapeShellArg generated}
      flakedir=${lib.escapeShellArg flakeDir}
      lastgood="$gen.last-good"
      # Root never writes into the owner's checkout or home itself, and never
      # reads from them (18-Nov). The owner can swap any name in their own
      # folders for a link between two of root's steps: root's fresh temp
      # file was still reopened by name, and the status was moved in and then
      # chowned by name, which follows a link to any file on the machine; a
      # list or last-good read as root through a link could copy a root-only
      # file to the owner (and its rejected lines went to the journal). So
      # every write and every read there runs AS the owner, and root keeps
      # what it read and what it generates in its own scratch.
      work=$(mktemp -d)
      buildfrom=""
      trap 'rm -rf "$work" ''${buildfrom:+"$buildfrom"}' EXIT
      # …and never without end (the night audit, 2026-12-18, as machine/apps.nix
      # since 2025-11-25): a pipe put where the file should be held this run, and
      # the rebuild lock with it — every install, update and Clean up — for ever;
      # a file of gigabytes filled /tmp as root. Twenty seconds and one megabyte.
      put() {   # put SRC DEST: root's file SRC into DEST in the owner's folders
        runuser -u ${user} -- timeout 20 ${ownerPut} "$2" < "$1"
      }
      take() {  # take SRC DEST: SRC in the owner's folders, read as the owner, into root's DEST
        if runuser -u ${user} -- timeout 20 head -c 1048577 -- "$1" > "$2" 2>/dev/null \
           && [ "$(stat -c %s "$2" 2>/dev/null || echo 9999999)" -le 1048576 ]; then return 0; fi
        rm -f "$2"; return 1
      }
      started=$(date +%s.%N)
      # What the owner is told, in their language (root: their settings, named).
      say() { GOLEM_SETTINGS=${lib.escapeShellArg "${userHome}/.config/golem/settings.json"} golem-say "$@"; }

      write_status() {
        # $1 phase ("building"|"done")   $2 ok (true|false|null)   $3 error (json string or null)
        printf '{"phase":"%s","ok":%s,"started":%s,"finished":%s,"error":%s}\n' \
          "$1" "$2" "$started" "$(date +%s.%N)" "$3" > "$work/status"
        put "$work/status" "$status" 2>/dev/null || true
      }
      # Said before it waits for the lock, as machine/apps.nix (2026-12-13):
      # a run waiting silently behind another rebuild looked to the dock like
      # nothing had picked the install up, and after two minutes it was
      # called failed and taken off the list.
      write_status "building" null null

      # The whole install under the rebuild lock: never read or write the
      # source while a nightly update has it in flux (golem-seal.nix,
      # base/autoupdate.nix; MacBook 2026-10-03).
      exec 8>>/run/golem-rebuild.lock
      # (Two hours and still held: never a second rebuild beside the first —
      # machine/apps.nix's fix of 2026-12-16, brought here by the night audit.)
      if ! flock -w 7200 8; then
        write_status "done" false "\"another rebuild held the system for two hours: try again\""
        echo "waverunner-apply: another rebuild held the lock for two hours — not building beside it" >&2
        exit 1
      fi
      export GOLEM_REBUILD_LOCK_HELD=1
      ${config.standard.gitHeal or pkgs.coreutils}/bin/golem-git-heal "$flakedir" 2>/dev/null || true


      # A CUT-OFF list is not "uninstall everything". The dock writes the list
      # in place (the path unit watches that inode), so a full disk truncated
      # it to 0 bytes (MacBook, 2026-10-03) — and the next pass would have
      # removed every app. The dock always writes its header first and ends
      # with a newline; a list without both is a broken write: the last list
      # this installer applied comes back, and the owner is told.
      listgood="$list.last-good"
      # The list as this pass sees it, read as the owner: everything below
      # reads this copy, never the owner's file. One that is there but cannot
      # be read changes nothing (read as nothing, it would remove every app).
      haslist=false
      if take "$list" "$work/list"; then
        haslist=true
      elif [ -e "$list" ] || [ -L "$list" ]; then
        echo "waverunner-apply: the app list cannot be read as its owner — changing nothing" >&2
        write_status "done" false "\"the app list could not be read; nothing changed\""
        exit 0
      fi
      listok() { [ -s "$work/list" ] && head -n 1 "$work/list" | grep -q '^# waverunner declarative packages' && [ -z "$(tail -c 1 "$work/list")" ]; }
      if [ "$haslist" = true ] && ! listok; then
        if [ -f "$listgood" ]; then
          echo "waverunner-apply: the app list is cut off (a full disk?) — restoring the last one applied" >&2
          # In place (the path unit watches that inode), as its owner: root
          # writing there would follow a link planted in its place, and root
          # opening the last-good by name could be led to a root-only file.
          runuser -u ${user} -- cp -- "$listgood" "$list" || true
          uid=$(id -u ${user})
          if [ -S "/run/user/$uid/bus" ]; then
            runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
              notify-send -a Golem "$(say "Golem couldn't save the change to your apps")" \
              "$(say "The disk may be full. Nothing was removed; free some space and try again.")" || true
          fi
        else
          echo "waverunner-apply: the app list is cut off and there is no earlier one — changing nothing" >&2
        fi
        write_status "done" false "\"the app list was cut off; nothing changed\""
        exit 0
      fi

      write_status "building" null null

      # 4. The list changed while this pass ran (another install queued, an
      #    edit): run again from the top, so nothing waits for a trigger that
      #    systemd dropped. Bounded, so a list rewritten in a loop can't keep
      #    the machine rebuilding forever.
      again_if_list_changed() {
        local pass="''${GOLEM_APPLY_PASS:-1}"
        local now=none
        if take "$list" "$work/list.now"; then now=$(sha256sum < "$work/list.now"); fi
        if [[ "$now" != "$listsum" && "$pass" -lt 5 ]]; then
          echo "waverunner-apply: the list changed during the rebuild — applying again (pass $((pass + 1)))" >&2
          rm -rf "$work"   # the exec skips the trap
          GOLEM_APPLY_PASS=$((pass + 1)) exec "$0"
        fi
      }

      # 0. The seed blessing gate (#56, golem-seal.nix): an unattended
      #    root rebuild only proceeds when the seed matches its blessed
      #    manifest. The list this script exists to apply is exempt (it's
      #    validated DATA, below) — the gate guards everything else in the
      #    tree from being edited into a silent root rebuild.
      #
      #    An install must not fail on it, though (Max, 2026-10-01: "it cant
      #    fail.. it have to install"). So: when every change is upstream's
      #    own code (a pull nobody re-blessed), golem-seal-heal re-blesses it.
      #    When the owner has edits not yet approved, the install builds the
      #    last approved state (+ this list): the app installs, and the edit
      #    waits for its owner's rebuild.
      #    Either way the build reads root's own copy (golem-seal-copy, step
      #    3), never the checkout: a file swapped in after this check is not
      #    what gets built (2026-11-12).
      if ! sealmsg=$(golem-seal-check 2>&1); then
        if healmsg=$(golem-seal-heal 2>&1); then
          echo "$healmsg" >&2
        elif [[ -d ${lib.escapeShellArg config.standard.seal.snapshot} ]]; then
          echo "$healmsg" >&2
          echo "waverunner-apply: building from the last approved state; the local edits above wait for: rebuild" >&2
        else
          errjson=$(printf '%s\n%s' "$sealmsg" "$healmsg" | tail -c 2000 | jq -Rs .)
          write_status "done" false "$errjson"
          echo "$sealmsg" >&2
          exit 1
        fi
      fi

      # What this pass applies. A change to the list while it runs is NOT
      # seen by systemd (the path watch drops triggers while the service is
      # running — measured on the ThinkPad, 2026-10-01: four edits, one run),
      # so the end of a successful pass looks again (step 4).
      listsum=$(sha256sum < "$work/list" 2>/dev/null || echo none)

      # 1. Validate: keep only strict nixpkgs attr tokens; anything else is
      #    dropped (never interpreted).
      attrs=()
      if [[ -f "$work/list" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
          line="''${line%%#*}"
          line="$(printf '%s' "$line" | tr -d '[:space:]')"
          if [[ -z "$line" ]]; then
            continue
          fi
          if [[ "$line" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
            attrs+=("$line")
          else
            echo "waverunner-apply: rejected invalid entry: $line" >&2
          fi
        done < "$work/list"
      fi

      # 2. Generate the root-owned Nix from the validated tokens, and make
      #    sure the flake can see it (tracked file; dirty is fine).
      gentmp="$work/generated"
      {
        echo "# Generated by waverunner-apply from packages.list. Do not edit by hand."
        # lowPrio: an app the owner adds must never fail the whole batch by
        # shipping a file Standard already ships. mpv (2026-09-29, thinkpad): the
        # owner's mpv collided with Standard's mpv-with-scripts on bin/umpv and
        # took kdenlive, gimp and thunderbird down with it. Standard's copy wins
        # the shared paths; everything else of the app is installed.
        # Each name is LOOKED UP, not referenced: a name nixpkgs does not have
        # — a bad entry, or an app a nixpkgs update renamed or removed — is
        # skipped with a warning instead of failing the evaluation of the whole
        # system. Referenced bare (`with pkgs; [ name ]`), one such name made
        # every later install fail AND every rebuild, the nightly update
        # included (ASUS dogfood, 2026-10-02).
        echo "{ pkgs, lib, ... }:"
        echo "let"
        echo "  wanted = ["
        for a in ''${attrs[@]+"''${attrs[@]}"}; do
          echo "    \"$a\""
        done
        echo "  ];"
        echo "  find = n: lib.attrByPath (lib.splitString \".\" n) null pkgs;"
        echo "  missing = builtins.filter (n: find n == null) wanted;"
        echo "in"
        echo "{"
        echo "  warnings = map (n: \"waverunner: '\''${n}' is not in nixpkgs (renamed or removed?) — skipped\") missing;"
        echo "  home.packages = map lib.lowPrio (builtins.filter (p: p != null) (map find wanted));"
        echo "}"
      } > "$gentmp"
      chmod 644 "$gentmp"
      if ! put "$gentmp" "$gen"; then
        msg="Standard could not write its app list into the system checkout ($gen)."
        write_status "done" false "$(printf '%s' "$msg" | jq -Rs .)"
        echo "$msg" >&2
        exit 1
      fi
      # Root inside the user's checkout: /etc/gitconfig carries the
      # safe.directory entry (configuration.nix) for git AND nix's libgit2.
      # It MUST be tracked: a flake only sees tracked files, and on a fresh
      # machine the very first install creates the file — if `git add` lost
      # a race with another git command (index.lock), the rebuild "succeeded"
      # without the app and the dock waited for an app that never came.
      staged=false
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        runuser -u ${user} -- git -C "$flakedir" add ${lib.escapeShellArg appsFile} 2>/dev/null || true  # the checkout is the owner\'s: git writes run as them
        if runuser -u ${user} -- git -C "$flakedir" ls-files --error-unmatch ${lib.escapeShellArg appsFile} >/dev/null 2>&1; then
          staged=true; break
        fi
        sleep 1
      done
      if [[ "$staged" != true ]]; then
        msg="Standard could not add its app list to the system checkout (git is busy in $flakedir?). Try again in a moment."
        write_status "done" false "$(printf '%s' "$msg" | jq -Rs .)"
        echo "$msg" >&2
        exit 1
      fi

      # 3. Rebuild. On success snapshot last-good; on failure restore it so
      #    the next rebuild is never poisoned by a bad add.
      #
      # A switch that BUILT AND ACTIVATED the system but hit a per-user
      # activation error still exits non-zero (switch-to-configuration-ng
      # sets exit_code=4 if ANY user's reload fails, AFTER the system is
      # already switched). Run as root from this service there is no root
      # `systemd --user` manager, so root's per-user activation always fails
      # ("Failed to remove jobs token" / "Connection is closed") — which
      # wrongly failed every install and left tiles stuck "Installing…"
      # (Standard #44/#43; the package was actually installed). So on a non-zero
      # exit we check whether the SYSTEM generation actually changed: if it
      # did, the package IS installed — a user-activation warning is not an
      # install failure. Only a switch that did NOT change the system is a
      # real failure to revert.
      # #61: a daemon (or helper) killed mid-switch orphans the transient
      # `nixos-rebuild-switch-to-configuration` unit in a failed state, and
      # systemd-run then refuses the name ("already loaded") — every later
      # install fails at switch though the build succeeded (seen on both
      # map machines, 2026-09-10). We are root: clear any corpse first.
      # A RUNNING unit is not "failed", so this never touches a live switch.
      systemctl reset-failed nixos-rebuild-switch-to-configuration.service 2>/dev/null || true
      # Root's copy of the approved files + this list (see the gate).
      if ! out=$(${config.standard.seal.copy}/bin/golem-seal-copy 2>&1); then
        msg="Standard could not prepare its copy of the system files: $out"
        write_status "done" false "$(printf '%s' "$msg" | jq -Rs .)"
        echo "$msg" >&2
        exit 1
      fi
      buildfrom=$(printf '%s\n' "$out" | tail -n 1)
      # Root's own generated file, never the checkout's copy read back.
      install -D -m644 "$gentmp" "$buildfrom/${appsFile}"
      flakeref="path:$buildfrom#${flakeAttr}"

      # Transient failures are retried, never reported: the network went
      # away (a download, the binary cache), the disk filled up (the store is
      # collected, then again), something held a lock. The dock keeps showing
      # the install as running meanwhile. Only a failure that comes back the
      # same after the retries is a real one.
      # Every check on $err reads a here-string, never a pipe: `printf | grep
      # -q` under pipefail reports FALSE when grep stops early on a match
      # (printf gets SIGPIPE) — a network drop was read as a permanent
      # failure and the install gave up in 72 s (Acer, Wi-Fi off, 2026-10-03).
      transient() {
        grep -qiE 'unable to download|Could not resolve|resolve host|Connection (reset|refused|timed out)|timed out|Network is unreachable|Failure when receiving|Operation too slow|HTTP error (5[0-9][0-9]|429)|error: download|curl error|SSL|TLS|cannot connect|Could not acquire lock|No space left on device|unexpected end of file|Temporary failure'
      }
      wait_online() {
        for _ in $(seq 1 60); do getent ahosts cache.nixos.org >/dev/null 2>&1 && return 0; sleep 5; done
        return 1
      }
      attempt=1; backoff=20
      while :; do
        before=$(readlink -f /run/current-system 2>/dev/null || echo none)
        if err=$(golem-rebuild switch --flake "$flakeref" 2>&1); then
          ok=yes
        elif after=$(readlink -f /run/current-system 2>/dev/null); [[ -n "$after" && "$after" != "$before" ]]; then
          # System switched; only user activation (root, no user manager here)
          # warned. The package is installed (#44).
          grep -qi "user activation" <<< "$err" \
            && echo "waverunner-apply: system switched; a user-activation warning was ignored (#44)" >&2
          ok=yes
        else
          ok=no
        fi
        [[ "$ok" == yes ]] && break
        if (( attempt < 6 )) && transient <<< "$err"; then
          echo "waverunner-apply: attempt $attempt hit a passing problem — retrying in ''${backoff}s:" >&2
          printf '%s\n' "$err" | tail -n 3 >&2
          if grep -qi 'No space left on device' <<< "$err"; then
            echo "waverunner-apply: the disk is full — collecting the store (old generations kept)" >&2
            nix-store --gc >/dev/null 2>&1 || true
          fi
          sleep "$backoff"; wait_online || true
          attempt=$((attempt + 1)); backoff=$((backoff * 2))
          continue
        fi
        break
      done
      rm -rf "$buildfrom"   # before a second pass's exec, which skips the trap

      if [[ "$ok" == yes ]]; then
        put "$gentmp" "$lastgood" || true
        # The list this pass applied, as its owner's file.
        if listok; then put "$work/list" "$listgood" || true; fi
        again_if_list_changed
        write_status "done" true null
      else
        if take "$lastgood" "$work/lastgood"; then
          put "$work/lastgood" "$gen" || true
          runuser -u ${user} -- git -C "$flakedir" add ${lib.escapeShellArg appsFile} || true  # the checkout is the owner\'s: git writes run as them
        fi
        errjson=$(printf '%s' "$err" | tail -c 4000 | jq -Rs .)
        write_status "done" false "$errjson"
        echo "$err" >&2
        # Tell the owner WHY, in plain words: the dock only takes the app back
        # off, and the raw tail never even held "No space left" (MacBook, disk
        # filled on purpose, 2026-10-03).
        freemb=$(df --output=avail -BM / 2>/dev/null | tail -1 | tr -dc 0-9)
        if grep -qi 'No space left on device' <<< "$err" || [ "''${freemb:-9999}" -lt 400 ]; then
          if [ -n "$freemb" ]; then
            why=$(say "Your disk is full (only {0} MB free). Empty the Trash or remove apps you don't use, then try again." "$freemb")
          else
            why=$(say "Your disk is full. Empty the Trash or remove apps you don't use, then try again.")
          fi
        elif ! getent ahosts cache.nixos.org >/dev/null 2>&1; then
          why=$(say "There is no internet connection. Connect, then try again.")
        else
          why=$(say "Something went wrong while installing it. Try again later; Golem keeps the details (journalctl -u waverunner-apply).")
        fi
        uid=$(id -u ${user})
        if [ -S "/run/user/$uid/bus" ]; then
          runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            notify-send -a Golem "$(say "Golem couldn't install the app")" "$why" || true
        fi
        exit 1
      fi
    '';
  };
in
{
  # Where the generated list lives, relative to the checkout. The fat profile
  # keeps its historical path; the Modular desktop puts it in hosts/target/
  # beside the machine's other per-machine files (one machine's state, never
  # the distro's), and standard-desktop imports it from there.
  options.standard.appsFile = lib.mkOption {
    type = lib.types.str;
    default = "system/home/waverunner-packages.nix";
    description = "Path (relative to standard.flakeDir) of the Nix file waverunner-apply generates from packages.list.";
  };
  # The same file as the build sees it (a path in the flake's source, set by
  # each profile), READ AS DATA by system/home/app-list.nix: it is the
  # owner's and outside the seal, so it is never imported as a module.
  options.standard.appsListPath = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    internal = true;
    description = "The generated app list in the flake's source, read as data (never imported).";
  };

  config = lib.mkIf (flakeDir != null) {
    systemd.services.waverunner-apply = {
      description = "Apply waverunner's declarative package list (nixos-rebuild switch --flake)";
      # NEVER restart-on-change: this unit DRIVES the switch, so a seed
      # change that alters its own definition made switch-to-configuration
      # stop the running instance — killing the in-flight switch with it
      # (seen on the ASUS 2026-09-09: two half-activated generations, the
      # #58 self-kill). A oneshot picks up the new definition on its next
      # run anyway.
      restartIfChanged = false;
      # No start limit: the dock retries a failed install at once, and three
      # quick failures (systemd's default is 5 starts in 10 s, counted with
      # the path unit's own triggers) put the unit AND its path watch into
      # "start-limit-hit" — the next install was then never picked up at all
      # and the dock gave up after its nudges (ThinkPad, DaVinci Resolve,
      # 2026-10-01: three seal refusals, then a silent fourth failure). Each
      # run is a whole rebuild; there is no storm to guard against.
      startLimitIntervalSec = 0;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${applyScript}/bin/waverunner-apply";
        # The lock's two hours and a rebuild, at most: a step that hangs is
        # ended and the lock let go (the night audit, 2026-12-18).
        TimeoutStartSec = "4h";
      };
    };

    systemd.paths.waverunner-apply = {
      description = "Watch waverunner's packages.list for changes";
      wantedBy = [ "multi-user.target" ];
      unitConfig.StartLimitIntervalSec = 0;
      pathConfig = {
        PathChanged = listFile;
        Unit = "waverunner-apply.service";
      };
    };
  };
}
