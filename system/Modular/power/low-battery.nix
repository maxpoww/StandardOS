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

      # On the charger — or no battery at all.
      on_mains() {
        local ps battery=no
        for ps in /sys/class/power_supply/*; do
          [ -r "$ps/type" ] || continue
          case "$(cat "$ps/type")" in
            Mains|USB|USB_C|USB_PD)
              [ "$(cat "$ps/online" 2>/dev/null)" = 1 ] && return 0 ;;
            Battery)
              # A mouse's or a headset's battery says scope=Device: not ours.
              [ "$(cat "$ps/scope" 2>/dev/null)" = Device ] || battery=yes ;;
          esac
        done
        [ "$battery" = no ]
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
          if on_mains || ! nearly_empty; then disarm; exit 0; fi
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
          if on_mains; then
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
            if on_mains; then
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
