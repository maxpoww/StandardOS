# power/low-battery — a sleep on a nearly empty battery never runs it flat.
#
# 2026-11-28, the dev box: unplugged at 21:08, the nightly update on the
# battery at midnight, 10 % at 00:10, and at 00:28 the dock put it to sleep at
# 5 %. Nothing woke it. Sleep still draws power; the last 5 % went, and the
# morning's start was a cold boot — every window, every unsaved thing, gone.
# The dock's own rule ("hibernate after a wake") needs a wake, and a laptop
# nobody touches never has one.
#
# THE LADDER (Max, 2026-11-28: "can we do the sleep at 7% and hibernate at 5%?
# bc the sleep is kind of a message to the user 'connect your pc to keep using
# it'"): the dock sleeps the machine at 7 % — the message — and hibernates it
# at 5 % while it is awake. Asleep, the dock does not run. So THIS is the
# sleeping half:
#
#   a suspend that starts on the battery at 7 % or less (the dock's, the lid's,
#   the power key's, any) sets a wake-up WAIT later. Nobody back by then: the
#   machine wakes and HIBERNATES — the session goes to disk and comes back
#   whole whenever it is plugged in and started. Back earlier (the lid, a key,
#   the charger): the wake-up is called off and nothing happens.
#
# WHY A TIME AND NOT "AT 5 %": a sleeping machine cannot watch its battery
# without waking, and every look is the screen lighting up. systemd's own
# suspend-then-hibernate tries ("hibernate at ≤ 5 %"), but on a battery with a
# firmware alarm — this Lenovo's, at 10 % — it waits for that alarm instead
# and takes the wake it brings for a person's (systemd 260, sleep.c
# execute_s2h + check_wakeup_type): it would never hibernate there. One timed
# wake works on every PC (an RTC alarm, CLOCK_BOOTTIME_ALARM), S3 or s2idle.
# WAIT is 20 minutes: 7 % of a small battery (35 Wh) is 2.5 Wh, an hour of a
# bad s2idle (2–3 W); a hibernated machine loses nothing by going a little
# early. A LOW battery (8–12 %, 2026-12-06) wakes after an hour: two hours of
# that bad sleep (5 % an hour) would empty 8 % before the 2 h guard came.
#
# EVERY SLEEP IS GUARDED (Max, 2026-12-05, after a second lost session — a
# USB-C hub that read "online" while the battery ran flat: "IT HAVE TO BE
# BULLET PROOF"). A sleep that is not nearly empty sets a wake-up too, LONG
# (2 h) later, and that one hibernates whatever the power: a machine put to
# sleep at 40 % and left for two days, or asleep on the charger when it is
# pulled out, never runs flat with the session in memory. It is the lid's own
# rule (power/laptop: suspend-then-hibernate, 2 h) for every sleep — the power
# key's, the dock's, an idle one; the lid's sleep keeps systemd's, and only the
# near-empty wake-up is added to it. A wake-up that finds the machine already
# slept again (a hibernate by someone else while it was asking) stops: it must
# never hibernate a machine just woken by its owner.
#
# No battery — a desktop — and the arm finds nothing to do. A 2 h guard whose
# hibernate was refused to the end sets no more until a restart: a wake-up must
# never just light the machine every two hours.
#
# A MACHINE THAT CANNOT HIBERNATE (2026-12-19): no swap, too little of it for
# what is in memory, a kernel that offers none (the kernel's word and logind's,
# `can_hibernate`). Until then it got no wake-up at all — this file was not
# even on without swap: the dock's hibernate at 5 % was refused and became a
# suspend (launcher battery.rs, "asleep beats flat"), and asleep the battery
# ran flat — the session lost anyway, the disk cut off mid-write, no word why.
# Now it gets the same wake-ups, ON THE BATTERY only (on the charger there is
# nothing for one to do), and its wake-up looks at the battery instead of
# hibernating: at 5 % or less (the dock's hibernate rung, UPower's
# critical) the machine is turned OFF, cleanly — every program asked to end,
# the disks written out — and its next start says why (the notice below);
# above that it goes back to sleep, and that sleep sets the next wake-up from
# the battery it finds: 20 min at 7 % or less, an hour up to 12 %, two hours
# above. So it is woken only while asleep on the battery, and each wake has a
# job (unlike a guard that can only fail, above): it reads the battery and
# ends in a sleep or a clean end, never a flat battery. The same clean end for a
# machine that COULD hibernate but was refused to the end on a nearly empty
# battery: put back to sleep at 5 % or less, it would run flat.
{ config, lib, pkgs, ... }:

let
  low = 7;        # percent: the dock's sleep, Standard's "nearly empty"
  critical = 5;   # percent: the dock's hibernate; where a machine that cannot hibernate is turned off
  wait = 1200;    # seconds asleep, nearly empty, before the wake that hibernates
  mid = 12;       # percent: a low battery…
  midWait = 3600; # …wakes after an hour: a bad sleep (5 %/h) leaves 12 % at 7 % and 8 % at 3 %
  long = 7200;    # seconds asleep before any other sleep hibernates (the lid's 2 h)
  early = 30;     # back this much before the wake-up = a person, not the alarm
  tries = 10;     # a hibernate refused is asked again this many times…
  pause = 3;      # …this many seconds apart

  state = "/run/golem-low-battery";   # "<due> <low|long>": the wake-up's time (/proc/uptime seconds) and kind
  failed = "/run/golem-sleep-guard.failed";   # a guard's hibernate never happened: no more 2 h guards until a restart
  # Turned off on an empty battery: the owner's notice at the next start reads
  # it (golem-notices, as crash-recovery's: the owner may read it, not write it).
  note = "/var/lib/golem-notices/battery-off";
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };

  sleeps = [ "suspend.target" "suspend-then-hibernate.target" ];
  sleepServices = [ "systemd-suspend.service" "systemd-suspend-then-hibernate.service" ];

  tool = pkgs.writeShellApplication {
    name = "golem-low-battery";
    runtimeInputs = [ pkgs.coreutils pkgs.systemd ];
    text = ''
      # Seconds since boot, asleep included (/proc/uptime is the boot clock).
      now() { local u; read -r u _ < /proc/uptime; echo "''${u%.*}"; }

      # The machine's batteries (a mouse's or a headset's says scope=Device).
      batteries() {
        local ps
        for ps in /sys/class/power_supply/*; do
          [ "$(cat "$ps/type" 2>/dev/null)" = Battery ] || continue
          [ "$(cat "$ps/scope" 2>/dev/null)" = Device ] && continue
          echo "$ps"
        done
      }

      # A supply reads online (a USB-C hub's few watts count here too).
      plugged() {
        local ps
        for ps in /sys/class/power_supply/*; do
          case "$(cat "$ps/type" 2>/dev/null)" in
            Mains|USB|USB_C|USB_PD|USB_PD_DRP)
              [ "$(cat "$ps/online" 2>/dev/null)" = 1 ] && return 0 ;;
          esac
        done
        return 1
      }

      # A battery says it charges (or is full).
      charging() {
        local b
        for b in $(batteries); do
          case "$(cat "$b/status" 2>/dev/null)" in Charging|Full) return 0 ;; esac
        done
        return 1
      }

      # Plugged in and a battery "Not charging": a dead battery held on AC
      # (the ASUS X550LC reads 0 % so) — nothing runs down.
      held() {
        local b
        plugged || return 1
        for b in $(batteries); do
          [ "$(cat "$b/status" 2>/dev/null)" = "Not charging" ] && return 0
        done
        return 1
      }

      # A battery runs down for real: "Discharging" with power flowing out
      # (power_now >= 1 W or current_now >= 100 mA). A gauge with no figure
      # does not count (old Acers say "Discharging 0%" on AC).
      draining() {
        local b w a
        for b in $(batteries); do
          [ "$(cat "$b/status" 2>/dev/null)" = Discharging ] || continue
          w=$(cat "$b/power_now" 2>/dev/null) || w=0
          a=$(cat "$b/current_now" 2>/dev/null) || a=0
          # (A size, whatever its sign: some drivers give the current flowing
          # out as a negative number.)
          w=''${w#-}
          a=''${a#-}
          case "$w" in ""|*[!0-9]*) w=0 ;; esac
          case "$a" in ""|*[!0-9]*) a=0 ;; esac
          if [ "$w" -ge 1000000 ] || [ "$a" -ge 100000 ]; then return 0; fi
        done
        return 1
      }

      # A charger that CARRIES the machine, or no battery at all. Plugged in
      # is not enough (2026-12-04, the dev box: a USB-C hub read online for two
      # hours while the battery ran from 5 % to nothing; this said "on the
      # charger", no wake-up was set, and the session was lost).
      carried() {
        [ -z "$(batteries)" ] && return 0
        charging && return 0
        held && return 0
        plugged && ! draining && return 0
        return 1
      }

      # The machine's charge in percent: its batteries' average (two batteries
      # drain one after the other; the average is what is left). Nothing when
      # one cannot be read — never a wake-up on a guess.
      level() {
        local ps cap sum=0 n=0
        for ps in $(batteries); do
          cap=$(cat "$ps/capacity" 2>/dev/null) || return 0
          case "$cap" in ""|*[!0-9]*) return 0 ;; esac
          sum=$(( sum + cap ))
          n=$(( n + 1 ))
        done
        if [ "$n" -gt 0 ]; then echo $(( sum / n )); fi
      }

      # A hibernate can happen: the kernel offers one (not under lockdown:
      # /sys/power/state lists "disk"), and logind would do it — a swap to
      # write to, big enough for what is in memory now. Asked as root it says
      # "yes", or "na" when it cannot; no answer at all leaves the kernel's word.
      can_hibernate() {
        local st said
        read -r st < /sys/power/state || return 1
        case " $st " in *" disk "*) ;; *) return 1 ;; esac
        said=$(busctl call --timeout=5 org.freedesktop.login1 /org/freedesktop/login1 \
          org.freedesktop.login1.Manager CanHibernate 2>/dev/null) || return 0
        case "$said" in *'"yes"'*|*'"challenge"'*) return 0 ;; esac
        return 1
      }

      # Off, cleanly — every program asked to end, the disks written out —
      # and a word for the owner at the next start. Never comes back.
      turn_off() {
        echo "golem-low-battery: the battery is at $1 % and this machine cannot hibernate — turning it off"
        install -d -m 755 ${dirOf note}
        date -Is > ${note}.part && chmod 644 ${note}.part && mv -f ${note}.part ${note}
        systemctl poweroff --check-inhibitors=no
        exit 0
      }

      disarm() {
        rm -f ${state}
        systemctl stop golem-low-battery-wake.timer golem-low-battery-hour.timer golem-sleep-guard.timer 2>/dev/null || true
      }

      case "''${1:-}" in
        arm)    # before a sleep: "arm suspend" or "arm sth" (the lid's suspend-then-hibernate)
          if [ -z "$(batteries)" ]; then disarm; exit 0; fi
          lv=$(level)
          hib=yes act="to hibernate"
          if ! can_hibernate; then
            # (A MACHINE THAT CANNOT HIBERNATE, above.) On the charger, or with
            # no reading to judge by at the wake-up, it gets none.
            hib=no act="to look at the battery (this machine cannot hibernate)"
            if carried || [ -z "$lv" ]; then
              disarm
              echo "golem-low-battery: this machine cannot hibernate; on the charger or with no battery reading — no wake-up"
              exit 0
            fi
          fi
          if ! carried && [ -n "$lv" ] && [ "$lv" -le ${toString low} ]; then
            disarm
            echo "$(( $(now) + ${toString wait} )) low" > ${state}
            systemctl restart golem-low-battery-wake.timer
            echo "golem-low-battery: sleeping on a nearly empty battery ($lv %) — waking in ${toString wait} s $act"
          elif ! carried && [ -n "$lv" ] && [ "$lv" -le ${toString mid} ]; then
            # Two hours of a bad sleep (s2idle with a graphics card awake:
            # 3 W, 5 % an hour) would empty a battery under ${toString mid} % first.
            disarm
            echo "$(( $(now) + ${toString midWait} )) low" > ${state}
            systemctl restart golem-low-battery-hour.timer
            echo "golem-low-battery: sleeping on a low battery ($lv %) — waking in ${toString midWait} s $act"
          elif [ "$hib" = yes ] && [ "''${2:-suspend}" = sth ]; then
            # systemd's suspend-then-hibernate keeps its own 2 h.
            disarm
          elif [ "$hib" = yes ] && [ -e ${failed} ]; then
            # A guard's hibernate was refused to the end since this start:
            # waking every 2 h only to fail would light the machine for nothing.
            disarm
            echo "golem-low-battery: the last guard could not hibernate — no 2 h wake-up until a restart"
          else
            disarm
            echo "$(( $(now) + ${toString long} )) long" > ${state}
            systemctl restart golem-sleep-guard.timer
            echo "golem-low-battery: sleeping — waking in ${toString long} s $act unless woken first"
          fi
          ;;
        back)   # after a suspend
          [ -r ${state} ] || exit 0
          read -r due _ < ${state}
          if [ "$(( $(now) + ${toString early} ))" -lt "$due" ]; then
            echo "golem-low-battery: back before the wake-up — called off"
            disarm
          fi
          ;;
        wake)   # the wake-up itself
          kind=low
          [ -r ${state} ] && read -r _ kind < ${state}
          rm -f ${state}
          started=$(now)
          if ! can_hibernate; then
            # (A MACHINE THAT CANNOT HIBERNATE, above.) On the charger: nothing
            # (awake, it sleeps again when left idle). Nearly empty: off,
            # cleanly. Else asleep again; that sleep sets the next wake-up.
            if charging || held; then
              echo "golem-low-battery: woke on the charger — nothing to do"
              exit 0
            fi
            lv=$(level)
            if [ -n "$lv" ] && [ "$lv" -le ${toString critical} ]; then
              turn_off "$lv"
            fi
            echo "golem-low-battery: this machine cannot hibernate; the battery is at ''${lv:-an unread level} % — asleep again"
            systemctl suspend --check-inhibitors=no
            exit 0
          fi
          if [ "$kind" = long ]; then
            # Asleep 2 h: hibernate on the charger too (the lid's rule).
            echo "golem-low-battery: asleep ${toString long} s — hibernating"
          else
            # Only a battery that CHARGES now calls it off: just woken, a weak
            # charger's draw cannot be judged (asleep it may carry the machine,
            # awake it does not).
            if charging || held; then
              echo "golem-low-battery: woke on the charger — nothing to do"
              exit 0
            fi
            echo "golem-low-battery: nobody came back — hibernating"
          fi
          # A nearly empty battery beats whatever holds sleep off; the lock
          # before sleep (a delay, not a block) still comes first.
          #
          # ASKED AGAIN WHILE REFUSED (2026-11-30, the dev box: the wake-up
          # came at 21:40:57 and logind answered "Action suspend already in
          # progress, refusing requested hibernate operation" — the sleep it
          # woke from was not over yet. The machine then sat awake on the lock
          # screen at 5 % until the dock hibernated it 4 min later.) The unit
          # waits for the sleep's own service (After=), and a refusal is asked
          # again for up to ${toString (tries * pause)} s. Still refused: a
          # suspend, which sets the next wake-up (asleep beats flat).
          for try in $(seq ${toString tries}); do
            # Slept meanwhile (the boot clock jumped: someone else's
            # hibernate, a suspend): the owner may be back — never hibernate
            # a machine just woken.
            if [ "$(( $(now) - started ))" -gt ${toString (tries * pause + 30)} ]; then
              echo "golem-low-battery: the machine slept meanwhile — stopping"
              exit 0
            fi
            if out=$(systemctl hibernate --check-inhibitors=no 2>&1); then
              exit 0
            fi
            echo "golem-low-battery: hibernate refused (''${out:-no reason}) — try $try of ${toString tries}"
            sleep ${toString pause}
            if [ "$kind" = low ] && charging; then
              echo "golem-low-battery: the charger came — nothing to do"
              exit 0
            fi
          done
          # Refused to the end on a nearly empty battery, off the charger: a
          # suspend there runs flat. Off, cleanly, as on a machine that cannot.
          lv=$(level)
          if ! charging && ! held && [ -n "$lv" ] && [ "$lv" -le ${toString critical} ]; then
            turn_off "$lv"
          fi
          echo "golem-low-battery: hibernate refused ${toString tries} times — suspending instead"
          if [ "$kind" = long ]; then : > ${failed}; fi
          systemctl suspend --check-inhibitors=no
          ;;
        *) echo "usage: golem-low-battery arm [suspend|sth]|back|wake" >&2; exit 2 ;;
      esac
    '';
  };

  oneshot = verb: {
    Type = "oneshot";
    ExecStart = "${lib.getExe tool} ${verb}";
  };

  # The next start's word, once, when the battery's end turned the machine off.
  notice = pkgs.writeShellScript "golem-battery-off-notice" ''
    [ -f ${note} ] || exit 0
    seen="''${XDG_STATE_HOME:-$HOME/.local/state}/golem/battery-off-seen"
    if [ -f "$seen" ] && [ "$seen" -nt ${note} ]; then exit 0; fi
    ${pkgs.libnotify}/bin/notify-send -a Golem "$(${golemSay}/bin/golem-say "Golem turned the computer off")" \
      "$(${golemSay}/bin/golem-say "It was asleep with the battery nearly empty, and this computer cannot hibernate, so Golem turned it off cleanly before the battery ran out. What was open could not be kept.")"
    ${pkgs.coreutils}/bin/mkdir -p "''${seen%/*}"; ${pkgs.coreutils}/bin/touch "$seen"
  '';
in
{
  # On every laptop, swap or not (until 2026-12-19 only with swap: a machine
  # without one got no wake-up and ran flat asleep; see the top).
  config = {
    environment.systemPackages = [ tool ];

    # UPower is the last line, for when the dock is not there to act: at 4 %
    # it hibernates (a machine that cannot: UPower turns it off, its own
    # fallback after asking logind). Until 2026-12-05 it was the stock "hybrid sleep at 2 %",
    # and at 2 % the dev box's battery died while the image was being written
    # (`PM: Image not found` at the next start): a 32 GB machine's image is
    # ~10 GB of memory and takes its time. Low and critical follow the dock's
    # ladder (10 %, 5 %).
    services.upower = {
      percentageLow = lib.mkDefault 10;
      percentageCritical = lib.mkDefault 5;
      percentageAction = lib.mkDefault 4;
      criticalPowerAction = lib.mkDefault "Hibernate";
    };
    # UPower reads its settings only as it starts, and NixOS does not restart it
    # when they change: the switch of 2026-12-05 left it on the old 2 % until a
    # reboot. Its settings file is its restart trigger.
    systemd.services.upower.restartTriggers = lib.mkIf config.services.upower.enable
      [ config.environment.etc."UPower/UPower.conf".source ];

    systemd.services.golem-low-battery-arm = {
      description = "Set a wake-up that hibernates a sleep left too long or on a nearly empty battery";
      wantedBy = [ "suspend.target" ];
      before = [ "systemd-suspend.service" ];
      serviceConfig = oneshot "arm suspend";
    };

    systemd.services.golem-low-battery-arm-sth = {
      description = "Set a wake-up that hibernates a suspend-then-hibernate on a nearly empty battery";
      wantedBy = [ "suspend-then-hibernate.target" ];
      before = [ "systemd-suspend-then-hibernate.service" ];
      serviceConfig = oneshot "arm sth";
    };

    systemd.services.golem-low-battery-back = {
      description = "Call off the low-battery wake-up when someone came back";
      wantedBy = sleeps;
      after = sleepServices;
      serviceConfig = oneshot "back";
    };

    systemd.timers.golem-low-battery-wake = {
      description = "Wake a machine left asleep on a nearly empty battery";
      timerConfig = {
        OnActiveSec = wait;
        WakeSystem = true;
        AccuracySec = "1s";
        RemainAfterElapse = false;
      };
    };

    systemd.timers.golem-low-battery-hour = {
      description = "Wake a machine left asleep on a low battery";
      timerConfig = {
        OnActiveSec = midWait;
        WakeSystem = true;
        AccuracySec = "1s";
        RemainAfterElapse = false;
        Unit = "golem-low-battery-wake.service";
      };
    };

    systemd.timers.golem-sleep-guard = {
      description = "Wake a machine left asleep for hours, to hibernate it";
      timerConfig = {
        OnActiveSec = long;
        WakeSystem = true;
        AccuracySec = "1s";
        RemainAfterElapse = false;
        Unit = "golem-low-battery-wake.service";
      };
    };

    systemd.services.golem-low-battery-wake = {
      description = "Hibernate a machine left asleep on a nearly empty battery";
      # The wake-up comes as the sleep ends: its service first (logind
      # refuses a hibernate while the suspend is still its action).
      after = sleepServices;
      serviceConfig = oneshot "wake";
    };

    systemd.user.services.golem-battery-off-notice = {
      description = "Golem: say so after turning the computer off on an empty battery";
      wantedBy = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      serviceConfig = { Type = "oneshot"; ExecStartPre = "${pkgs.coreutils}/bin/sleep 15"; ExecStart = "${notice}"; };
    };
  };
}
