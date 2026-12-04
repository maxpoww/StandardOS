# base/update-wait-commands — the programs of ./update-wait.nix (its header
# says what they are for), in a file of their own so that the check builds
# them alone (checks.update-wait: ./update-wait-test.nix).
{ pkgs, lib, owner, hasDesktop, holdDays, busyMostDays, diary ? null }:

let
  # Where the desktop may read it (the folder is 0755, its files 0644; only
  # root writes there). These files never leave the machine.
  notes = "/var/lib/golem-notices";
  holdFile = "${notes}/update-hold-until";
in
rec {
  held = pkgs.writeShellApplication {
    name = "golem-update-held";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # Answers 0 and prints when the hold ends (seconds since 1970) while
      # updates are held; answers 1 when they are not.
      f=${holdFile}
      [ -f "$f" ] || exit 1
      until=""
      IFS= read -r until < "$f" || true
      [[ "$until" =~ ^[0-9]{1,12}$ ]] || exit 1
      now=$(date +%s)
      # Further away than a hold can be is no hold (it was set while the
      # clock was wrong: a dead clock battery, then the network's time).
      if [ "$until" -gt "$now" ] && [ "$until" -le $(( now + ${toString holdDays} * 86400 + 3600 )) ]; then
        echo "$until"
        exit 0
      fi
      exit 1
    '';
  };

  # A HOLD DOES NOT FOLLOW A HOLD (review, 2026-11-25). The owner may start
  # this job without a password, and so may any program that runs as them:
  # asked again every thirteen days, a hold that "ends by itself" never
  # ended, and a computer could be kept from its updates for good, quietly.
  # So: one WINDOW of two weeks. Inside it the hold may be ended and taken
  # up again as often as the owner likes — it ends on the same day. Once the
  # window is over, a new one opens only after a nightly run has had its
  # turn (or after two more weeks, on a computer that has no such run).
  # Asking while held changes nothing. What is refused is a line in the
  # diary, where the owner is told things.
  hold = pkgs.writeShellApplication {
    name = "golem-update-hold";
    runtimeInputs = [ pkgs.coreutils held ];
    text = ''
      # golem-update-hold on | off — root's half of `update hold`.
      golem-diary() { ${if diary != null then ''${diary}/bin/golem-diary "$@"'' else ":"}; }
      window=${holdFile}.window
      number() {  # number FILE: its first line when that is a time, else 0
        local n=""
        if [ -s "$1" ]; then IFS= read -r n < "$1" || true; fi
        if [[ "$n" =~ ^[0-9]{1,12}$ ]]; then echo "$n"; else echo 0; fi
      }
      put() {  # put FILE VALUE: whole or not at all, readable by the desktop
        echo "$2" > "$1.new" && chmod 644 "$1.new" && mv -f "$1.new" "$1"
      }
      case "''${1:-}" in
        on)
          install -d -m 755 ${notes}
          # Held already: asking again does not make it longer.
          if golem-update-held > /dev/null; then exit 0; fi
          now=$(date +%s)
          span=$(( ${toString holdDays} * 86400 ))
          last=$(number "$window")
          # (Further away than a window can end: the clock was wrong then.)
          if [ "$last" -gt $(( now + span + 3600 )) ]; then last=0; fi
          ran=$(number ${notes}/update-ok)
          if [ "$last" -gt "$now" ]; then
            # The window still runs (the hold was ended early): the same end.
            put ${holdFile} "$last"
            golem-diary "Updates are held again" -- job=hold who=you undo=hold-off
          elif [ "$last" = 0 ] || [ "$ran" -gt "$last" ] || [ "$now" -ge $(( last + span )) ]; then
            put ${holdFile} $(( now + span ))
            put "$window" $(( now + span ))
            golem-diary "Updates are held for two weeks" -- job=hold who=you undo=hold-off
          else
            echo "golem-update-hold: the last hold ended on $(date -d "@$last" '+%F'); a nightly update has its turn before the next one" >&2
            golem-diary "Updates could not be held again yet" -- job=hold who=you ok=no why="An update comes first"
          fi
          ;;
        off)
          if [ -e ${holdFile} ]; then
            rm -f ${holdFile}
            golem-diary "Updates are no longer held" -- job=hold who=you
          fi
          ;;
        *) echo "golem-update-hold: on, or off" >&2; exit 2 ;;
      esac
    '';
  };

  busy = pkgs.writeShellApplication {
    name = "golem-busy";
    runtimeInputs = [ pkgs.coreutils pkgs.findutils ];
    # Answers 0 while the owner's session says a game or a film fills the
    # screen: a plain file, touched in the last two minutes.
    text =
      if !hasDesktop then ''
        exit 1   # no desktop here: nobody is ever busy
      '' else ''
        # (GOLEM_BUSY_RUN: the check's own runtime folder, checks.update-wait.)
        run="''${GOLEM_BUSY_RUN:-}"
        if [ -z "$run" ]; then
          uid=$(id -u ${lib.escapeShellArg owner} 2>/dev/null) || exit 1
          run="/run/user/$uid"
        fi
        found=$(find "$run/standard" -maxdepth 1 -name busy -type f -mmin -2 2>/dev/null || true)
        [ -n "$found" ] || exit 1
        # (A file dated in the future would be "fresh" for as long as that
        # future lasts: touched just now is within the minute, either side.)
        touched=$(stat -c %Y "$found" 2>/dev/null) || exit 1
        [ "$touched" -le $(( $(date +%s) + 60 )) ]
      '';
  };

  # ON THE BATTERY (2026-12-04). On 28-Nov the nightly jobs ran on the dev
  # box's battery and took its last charge: it died in the night and the
  # session was lost. The nightly update waits for the charger now
  # (golem-wait-busy --charger, below).
  unplugged = pkgs.writeShellApplication {
    name = "golem-unplugged";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # Answers 0, and prints the charge (%), while this computer runs on its
      # battery: a battery of its own (not a mouse's: scope Device), and no
      # charger, USB-C port or dock feeding it. A computer with no battery is
      # never unplugged. (GOLEM_POWER_SUPPLY: the check's own folder.)
      ps="''${GOLEM_POWER_SUPPLY:-/sys/class/power_supply}"
      fed=0 bat=0 charge=""
      for s in "$ps"/*; do
        [ -r "$s/type" ] || continue
        type=$(cat "$s/type" 2>/dev/null || true)
        if [ "$type" = Battery ]; then
          [ "$(cat "$s/scope" 2>/dev/null || true)" = Device ] && continue
          bat=1
          c=$(cat "$s/capacity" 2>/dev/null || true)
          if [[ "$c" =~ ^[0-9]{1,3}$ ]] && { [ -z "$charge" ] || [ "$c" -gt "$charge" ]; }; then charge=$c; fi
        elif [ "$(cat "$s/online" 2>/dev/null || true)" = 1 ]; then
          fed=1
        fi
      done
      { [ "$bat" = 1 ] && [ "$fed" = 0 ]; } || exit 1
      echo "''${charge:-0}"
    '';
  };

  waitBusy = pkgs.writeShellApplication {
    name = "golem-wait-busy";
    runtimeInputs = [ busy unplugged pkgs.coreutils ];
    text = ''
      # golem-wait-busy [--unless FILE] [--charger]: waits while the owner is
      # busy, and answers 0 when the job may start. With --unless, a job the
      # owner asked for (FILE is there) does not wait — asked before the wait,
      # or while it lasts ("Update now" pressed in the middle of a film).
      # With --charger it also waits while the computer runs on its battery
      # (the nightly update: the build and the downloads drained a laptop flat
      # on 28-Nov); after the same days at most it goes ahead on a battery at
      # least half full, never on one below that.
      unless="" charger=0
      while [ $# -gt 0 ]; do
        case "$1" in
          --unless) unless=''${2:-}; shift ;;
          --charger) charger=1 ;;
        esac
        shift
      done
      asked() { [ -n "$unless" ] && [ -e "$unless" ]; }
      onbattery() { [ "$charger" = 1 ] && golem-unplugged > /dev/null; }
      if asked; then exit 0; fi
      # WHILE IT ONLY WAITS, IT IS NOT AN UPDATE RUNNING. The idle sleep waits
      # for a running update (home/idle.nix, golem-idle-suspend): a nightly
      # run waiting here for the charger would keep a laptop awake on the very
      # battery it is sparing. This mark says "waiting, not working" for as
      # long as the wait lasts (root's: /run). (GOLEM_WAIT_MARK: the check's.)
      mark="''${GOLEM_WAIT_MARK:-/run/golem-update-waits}"
      if [ "$charger" = 1 ]; then
        trap 'rm -f "$mark"' EXIT
        { : > "$mark"; } 2>/dev/null || true
      fi
      # (GOLEM_BUSY_STEP and GOLEM_BUSY_MOST are the check's, as golem-busy's
      # GOLEM_BUSY_RUN is: checks.update-wait.)
      step="''${GOLEM_BUSY_STEP:-60}"
      most="''${GOLEM_BUSY_MOST:-$(( ${toString busyMostDays} * 86400 ))}"
      # COUNTED FROM THIS WAIT'S OWN START, kept nowhere but here (review,
      # 2026-11-25): the count used to live in one file for every waiter,
      # cleared whenever any of them found the owner free — so a program
      # could start the three days over for the browser's lane, for ever, by
      # making the nightly run look in at the right second.
      start=$(date +%s)
      said=0 saidbat=0
      while golem-busy || onbattery; do
        if asked; then exit 0; fi
        now=$(date +%s)
        # (A clock set back while it waited: counted from then.)
        if [ "$now" -lt "$start" ]; then start=$now; fi
        if [ $(( now - start )) -ge "$most" ]; then
          # The days are up. On a battery below half, still not: a run that
          # empties it loses the session (it waits on, for the charger).
          charge=$(golem-unplugged 2>/dev/null || echo 100)
          if [ "$charger" = 0 ] || [ "$charge" -ge 50 ]; then
            echo "golem-wait-busy: waited ${toString busyMostDays} days for a quiet moment — going ahead"
            exit 0
          fi
        fi
        if golem-busy; then
          if [ "$said" = 0 ]; then
            echo "golem-wait-busy: a game or a film fills the screen — waiting for it to end"
            said=1
          fi
        elif [ "$saidbat" = 0 ]; then
          echo "golem-wait-busy: on the battery ($(golem-unplugged 2>/dev/null || echo "?") %) — waiting for the charger"
          saidbat=1
        fi
        sleep "$step"
      done
      exit 0
    '';
  };
}
