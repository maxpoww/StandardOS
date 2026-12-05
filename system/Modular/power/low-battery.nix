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
# early.
#
# Gated on disk swap (a hibernate needs it, as power/laptop's lid does). No
# battery — a desktop — and the arm finds nothing to do.
{ config, lib, pkgs, ... }:

let
  low = 7;        # percent: the dock's sleep, Standard's "nearly empty"
  wait = 1200;    # seconds asleep before the wake that hibernates
  early = 30;     # back this much before the wake-up = a person, not the alarm
  tries = 10;     # a hibernate refused is asked again this many times…
  pause = 3;      # …this many seconds apart

  state = "/run/golem-low-battery";   # the wake-up's due time, in /proc/uptime seconds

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

      # Every battery of the machine at or under ${toString low} % (one we cannot
      # read: not low — never a wake-up on a guess).
      nearly_empty() {
        local ps cap found=no
        for ps in /sys/class/power_supply/*; do
          [ "$(cat "$ps/type" 2>/dev/null)" = Battery ] || continue
          [ "$(cat "$ps/scope" 2>/dev/null)" = Device ] && continue
          cap=$(cat "$ps/capacity" 2>/dev/null) || return 1
          case "$cap" in ""|*[!0-9]*) return 1 ;; esac
          [ "$cap" -le ${toString low} ] || return 1
          found=yes
        done
        [ "$found" = yes ]
      }

      disarm() {
        rm -f ${state}
        systemctl stop golem-low-battery-wake.timer 2>/dev/null || true
      }

      case "''${1:-}" in
        arm)    # before a suspend
          if carried || ! nearly_empty; then disarm; exit 0; fi
          echo "$(( $(now) + ${toString wait} ))" > ${state}
          systemctl restart golem-low-battery-wake.timer
          echo "golem-low-battery: sleeping on a nearly empty battery — waking in ${toString wait} s to hibernate"
          ;;
        back)   # after a suspend
          [ -r ${state} ] || exit 0
          due=$(cat ${state})
          if [ "$(( $(now) + ${toString early} ))" -lt "$due" ]; then
            echo "golem-low-battery: back before the wake-up — called off"
            disarm
          fi
          ;;
        wake)   # the wake-up itself
          rm -f ${state}
          # Only a battery that CHARGES now calls it off: just woken, a weak
          # charger's draw cannot be judged (asleep it may carry the machine,
          # awake it does not).
          if charging || held; then
            echo "golem-low-battery: woke on the charger — nothing to do"
            exit 0
          fi
          echo "golem-low-battery: nobody came back — hibernating"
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
            if out=$(systemctl hibernate --check-inhibitors=no 2>&1); then
              exit 0
            fi
            echo "golem-low-battery: hibernate refused (''${out:-no reason}) — try $try of ${toString tries}"
            sleep ${toString pause}
            if charging; then
              echo "golem-low-battery: the charger came — nothing to do"
              exit 0
            fi
          done
          echo "golem-low-battery: hibernate refused ${toString tries} times — suspending instead"
          systemctl suspend --check-inhibitors=no
          ;;
        *) echo "usage: golem-low-battery arm|back|wake" >&2; exit 2 ;;
      esac
    '';
  };

  oneshot = verb: {
    Type = "oneshot";
    ExecStart = "${lib.getExe tool} ${verb}";
  };
in
{
  config = lib.mkIf (config.swapDevices != [ ]) {
    environment.systemPackages = [ tool ];

    # UPower is the last line, for when the dock is not there to act: at 4 %
    # it hibernates. Until 2026-12-05 it was the stock "hybrid sleep at 2 %",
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
    systemd.services.upower.restartTriggers = [ config.environment.etc."UPower/UPower.conf".source ];

    systemd.services.golem-low-battery-arm = {
      description = "Set a wake-up to hibernate a sleep on a nearly empty battery";
      wantedBy = sleeps;
      before = sleepServices;
      serviceConfig = oneshot "arm";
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

    systemd.services.golem-low-battery-wake = {
      description = "Hibernate a machine left asleep on a nearly empty battery";
      # The wake-up comes as the sleep ends: its service first (logind
      # refuses a hibernate while the suspend is still its action).
      after = sleepServices;
      serviceConfig = oneshot "wake";
    };
  };
}
