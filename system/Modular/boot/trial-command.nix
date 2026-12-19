# boot/trial-command — `golem-trial`: A NEW VERSION STARTS ONCE ON TRIAL
# (IN-3; Max, 2026-12-18: "try once, go back alone"). The module that runs it
# is boot/trial.nix; this is the command alone, its places handed in, so that
# its test (system/machine/test/trial.sh) runs it on a made-up machine.
#
#   golem-trial arm      after a rebuild that changed what the next start
#                        boots (golem-rebuild calls it): the next start tries
#                        the new version once — GRUB's `golem_trial=new`,
#                        made `tried` by GRUB itself as it starts (the menu's
#                        code: boot/trial.nix) — and `golem_back` names the
#                        version running now, which a start that finds the
#                        trial still `tried` boots instead.
#   golem-trial watch    at each start (golem-trial.service): the new version
#                        is kept once its desktop has been up a minute; a
#                        start that is the version BEFORE it with the trial
#                        `tried` means the new one never came up — it is
#                        held, the machine goes back to the running one for
#                        good, and the owner is told why.
#   golem-trial disarm   no trial (a rollback took the machine elsewhere).
#   golem-trial status   what stands.
{ pkgs, lib
, owner
, profiles ? "/nix/var/nix/profiles"
, grubDir ? "/boot/grub"
, stateDir ? "/var/lib/golem"
, booted ? "/run/booted-system"
, current ? "/run/current-system"
, notesDir ? "/var/lib/golem-notices"
, lockFile ? "/run/golem-rebuild.lock"
  # 0 when the owner's desktop has been up a while (a test hands its own).
, desktopUp ? null
  # The machine's folder follows the version gone back to (layout's recover).
, recover ? null
  # Golem's diary, when the system has one.
, diary ? null
, nixEnv ? "${pkgs.nix}/bin/nix-env"
, editenv ? "${pkgs.grub2}/bin/grub-editenv"
, pause ? 20
, tries ? 90
}:

let
  upCheck = if desktopUp != null then desktopUp else pkgs.writeShellScript "golem-desktop-up" ''
    # The owner's compositor, running a minute at least (by its command line:
    # nixpkgs wraps the binary, so the process is .Hyprland-wrapped), and no
    # rollback under way (desktop/crash-recovery.nix).
    [ ! -e /run/golem/rollback-pending ] || exit 1
    if ! pids=$(${pkgs.procps}/bin/pgrep -u ${lib.escapeShellArg owner} -f '(^|/)\.?Hyprland(-wrapped)?( |$)'); then
      exit 1
    fi
    for pid in $pids; do
      age=$(${pkgs.procps}/bin/ps -o etimes= -p "$pid" | ${pkgs.coreutils}/bin/tr -d ' ')
      if [ -n "$age" ] && [ "$age" -ge 60 ]; then exit 0; fi
    done
    exit 1
  '';
in
pkgs.writeShellApplication {
  name = "golem-trial";
  runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.gnused pkgs.util-linux ];
  text = ''
    profiles=${lib.escapeShellArg profiles}
    grub=${lib.escapeShellArg grubDir}
    state=${lib.escapeShellArg stateDir}/trial
    held=${lib.escapeShellArg stateDir}/held-revisions
    held_at=${lib.escapeShellArg stateDir}/held-at
    booted_link=${lib.escapeShellArg booted}
    current_link=${lib.escapeShellArg current}
    note=${lib.escapeShellArg notesDir}/rolled-back
    env_file=$grub/grubenv

    editenv() { ${editenv} "$env_file" "$@"; }

    # A variable of GRUB's environment ("" when it is unset or there is none).
    env_get() {
      local line
      [ -s "$env_file" ] || return 0
      while IFS= read -r line; do
        case $line in "$1="*) printf '%s' "''${line#*=}"; return 0 ;; esac
      done < <(editenv list)
    }

    # The generation number whose link points at $1.
    gen_of() {
      local l n
      for l in "$profiles"/system-*-link; do
        [ -e "$l" ] || continue
        if [ "$(readlink -f "$l")" = "$1" ]; then
          n=''${l##*/system-}
          printf '%s' "''${n%-link}"
          return 0
        fi
      done
      return 1
    }

    # GRUB's path to generation $1 in the menu: "<submenu>>Gen <n> - <date>"
    # (boot/grub-patched.nix names them so, "Previous Versions" the submenu).
    # Both names are read from the menu as written: a name that is not there
    # would make GRUB fall back to the first entry — the new version again.
    title_of() {
      local line sub="" re="menuentry \"(Gen $1 - [0-9-]+)\"" sre='^ *submenu "([^"]+)"'
      [ -f "$grub/grub.cfg" ] || return 1
      while IFS= read -r line; do
        if [[ $line =~ $sre ]]; then sub=''${BASH_REMATCH[1]}; fi
        if [[ $line =~ $re ]]; then
          [ -n "$sub" ] || return 1
          printf '%s>%s' "$sub" "''${BASH_REMATCH[1]}"
          return 0
        fi
      done < "$grub/grub.cfg"
      return 1
    }

    rev_of() {
      local r
      if r=$("$1/sw/bin/nixos-version" --configuration-revision 2>/dev/null); then
        printf '%s' "''${r%-dirty}"
      fi
    }

    disarm() {
      if [ -s "$env_file" ]; then editenv unset golem_trial golem_back; fi
      rm -f "$state"
    }

    arm() {
      local newest now cand n="" title="" back=""
      newest=$(readlink -f "$profiles/system")
      now=$(readlink -f "$booted_link")
      # The next start is what runs now: nothing to try.
      if [ "$newest" = "$now" ]; then disarm; return 0; fi
      # THE WAY BACK: the version this machine started; or, when the menu has
      # no room for it any more (three versions on a 512 MiB ESP — boot/grub-
      # efi.nix — and every app installed makes one, switched to live), the
      # one running now: it has run. (Seen in the VM, 2026-12-19: three
      # versions made in one start left the started one out of the menu.)
      for cand in "$now" "$(readlink -f "$current_link")"; do
        [ "$cand" != "$newest" ] || continue
        if n=$(gen_of "$cand") && title=$(title_of "$n"); then back=$cand; break; fi
      done
      if [ -z "$back" ]; then
        echo "golem-trial: neither the version started nor the one running is in the boot menu: the next start has no trial" >&2
        disarm; return 0
      fi
      if [ ! -s "$env_file" ]; then editenv create; fi
      editenv set golem_trial=new "golem_back=$title"
      mkdir -p "$(dirname "$state")"
      printf 'new=%s\nback=%s\nat=%s\n' "$newest" "$back" "$(date +%s)" > "$state.tmp"
      mv "$state.tmp" "$state"
      echo "golem-trial: the next start tries the new version once; if it does not come up, the start after goes back to generation $n"
    }

    # A revision held, with the time it was (the update lets a hold go after
    # a week: system/machine/layout.nix).
    hold() {
      [[ $1 =~ ^[0-9a-f]{7,40}$ ]] || return 0
      mkdir -p "$held_at"
      touch "$held"
      if ! grep -qx "$1" "$held"; then echo "$1" >> "$held"; fi
      date +%s > "$held_at/$1"
    }

    # The version on trial never came up: GRUB started the one before it.
    went_back() {
      local new=$1 now=$2 rev n=""
      rev=$(rev_of "$new")
      hold "$rev"
      # (The rebuild lock: a first-boot build or an update may be running.)
      exec 9>>${lib.escapeShellArg lockFile}
      if ! flock -w 600 9; then
        echo "golem-trial: a rebuild holds the lock: going back waits for the next start" >&2
        return 1
      fi
      if n=$(gen_of "$now"); then
        ${nixEnv} -p "$profiles/system" --switch-generation "$n"
        "$profiles/system/bin/switch-to-configuration" boot
      fi
      ${lib.optionalString (recover != null) ''
        if ! ${recover}/bin/recover "$profiles/system"; then
          echo "golem-trial: recover could not reset the machine's folder (it stays where it is)" >&2
        fi
      ''}
      disarm
      mkdir -p "$(dirname "$note")"
      printf 'from=%s\nto=%s\nat=%s\nwhy=trial\n' "''${rev:-unknown}" "$(rev_of "$now")" "$(date -Is)" > "$note"
      chmod 644 "$note"
      ${lib.optionalString (diary != null) ''
        ${diary}/bin/golem-diary "Went back to the version before" -- job=back why="The new version did not start"
      ''}
      echo "golem-trial: the new version did not come up: back on generation ''${n:-unknown} for good, the new one held"
    }

    # 0 settled, 2 not yet (the new version runs, its desktop is not up yet).
    check() {
      local new now trial
      if [ ! -f "$state" ]; then
        if [ -n "$(env_get golem_trial)" ]; then disarm; fi
        return 0
      fi
      new=$(sed -n 's/^new=//p' "$state")
      now=$(readlink -f "$booted_link")
      trial=$(env_get golem_trial)
      if [ "$now" = "$new" ]; then
        if ${upCheck}; then
          disarm
          echo "golem-trial: the new version came up: it stays"
          return 0
        fi
        return 2
      fi
      if [ "$trial" = tried ]; then
        went_back "$new" "$now"
        return
      fi
      # (A start chosen by hand in the menu, or a GRUB that could not write
      # its environment: the trial is left for the next start.)
      echo "golem-trial: this start is not the version on trial, and the menu did not go back by itself: the trial waits" >&2
      return 0
    }

    watch() {
      local i rc
      for (( i = 0; i < ${toString tries}; i++ )); do
        rc=0
        check || rc=$?
        [ "$rc" = 2 ] || return "$rc"
        sleep ${toString pause}
      done
      echo "golem-trial: the new version's desktop did not come up: the next start goes back" >&2
      return 0
    }

    case "''${1:-}" in
      arm) arm ;;
      watch) watch ;;
      check)
        rc=0
        check || rc=$?
        exit "$rc"
        ;;
      disarm) disarm ;;
      status)
        if [ -f "$state" ]; then cat "$state"; else echo "no trial"; fi
        echo "golem_trial=$(env_get golem_trial)"
        echo "golem_back=$(env_get golem_back)"
        ;;
      *) echo "usage: golem-trial arm|watch|check|disarm|status" >&2; exit 2 ;;
    esac
  '';
}
