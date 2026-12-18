# machine/apps — THE DOCK'S INSTALLS on a machine of the /etc/nixos layout.
#
# The twin of system/waverunner-apply.nix (the checkout-in-a-home layout),
# with the same door and the same promises, and none of the seal:
#
#   THE ONE DOOR. The only thing the owner's programs can write is DATA:
#     ~<owner>/.config/waverunner/packages.list   (one nixpkgs name a line)
#   This helper (root) reads that file AS THE OWNER, validates every line
#   (^[a-zA-Z0-9][a-zA-Z0-9._-]*$) and writes the accepted names to
#     /etc/nixos/machine/apps.list
#   which the build reads as text and looks up (./lists.nix): never Nix.
#
#   THE MODULES TOO. The dock's Modules page says which modules are on in
#     ~<owner>/.config/waverunner/modules.list    (one module name a line)
#   Read the same way; a line is only ever COMPARED with the names of the
#   modules Standard has, and what reaches /etc/nixos/machine/modules.list is
#   that module's id with `:chosen` (the module is on; its programs are the
#   app list's). What an owner wrote there by hand, above the dock's block,
#   stays as written.
#
#   NEVER A BROKEN FOLDER. The new list is built first in a root-only copy
#   of /etc/nixos; machine/apps.list and machine/modules.list change only
#   when that system built and switched. So what is in the folder is always
#   the last that worked,
#   and a failed install leaves nothing to put back.
#
#   THE SAME NAMES. waverunner-apply.service / .path, the status file the
#   dock reads (apply-status.json, written as the owner), the retries on a
#   passing network problem, the words an owner is told when it fails.
{ config, pkgs, lib, ... }:

let
  cfg = config.standard.machine;
  user = config.standard.owner;
  userHome = config.users.users.${user}.home;
  listFile = "${userHome}/.config/waverunner/packages.list";
  statusFile = "${userHome}/.config/waverunner/apply-status.json";
  appsList = "${cfg.dir}/machine/apps.list";
  modsFile = "${userHome}/.config/waverunner/modules.list";
  modulesList = "${cfg.dir}/machine/modules.list";
  # The owner's modules file → the folder's list (./modules-lines.nix: every
  # line compared with the names of the modules Standard has, nothing else).
  modulesLines = import ./modules-lines.nix { inherit pkgs lib; };
  golemSay = pkgs.callPackage ../i18n/golem-say.nix { };
  ownerPut = import ../owner-put.nix pkgs;

  applyScript = pkgs.writeShellApplication {
    name = "waverunner-apply";
    # It does its own error handling (it must always write a status), so no
    # errexit: nounset + pipefail.
    bashOptions = [ "nounset" "pipefail" ];
    runtimeInputs = [
      config.standard.rebuild
      config.nix.package
      pkgs.gnugrep
      pkgs.glibc.bin # getent: the connectivity wait
      pkgs.util-linux # runuser, flock
      pkgs.rsync
      pkgs.jq
      pkgs.libnotify
      golemSay
      config.standard.diary.command
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      list=${lib.escapeShellArg listFile}
      status=${lib.escapeShellArg statusFile}
      dir=${lib.escapeShellArg cfg.dir}
      apps=${lib.escapeShellArg appsList}
      mods=${lib.escapeShellArg modsFile}
      modlist=${lib.escapeShellArg modulesList}
      work=$(mktemp -d)
      try=""
      trap 'rm -rf "$work" ''${try:+"$try"}' EXIT
      trap 'exit 143' TERM   # stopped (a shutdown in the middle): the EXIT trap still runs
      trap 'exit 130' INT

      # The owner's files are read and written AS THE OWNER: root following a
      # path inside a home follows whatever link a program put there.
      put() {   # put SRC DEST: root's file SRC into DEST in the owner's folders
        # (Twenty seconds at most: a folder that never answers — a FUSE mount
        # put over it — must not hold the lock; the night audit, 2026-12-18.)
        runuser -u ${user} -- timeout 20 ${ownerPut} "$2" < "$1"
      }
      # …and never without end (review, 2026-11-25): a pipe put where a list
      # should be would hold this run, and the rebuild lock with it, for ever;
      # a file of gigabytes, for hours. Twenty seconds and one megabyte: a
      # list is a few hundred short lines.
      take() {  # take SRC DEST: SRC in the owner's folders, into root's DEST
        if runuser -u ${user} -- timeout 20 head -c 1048577 -- "$1" > "$2" 2>/dev/null \
           && [ "$(stat -c %s "$2" 2>/dev/null || echo 9999999)" -le 1048576 ]; then return 0; fi
        rm -f "$2"; return 1
      }
      started=$(date +%s.%N)
      say() { GOLEM_SETTINGS=${lib.escapeShellArg "${userHome}/.config/golem/settings.json"} golem-say "$@"; }
      notify() {  # notify TITLE BODY, on the owner's desktop when they have one
        local uid; uid=$(id -u ${user})
        if [ -S "/run/user/$uid/bus" ]; then
          runuser -u ${user} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            notify-send -a Golem "$1" "$2" || true
        fi
      }
      write_status() {
        printf '{"phase":"%s","ok":%s,"started":%s,"finished":%s,"error":%s}\n' \
          "$1" "$2" "$started" "$(date +%s.%N)" "$3" > "$work/status"
        put "$work/status" "$status" 2>/dev/null || true
      }

      # SAID BEFORE IT WAITS (2026-12-13). The dock counts a run as alive only
      # once it says "building"; one waiting silently for the lock behind the
      # first boot's build (over an hour on a slow disk) looked like nothing
      # had picked the install up, so after two minutes the dock called it
      # failed and took the app off the list — and this run, let in when the
      # first boot ended, built the list without it (the ASUS's Audacity, its
      # first evening). Its start time stays from before the wait: the list
      # is read after it, so the dock's "a run that started after my edit
      # read my edit" still holds.
      write_status "building" null null

      # One rebuild at a time, held from the read of the list to the file put
      # in place (the nightly update takes the same lock).
      exec 8>>/run/golem-rebuild.lock
      # (Two hours and still held: never a second rebuild beside the first.
      # "|| true" went on claiming the lock it did not have, and
      # golem-rebuild then skipped its own: two full rebuilds at once on a
      # 4 GB machine, the last to end deciding the boot entry — 2026-12-16.)
      if ! flock -w 7200 8; then
        write_status "done" false "\"another rebuild held the system for two hours: try again\""
        echo "waverunner-apply: another rebuild held the lock for two hours — not building beside it" >&2
        exit 1
      fi
      export GOLEM_REBUILD_LOCK_HELD=1

      if [ ! -f "$dir/flake.nix" ]; then
        write_status "done" false "\"this machine has no $dir\""
        echo "waverunner-apply: no $dir/flake.nix — nothing to build" >&2
        exit 1
      fi

      # The Modules page writes its modules, and its programs reach the app
      # list a moment later: both are read after that moment, so one click is
      # one rebuild (a later one is caught below, by again_if_list_changed).
      sleep 1

      # THE LIST, read as the owner. One cut off by a full disk (no header, or
      # no final newline) would uninstall every app not on it: the last list
      # that applied is put back instead, and nothing changes.
      listgood="$list.last-good"
      haslist=false
      if take "$list" "$work/list"; then
        haslist=true
      elif [ -e "$list" ] || [ -L "$list" ]; then
        echo "waverunner-apply: the app list cannot be read as its owner (in twenty seconds, under a megabyte) — changing nothing" >&2
        write_status "done" false "\"the app list could not be read; nothing changed\""
        exit 0
      fi
      listok() { [ -s "$work/list" ] && head -n 1 "$work/list" | grep -q '^# waverunner declarative packages' && [ -z "$(tail -c 1 "$work/list")" ]; }
      if [ "$haslist" = true ] && ! listok; then
        if runuser -u ${user} -- timeout 20 test -f "$listgood"; then
          echo "waverunner-apply: the app list is cut off (a full disk?) — restoring the last one applied" >&2
          runuser -u ${user} -- timeout 20 cp -- "$listgood" "$list" || true
          notify "$(say "Golem couldn't save the change to your apps")" \
            "$(say "The disk may be full. Nothing was removed; free some space and try again.")"
        else
          echo "waverunner-apply: the app list is cut off and there is no earlier one — changing nothing" >&2
        fi
        write_status "done" false "\"the app list was cut off; nothing changed\""
        exit 0
      fi
      write_status "building" null null

      # A click while this run builds changes the list again: apply once more
      # (at most five passes) so the last click is never lost.
      again_if_list_changed() {
        local pass="''${GOLEM_APPLY_PASS:-1}"
        local now=none
        if take "$list" "$work/list.now"; then now=$(sha256sum < "$work/list.now"); fi
        local modnow=none
        if take "$mods" "$work/mods.now"; then modnow=$(sha256sum < "$work/mods.now"); fi
        if [[ ( "$now" != "$listsum" || "$modnow" != "$modsum" ) && "$pass" -lt 5 ]]; then
          echo "waverunner-apply: the lists changed during the rebuild — applying again (pass $((pass + 1)))" >&2
          rm -rf "$work" ''${try:+"$try"}   # the exec skips the trap
          GOLEM_APPLY_PASS=$((pass + 1)) exec "$0"
        fi
      }
      listsum=$(sha256sum < "$work/list" 2>/dev/null || echo none)

      # EVERY LINE IS ONE NAME, or it is not written.
      new="$work/apps.list"
      {
        echo "# The programs installed from the dock: one nixpkgs name a line."
        echo "# Written by waverunner-apply from the owner's list; data, never code."
        if [[ -f "$work/list" ]]; then
          while IFS= read -r line || [[ -n "$line" ]]; do
            line="''${line%%#*}"
            line="$(printf '%s' "$line" | tr -d '[:space:]')"
            [[ -n "$line" ]] || continue
            if [[ "$line" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
              echo "$line"
            else
              echo "waverunner-apply: rejected invalid entry: $line" >&2
            fi
          done < "$work/list"
        fi
      } > "$new"
      chmod 644 "$new"

      # THE MODULES SWITCHED ON in the dock, read as the owner: one of the
      # catalog's module names a line (./modules-lines.nix checks each). No
      # such file (a dock that never wrote one), or one cut off (no header,
      # no final newline): the folder's modules stay as they are.
      newmods=""
      modsum=none
      if take "$mods" "$work/mods"; then
        modsum=$(sha256sum < "$work/mods")
        if ${modulesLines}/bin/standard-modules-lines "$work/mods" "$modlist" > "$work/modules.list"; then
          newmods="$work/modules.list"
          chmod 644 "$newmods"
        else
          echo "waverunner-apply: the modules list is cut off — the modules stay as they were" >&2
        fi
      fi

      # A ROOT-ONLY COPY OF THE FOLDER with the new lists, and the build.
      install -d -m 700 /var/lib/golem
      find /var/lib/golem -maxdepth 1 -name 'apply.*' -mmin +1440 -exec rm -rf {} + 2>/dev/null || true
      try=$(mktemp -d /var/lib/golem/apply.XXXXXX)
      rsync -a --exclude=/standard/.git "$dir/" "$try/"
      install -D -m 644 "$new" "$try/machine/apps.list"
      if [ -n "$newmods" ]; then install -D -m 644 "$newmods" "$try/machine/modules.list"; fi
      flakeref="path:$try#default"

      systemctl reset-failed nixos-rebuild-switch-to-configuration.service 2>/dev/null || true

      # A passing network problem is tried again (a download that broke, a
      # DNS that blinked); anything else fails at once.
      transient() {
        grep -qiE 'unable to download|Could not resolve|resolve host|Connection (reset|refused|timed out)|timed out|Network is unreachable|Failure when receiving|Operation too slow|HTTP error (5[0-9][0-9]|429)|error: download|curl error|SSL|TLS|cannot connect|Could not acquire lock|No space left on device|unexpected end of file|Temporary failure'
      }
      wait_online() {
        for _ in $(seq 1 60); do getent ahosts cache.nixos.org >/dev/null 2>&1 && return 0; sleep 5; done
        return 1
      }
      attempt=1; backoff=20; ok=no; err=""
      while :; do
        before=$(readlink -f /run/current-system 2>/dev/null || echo none)
        if err=$(golem-rebuild switch --flake "$flakeref" 2>&1); then
          ok=yes
        elif after=$(readlink -f /run/current-system 2>/dev/null); [[ -n "$after" && "$after" != "$before" ]]; then
          # The system switched; what failed came after (a user's activation).
          grep -qi "user activation" <<< "$err" \
            && echo "waverunner-apply: system switched; a user-activation warning was ignored" >&2
          ok=yes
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

      if [[ "$ok" == yes ]]; then
        # It built and switched: the list goes in the folder (whole, or not).
        install -d -m 755 "$dir/machine"
        # THE DIARY (base/diary.nix): what this run changed, a line for each
        # app that came or went and each module switched, from the lists as
        # they were and as they are now. The owner asked for all of it.
        names() { grep -vE '^[[:space:]]*(#|$)' "$1" 2> /dev/null | sort -u || true; }
        switched() { grep -oE '^[a-z0-9-]+:chosen$' "$1" 2> /dev/null | cut -d: -f1 | sort -u || true; }
        names "$apps" > "$work/apps.before"; names "$new" > "$work/apps.after"
        switched "$modlist" > "$work/mods.before"
        if [ -n "$newmods" ]; then switched "$newmods" > "$work/mods.after"; else cp "$work/mods.before" "$work/mods.after"; fi
        install -m 644 "$new" "$apps.new" && mv -f "$apps.new" "$apps"
        if [ -n "$newmods" ]; then install -m 644 "$newmods" "$modlist.new" && mv -f "$modlist.new" "$modlist"; fi
        comm -13 "$work/apps.before" "$work/apps.after" > "$work/apps.in"
        comm -23 "$work/apps.before" "$work/apps.after" > "$work/apps.out"
        comm -13 "$work/mods.before" "$work/mods.after" > "$work/mods.in"
        comm -23 "$work/mods.before" "$work/mods.after" > "$work/mods.out"
        # A LINE A CHANGE, up to twenty in one run; past that, one line says
        # how many. A list rewritten whole — or written to drown the diary —
        # must not push what Golem really did out of it (review, 2026-11-25).
        changes=$(cat "$work/apps.in" "$work/apps.out" "$work/mods.in" "$work/mods.out" | wc -l)
        if [ "$changes" -le 20 ]; then
          while IFS= read -r a; do
            golem-diary "Installed {0}" "$a" -- job=apps who=you undo=app-remove:"$a"
          done < "$work/apps.in"
          while IFS= read -r a; do
            golem-diary "Removed {0}" "$a" -- job=apps who=you undo=app-install:"$a"
          done < "$work/apps.out"
          while IFS= read -r m; do
            golem-diary "Switched on the {0} module" "$m" -- job=modules who=you
          done < "$work/mods.in"
          while IFS= read -r m; do
            golem-diary "Switched off the {0} module" "$m" -- job=modules who=you
          done < "$work/mods.out"
        else
          golem-diary "Changed your apps: {0} installed, {1} removed" \
            "$(wc -l < "$work/apps.in")" "$(wc -l < "$work/apps.out")" -- job=apps who=you
        fi
        if listok; then put "$work/list" "$listgood" || true; fi
        again_if_list_changed
        write_status "done" true null
        # Built, but for the next start (golem-rebuild: the first session
        # after an install, before the owner's account has its name; or an
        # update that waits for the next start — the second line says so).
        if [ -e /run/golem-rebuild-staged ]; then
          why=$(sed -n 2p /run/golem-rebuild-staged 2>/dev/null || true)
          rm -f /run/golem-rebuild-staged
          if [ "$why" = update ]; then
            notify "$(say "Your apps arrive at the next restart")" \
              "$(say "An update of Standard waits for the next restart, and your apps come with it.")"
          else
            notify "$(say "Your apps arrive at the next restart")" \
              "$(say "This computer is still finishing its setup. Restart it and they will be there.")"
          fi
        fi
      else
        errjson=$(printf '%s' "$err" | tail -c 4000 | jq -Rs .)
        write_status "done" false "$errjson"
        golem-diary "Could not change your apps" -- job=apps who=you ok=no
        echo "$err" >&2
        # Tell the owner WHY, in plain words: the dock only takes the app
        # back off.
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
        notify "$(say "Golem couldn't install the app")" "$why"
        exit 1
      fi
    '';
  };
in
{
  # (For the tests: the helper itself, built — and so shell-checked — with
  # the layout's other commands.)
  options.standard.machine.applyCommand = lib.mkOption {
    type = lib.types.package;
    internal = true;
    readOnly = true;
    description = "waverunner-apply: the dock's app list into machine/apps.list, then a rebuild.";
  };

  config.standard.machine.applyCommand = applyScript;

  config.systemd.services.waverunner-apply = {
    description = "Apply the dock's app list (machine/apps.list, then nixos-rebuild switch)";
    # NEVER restart-on-change: this unit DRIVES the switch, and a switch that
    # changed its own definition stopped the running instance, killing the
    # switch with it (the ASUS, 2026-09-09).
    restartIfChanged = false;
    # No start limit: the dock retries a failed install at once, and each run
    # is a whole rebuild (the ThinkPad, 2026-10-01: start-limit-hit, and the
    # next install was never picked up).
    startLimitIntervalSec = 0;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${applyScript}/bin/waverunner-apply";
      # The lock's two hours and a rebuild, at most: a step that hangs is
      # ended and the lock let go (the night audit, 2026-12-18).
      TimeoutStartSec = "4h";
    };
  };

  config.systemd.paths.waverunner-apply = {
    description = "Watch the dock's packages.list and modules.list for changes";
    wantedBy = [ "multi-user.target" ];
    unitConfig.StartLimitIntervalSec = 0;
    pathConfig = {
      PathChanged = [ listFile modsFile ];
      Unit = "waverunner-apply.service";
    };
  };
}
