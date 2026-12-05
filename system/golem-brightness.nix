# brightness — the backlight that follows the panel, not a hardcoded name.
#
# Max hit this for years: brightness worked with `intel_backlight`, then a stint
# where he had to use `nvidia_0`, then back — and swapped the name by hand in
# hyprland.lua each time. Root cause (studied on his lenovo, 2026-09-24): on a
# hybrid laptop the internal panel's backlight is owned by whichever GPU is
# DRIVING the panel. `intel_backlight` → `card2-eDP-1` (connected, on the iGPU)
# today; `nvidia_0` → the dGPU (its eDP disconnected now) — which is why it stopped
# working. A fixed device name is wrong by construction, and `brightnessctl`'s own
# auto-pick ignores which connector is live (so the keys can hit a dead backlight
# and look broken "out of the box").
#
# So Standard doesn't store a name — it FINDS the backlight tied to the connected
# internal panel at press time and drives that. Adapts to the mux with zero config,
# on any machine. The brightness keys call `brightness` instead of
# `brightnessctl -d <guess>`. Permissions come from the owner being in `video` +
# brightnessctl's own udev rule (already set) — no setuid, no root.
{ config, lib, pkgs, ... }:

let
  pick = ''
      # Pick the backlight driving the ACTIVE internal panel: a connected eDP/LVDS
      # connector, then the /sys/class/backlight entry pointing at that connector
      # (or its GPU). Falls back to the first raw-type backlight, then anything.
      pick() {
        for con in /sys/class/drm/card*-eDP-* /sys/class/drm/card*-LVDS-*; do
          [ -e "$con/status" ] || continue
          [ "$(cat "$con/status" 2>/dev/null)" = connected ] || continue
          conpath=$(readlink -f "$con")
          gpu=$(readlink -f "$con/../device")
          for bl in /sys/class/backlight/*; do
            [ -e "$bl" ] || continue
            bld=$(readlink -f "$bl/device")
            case "$bld" in
              "$conpath"|"$gpu"|"$gpu"/*) basename "$bl"; return 0 ;;
            esac
          done
        done
        for bl in /sys/class/backlight/*; do
          [ -e "$bl" ] || continue
          [ "$(cat "$bl/type" 2>/dev/null)" = raw ] && { basename "$bl"; return 0; }
        done
        for bl in /sys/class/backlight/*; do [ -e "$bl" ] && { basename "$bl"; return 0; }; done
        return 1
      }
  '';

  # Whether i2c bus $1 (i2c-N) is a screen's: a connector's `ddc` link points
  # at it, or it hangs under a DRM connector (DisplayPort AUX, MST). Run by
  # udev for each /dev/i2c-N (the rule at the bottom).
  ddcBusOfAScreen = pkgs.writeShellScript "golem-ddc-bus-of-a-screen" ''
    adapter=$(${pkgs.coreutils}/bin/readlink -f "/sys/bus/i2c/devices/$1") || exit 1
    [ -d "$adapter" ] || exit 1
    for link in /sys/class/drm/card*-*/ddc; do
      [ -e "$link" ] || continue
      [ "$(${pkgs.coreutils}/bin/readlink -f "$link")" = "$adapter" ] && exit 0
    done
    case "$(${pkgs.coreutils}/bin/basename "$(${pkgs.coreutils}/bin/dirname "$adapter")")" in
      card[0-9]*-*) exit 0 ;;
    esac
    exit 1
  '';

  ddcUdevRules = pkgs.writeTextFile {
    name = "golem-ddc-udev-rules";
    destination = "/etc/udev/rules.d/60-golem-ddc.rules";
    text = ''
      SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", GROUP="i2c", MODE="0660"
      SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", PROGRAM="${ddcBusOfAScreen} %k", TAG+="uaccess"
    '';
  };

  # Apple's own displays (Studio Display, Pro Display XDR) have no DDC/CI:
  # their brightness is a USB HID control, on the display's USB link. asdcontrol
  # speaks it through the kernel's hiddev node (the tool Omarchy ships too;
  # there behind sudo, here the seat's user is given the node itself).
  asdcontrol = pkgs.stdenv.mkDerivation rec {
    pname = "asdcontrol";
    version = "0.6.0";
    src = pkgs.fetchurl {
      url = "https://github.com/omakasui/asdcontrol/archive/refs/tags/v${version}.tar.gz";
      sha256 = "3112a6d5fc51a204c96ef9d27187577c6efc80b952e37a77969efbd0124e81d3";
    };
    installPhase = "install -Dm755 asdcontrol $out/bin/asdcontrol";
    meta.license = lib.licenses.gpl2Only;
  };

  # The seat's user may open an Apple display's HID node (the products
  # asdcontrol knows: Studio Display 2022/2026, Studio Display XDR, Pro Display
  # XDR), and nothing else's. Numbered 60 for the reason the DDC rule is.
  appleDisplayUdevRules = pkgs.writeTextFile {
    name = "golem-apple-display-udev-rules";
    destination = "/etc/udev/rules.d/60-golem-apple-display.rules";
    text = ''
      SUBSYSTEM=="usbmisc", KERNEL=="hiddev[0-9]*", ATTRS{idVendor}=="05ac", ATTRS{idProduct}=="1114|1116|1118|9243", TAG+="uaccess"
    '';
  };

  brightnessTool = pkgs.writeShellApplication {
    name = "brightness";
    runtimeInputs = [ pkgs.brightnessctl pkgs.coreutils pkgs.ddcutil pkgs.jq pkgs.util-linux pkgs.gawk asdcontrol ];
    # shellcheck: the /sys globs are intentional and guarded.
    text = ''
${pick}
      # THE SCREEN YOU ARE ON (Hyprland's focused screen). The laptop's own panel
      # (eDP, LVDS, DSI) is its backlight, as always; any other screen is asked
      # over DDC/CI, the monitor's own brightness through the video cable (Max,
      # 2026-12-03, a TCL 27R94 on USB-C: "if we can control monitor brightness
      # from the pc will be better"). So the keys, the gear's slider, the
      # Brightness page and the level they show all follow the screen under your
      # hand. A screen that cannot be reached that way (DDC/CI off in its menu,
      # most TVs, a monitor in standby) leaves them to the laptop's panel while
      # that panel is on — never to a panel the closed lid has turned off (keys
      # pressed there took it to 0: black when the lid opened).
      focused() {
        [ -n "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || return 1
        command -v hyprctl >/dev/null 2>&1 || return 1
        hyprctl -j monitors 2>/dev/null | jq -r 'first(.[] | select(.focused) | .name) // empty'
      }

      # The screen's DDC/CI bus: its CONNECTED connector's `ddc` link, an i2c
      # adapter, as /dev/i2c-N (two cards of a hybrid laptop may both have a
      # "DP-1"). A connector without that link (a dock or an MST hub) is looked up
      # in ddcutil's own map of monitors to buses, made at most once a minute (it
      # reads every bus it may open: about a second). The buses a user may open
      # at all are Golem's udev rule's (below).
      ddc_bus() {
        for con in /sys/class/drm/card*-"$1"; do
          [ -e "$con/ddc" ] || continue
          [ "$(cat "$con/status" 2>/dev/null)" = connected ] || continue
          bus=$(basename "$(readlink -f "$con/ddc")")
          if [ -r "/dev/$bus" ] && [ -w "/dev/$bus" ]; then echo "''${bus#i2c-}"; return 0; fi
        done
        map="''${XDG_RUNTIME_DIR:-/tmp}/golem/ddc-map"
        mkdir -p "$(dirname "$map")"
        if [ ! -e "$map" ] || [ $(($(date +%s) - $(stat -c %Y "$map"))) -ge 60 ]; then
          # "card2-DP-1 /dev/i2c-19" per monitor that answers (not the "Invalid display" ones)
          { ddcutil detect --terse 2>/dev/null || true; } |
            awk '/^Display [0-9]/{d=1} /^Invalid display/{d=0} d && /I2C bus:/{bus=$3} d && /DRM connector:/{print $3, bus}' > "$map.tmp" || true
          mv -f "$map.tmp" "$map"
        fi
        while read -r conn dev; do
          case "$conn" in
            *-"$1")
              if [ -r "$dev" ] && [ -w "$dev" ]; then echo "''${dev#/dev/i2c-}"; return 0; fi ;;
          esac
        done < "$map"
        return 1
      }

      # brightnessctl's words for a DDC/CI screen: `-m` (the machine line the dock
      # reads: name,class,current,NN%,max), `set NN%`, `set NN%+` or `+NN%`,
      # `set NN%-` or `-NN%`, a raw value; nothing = the human lines. On the
      # monitor's own scale, straight (its menu's numbers). Fails when the
      # monitor does not answer, so the caller falls back to the panel.
      ddc() {
        name=$1; bus=$2; shift 2
        dir="''${XDG_RUNTIME_DIR:-/tmp}/golem"; mkdir -p "$dir"
        state="$dir/ddc-$bus"
        machine=0; want=""
        while [ $# -gt 0 ]; do
          case "$1" in
            -m|--machine-readable) machine=1 ;;
            set|s) if [ $# -gt 1 ]; then shift; want=$1; fi ;;
          esac
          shift
        done
        # The level, under the bus's lock (the keys repeat): what was read from
        # the monitor or set in the last ten seconds stands (its own menu may
        # move it: ten seconds after the last real read or write it is asked
        # again — a plain read never renews it); a screen that did not answer is
        # not asked again for a minute (each try costs a second).
        exec 9>"$state.lock"; flock 9
        now=$(date +%s)
        if [ -e "$state.dead" ] && [ $((now - $(stat -c %Y "$state.dead"))) -lt 60 ]; then return 1; fi
        cur=""; max=""
        if [ -e "$state" ] && [ $((now - $(stat -c %Y "$state"))) -lt 10 ]; then read -r cur max < "$state" || true; fi
        case "$cur$max" in
          ""|*[!0-9]*)
            # "VCP 10 C <current> <max>"
            line=$(ddcutil --bus "$bus" --brief getvcp 10 2>/dev/null) || { touch "$state.dead"; return 1; }
            read -r _ _ _ cur max <<< "$line" || true
            case "$cur$max" in ""|*[!0-9]*) touch "$state.dead"; return 1 ;; esac
            if [ "$max" -eq 0 ]; then touch "$state.dead"; return 1; fi
            echo "$cur $max" > "$state" ;;
        esac
        if [ -n "$want" ]; then
          n=''${want//[^0-9]/}; n=''${n:-0}
          case "$want" in
            +*%|*%+) new=$((cur + (n * max + 50) / 100)) ;;
            -*%|*%-) new=$((cur - (n * max + 50) / 100)) ;;
            *%) new=$(((n * max + 50) / 100)) ;;
            +*|*+) new=$((cur + n)) ;;
            -*|*-) new=$((cur - n)) ;;
            *) new=$n ;;
          esac
          if [ "$new" -lt 0 ]; then new=0; fi
          if [ "$new" -gt "$max" ]; then new=$max; fi
          cur=$new
          echo "$cur $max" > "$state"
          echo "$cur" > "$state.want"
        fi
        flock -u 9
        # ONE WRITER sends the newest level (a DDC write takes 50–100 ms; 30 key
        # repeats a second queued one by one kept the screen changing for
        # seconds after the key was let go): whoever holds the writer's lock
        # writes until the wanted level stops moving; the others leave theirs
        # and go. The writer looks once more after letting go, for a level
        # that came while it held the lock.
        if [ -n "$want" ]; then
          exec 8>"$state.write"
          last=""
          while flock -n 8; do
            while target=$(cat "$state.want" 2>/dev/null) && [ -n "$target" ] && [ "$target" != "$last" ]; do
              ddcutil --bus "$bus" --noverify setvcp 10 "$target" >/dev/null 2>&1 || { touch "$state.dead"; flock -u 8; return 1; }
              last=$target
            done
            flock -u 8
            [ "$(cat "$state.want" 2>/dev/null)" != "$last" ] || break
          done
        fi
        pct=$(((cur * 100 + max / 2) / max))
        if [ "$machine" -eq 1 ]; then
          echo "ddc:$name,ddc,$cur,$pct%,$max"
        else
          printf "Device 'ddc:%s' of class 'ddc':\n\tCurrent brightness: %s (%s%%)\n\tMax brightness: %s\n" "$name" "$cur" "$pct" "$max"
        fi
      }

      # Whether screen $1 is one of Apple's own (no DDC/CI: USB HID instead).
      is_apple() {
        hyprctl -j monitors 2>/dev/null | jq -e --arg n "$1" \
          'any(.[]; .name == $n and .make == "Apple Computer Inc" and (.model | test("StudioDisplay|ProDisplayXDR|Studio XDR")))' >/dev/null 2>&1
      }

      # The Apple display's HID node: the first one asdcontrol recognises among
      # those this user may open; remembered while it stays a node. (With two
      # Apple displays the first one answers for both: the node does not say
      # which video connector it belongs to.) GOLEM_BRIGHTNESS_HIDDEV: the
      # nodes to look at, for the test.
      apple_dev() {
        dir="''${XDG_RUNTIME_DIR:-/tmp}/golem"; mkdir -p "$dir"
        if [ -r "$dir/apple-hiddev" ]; then
          read -r node < "$dir/apple-hiddev" || node=""
          if [ -n "$node" ] && [ -c "$node" ] && [ -r "$node" ] && [ -w "$node" ]; then echo "$node"; return 0; fi
        fi
        nodes=()
        # shellcheck disable=SC2086
        for n in ''${GOLEM_BRIGHTNESS_HIDDEV:-/dev/usb/hiddev* /dev/hiddev*}; do
          if [ -c "$n" ] && [ -r "$n" ] && [ -w "$n" ]; then nodes+=("$n"); fi
        done
        [ ''${#nodes[@]} -gt 0 ] || return 1
        node=$(asdcontrol --silent --detect "''${nodes[@]}" 2>/dev/null | awk -F: '/^\/dev\//{ print $1; exit }') || return 1
        [ -n "$node" ] || return 1
        echo "$node" > "$dir/apple-hiddev"
        echo "$node"
      }

      # brightnessctl's words for an Apple display (as ddc() above). Its scale is
      # 400..60000 on every model asdcontrol knows; 0 % is its dimmest, not off.
      apple() {
        name=$1; node=$2; shift 2
        machine=0; want=""
        while [ $# -gt 0 ]; do
          case "$1" in
            -m|--machine-readable) machine=1 ;;
            set|s) if [ $# -gt 1 ]; then shift; want=$1; fi ;;
          esac
          shift
        done
        lo=400; hi=60000; span=$((hi - lo))
        exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/golem/apple.lock"; flock 9
        cur=$(asdcontrol --silent --brief "$node" 2>/dev/null) || { rm -f "''${XDG_RUNTIME_DIR:-/tmp}/golem/apple-hiddev"; return 1; }
        case "$cur" in ""|*[!0-9]*) return 1 ;; esac
        if [ -n "$want" ]; then
          n=''${want//[^0-9]/}; n=''${n:-0}
          case "$want" in
            +*%|*%+) new=$((cur + (n * span + 50) / 100)) ;;
            -*%|*%-) new=$((cur - (n * span + 50) / 100)) ;;
            *%) new=$((lo + (n * span + 50) / 100)) ;;
            +*|*+) new=$((cur + n)) ;;
            -*|*-) new=$((cur - n)) ;;
            *) new=$n ;;
          esac
          if [ "$new" -lt "$lo" ]; then new=$lo; fi
          if [ "$new" -gt "$hi" ]; then new=$hi; fi
          asdcontrol --silent "$node" "$new" >/dev/null 2>&1 || return 1
          cur=$new
        fi
        flock -u 9
        if [ "$cur" -lt "$lo" ]; then pct=0; else pct=$((((cur - lo) * 100 + span / 2) / span)); fi
        if [ "$pct" -gt 100 ]; then pct=100; fi
        if [ "$machine" -eq 1 ]; then
          echo "apple:$name,apple,$cur,$pct%,$hi"
        else
          printf "Device 'apple:%s' of class 'apple':\n\tCurrent brightness: %s (%s%%)\n\tMax brightness: %s\n" "$name" "$cur" "$pct" "$hi"
        fi
      }

      # Whether the laptop's own panel is on (a closed lid turns it off).
      panel_on() {
        for con in /sys/class/drm/card*-eDP-* /sys/class/drm/card*-LVDS-* /sys/class/drm/card*-DSI-*; do
          [ -e "$con/status" ] || continue
          if [ "$(cat "$con/status" 2>/dev/null)" = connected ] && [ "$(cat "$con/enabled" 2>/dev/null)" = enabled ]; then return 0; fi
        done
        return 1
      }

      if name=$(focused) && [ -n "$name" ]; then
        case "$name" in
          eDP-*|LVDS-*|DSI-*) ;;
          *)
            if is_apple "$name" && node=$(apple_dev) && apple "$name" "$node" "$@"; then exit 0; fi
            if bus=$(ddc_bus "$name") && ddc "$name" "$bus" "$@"; then exit 0; fi
            panel_on || { echo "brightness: $name has no brightness of its own to set, and the laptop's panel is off" >&2; exit 1; } ;;
        esac
      fi

      dev=$(pick) || { echo "brightness: no backlight device found" >&2; exit 1; }
      # -e4 exponential curve — Max's tuned feel. By hand it goes all the way
      # to 0, the screen off (Max, 2026-10-22: "i want to be able to turn my
      # screen off"); only the auto keeps its 4 % floor (autobrightness,
      # which leaves a screen at 0 alone).
      exec brightnessctl -e4 -n0 -d "$dev" "$@"
    '';
  };

  # autobrightness — the panel follows the room's light, where the machine
  # has an ambient light sensor (an iio `in_illuminance_*`: the HID sensor hub of
  # most 2020+ laptops, ACPI ALS). No sensor or no backlight → it exits at start
  # and nothing runs.
  #
  #   - light → level on a log curve, in the same perceptual scale as the keys
  #     (brightnessctl -e4): 40 % in the dark, +7.3 points each time the light
  #     doubles, 100 % from 300 lx. These sensors sit behind the bezel and read
  #     low: a lit room by day is 100–400 lx here. (The first version ran 50 % →
  #     100 % over 10 000 lx: a dark room and daylight were 20 points apart and
  #     nobody could see it work — Max, 2026-10-10.)
  #   - turning it ON moves the screen to the room at once; turning it OFF puts
  #     back the level it had before. The switch must be seen to do something;
  #   - the brightness KEYS still work and are REMEMBERED PER LIGHT: the level
  #     they set stays until the light itself changes (doubles or halves), and
  #     comes back exactly whenever the room is that bright again ("it should
  #     be dimmer now, like how I set it manually" — Max, in the dark, after a
  #     lamp test had come back brighter than his own setting). Each choice
  #     bends the curve around its own light and fades out four doublings
  #     away, so 100 % set in a dark room is not 100 % everywhere (it was,
  #     with the first version's single offset);
  #   - brighter follows in ~4 s, dimmer waits ~10 s and fades slower; a change
  #     under 5 points or a single odd reading (a hand, a shadow) moves nothing;
  #   - the KEYBOARD's light, where there is one (`*::kbd_backlight`): on in a
  #     dark room, off once the keys can be seen (on under ~15 lx, off over
  #     ~40 lx on these low-reading sensors). On and off only: most keyboards
  #     have two or three steps. Its level when on is the last one the owner
  #     chose (half by default); its own keys still work, and what they do
  #     stays until the room goes from dark to lit or back;
  #   - lid closed, or the backlight at 0 (the hibernate hook holds it there
  #     through the sleep): it waits and learns nothing;
  #   - the owner AWAY (the dock's two minutes without input,
  #     $XDG_RUNTIME_DIR/golem/away): nothing moves. Back, the screen is as
  #     they left it and follows the room in front of them (Standard's UX law
  #     §7; Max, 2026-10-21, back to a screen dimmed to "off" while away);
  #     and anything under ~2 lx is one dark, not halved again and again.
  #
  # ONLY WHERE THERE IS A SENSOR: the command and its service exist when the
  # census says so (standard.hardware.lightSensor, set by golem-hw-detect at
  # install). A machine without one carries neither — nothing starts, looks
  # and leaves at every login (Max, 2026-10-10: "Standard [has] to find out and
  # set up so [it] is not running on machines with no sensor").
  #
  # `autobrightness off|on|status|reset`: off is a file
  # (~/.config/golem/autobrightness-off, as caffeine), so it survives a reboot.
  # Pure bash arithmetic on /sys, one sensor read every 2 s (the HID hub takes
  # ~0.6 s to answer), no child process in the loop.
  autobrightness = pkgs.writeShellApplication {
    name = "autobrightness";
    runtimeInputs = [ pkgs.coreutils pkgs.systemd ];
    text = ''
      off_file="$HOME/.config/golem/autobrightness-off"
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/golem/autobrightness"
      # The level the owner had when it was switched on, for `off` to put back.
      manual="$state-manual"
      # There while the owner is away (the dock writes it: two minutes without
      # input; a film playing is someone there). Nothing moves meanwhile:
      # Standard changes the screen in front of its owner, never behind them.
      away="''${XDG_RUNTIME_DIR:-/run/user/$UID}/golem/away"

      ${pick}
      # Both overridable for the test rig (a fake /sys in a temp dir).
      sensor="''${GOLEM_AUTOBRIGHTNESS_SENSOR:-}"
      bl="''${GOLEM_AUTOBRIGHTNESS_BACKLIGHT:-}"
      max="" actual="" written="" p10=0 rawv=0
      # The keyboard's light, if any: its directory, range, level now.
      kbd="''${GOLEM_AUTOBRIGHTNESS_KBD:-}" kmax="" kcur=""
      find_kbd() {
        local d
        if [ -z "$kbd" ]; then
          for d in /sys/class/leds/*kbd_backlight; do
            [ -w "$d/brightness" ] && { kbd=$d; break; }
          done
        fi
        [ -n "$kbd" ] || return 1
        read -r kmax < "$kbd/max_brightness" || true
        case "$kmax" in ""|0|*[!0-9]*) kbd=""; return 1 ;; esac
        return 0
      }
      read_kbd() {
        kcur=""
        read -r kcur < "$kbd/brightness" 2>/dev/null || true
        case "$kcur" in ""|*[!0-9]*) return 1 ;; esac
        return 0
      }

      # The backlight and its range; fails where there is none.
      find_backlight() {
        if [ -z "$bl" ]; then
          local dev
          dev=$(pick) || return 1
          bl=/sys/class/backlight/$dev
        fi
        read -r max < "$bl/max_brightness" || true
        case "$max" in ""|0|*[!0-9]*) return 1 ;; esac
        return 0
      }

      # Tenths of a percent ↔ the backlight's own number, on the keys' curve
      # (brightnessctl -e4: value = max * fraction^4), never under 4 % of the
      # light (the keys go to 0; the auto does not).
      to_raw() {
        local p=$1
        rawv=$(( (max * p * p * p * p + 500000000000) / 1000000000000 ))
        if (( rawv * 100 < max * 4 )); then rawv=$(( (max * 4 + 99) / 100 )); fi
        if (( rawv < 2 )); then rawv=2; fi
        if (( rawv > max )); then rawv=max; fi
      }
      to_p10() {
        local want=$1 lo=0 hi=1000 mid
        while (( lo < hi )); do
          mid=$(( (lo + hi + 1) / 2 ))
          if (( (max * mid * mid * mid * mid + 500000000000) / 1000000000000 <= want )); then lo=$mid; else hi=$(( mid - 1 )); fi
        done
        p10=$lo
      }

      read_actual() {
        actual=""
        read -r actual < "$bl/brightness" 2>/dev/null || true
        case "$actual" in ""|*[!0-9]*) return 1 ;; esac
        return 0
      }

      # A timed wait with no child process: read on a pipe nobody writes to.
      exec {idle}<> <(:)
      nap() { read -rt "$1" -u "$idle" _ || true; }

      # Fade from tenths $1 to tenths $2, $3 seconds a step; leaves the last
      # number written in $written.
      fade() {
        local from=$1 to=$2 d steps i=1
        d=$(( to - from ))
        steps=$(( (d < 0 ? -d : d) / 4 ))
        if (( steps > 60 )); then steps=60; fi
        if (( steps < 1 )); then steps=1; fi
        while (( i <= steps )); do
          to_raw $(( from + d * i / steps ))
          if [ "$rawv" != "$written" ]; then
            echo "$rawv" > "$bl/brightness" 2>/dev/null || true
            written=$rawv
          fi
          i=$(( i + 1 ))
          nap "$3"
        done
      }

      case "''${1:-status}" in
        run) ;;
        on)
          # Remember the owner's level, unless it is already ours on screen.
          if ! systemctl --user is-active --quiet golem-autobrightness.service \
             && find_backlight && read_actual && (( actual > 0 )); then
            mkdir -p "$(dirname "$manual")"
            printf '%s\n' "$actual" > "$manual"
            if find_kbd && read_kbd; then printf '%s\n' "$kcur" > "$manual-kbd"; fi
          fi
          rm -f "$off_file"
          systemctl --user restart golem-autobrightness.service
          echo "auto brightness ON: the screen follows the room's light; the brightness keys still work. Undo: autobrightness off"
          exit 0 ;;
        off)
          mkdir -p "$(dirname "$off_file")" && touch "$off_file"
          systemctl --user stop golem-autobrightness.service
          # Back to the level it had before it was switched on.
          back=""
          [ -r "$manual" ] && { read -r back < "$manual" || true; }
          case "$back" in ""|0|*[!0-9]*) back="" ;; esac
          if [ -n "$back" ] && find_backlight && read_actual && (( actual > 0 )); then
            to_p10 "$actual"; from=$p10
            to_p10 "$back"
            written=$actual
            fade "$from" "$p10" 0.016
          fi
          back=""
          [ -r "$manual-kbd" ] && { read -r back < "$manual-kbd" || true; }
          case "$back" in ""|*[!0-9]*) ;; *) find_kbd && echo "$back" > "$kbd/brightness" 2>/dev/null || true ;; esac
          echo "auto brightness OFF: the screen stays where the keys put it"
          exit 0 ;;
        reset)
          rm -f "$state" "$state-kbd"
          systemctl --user try-restart golem-autobrightness.service
          echo "auto brightness: the levels you set are forgotten"
          exit 0 ;;
        status)
          if systemctl --user is-active --quiet golem-autobrightness.service; then echo on; else echo off; fi
          exit 0 ;;
        *) echo "usage: autobrightness on|off|status|reset" >&2; exit 2 ;;
      esac

      # --- the daemon -------------------------------------------------------
      scale_u=1000000 lux_offset=0 mlux=0 lg=0 tgt=0 off=0

      find_sensor() {
        if [ -z "''${GOLEM_AUTOBRIGHTNESS_SENSOR:-}" ]; then
          sensor=
          for f in /sys/bus/iio/devices/iio:device*/in_illuminance_input \
                   /sys/bus/iio/devices/iio:device*/in_illuminance_raw; do
            [ -r "$f" ] && { sensor=$f; break; }
          done
        fi
        [ -n "$sensor" ] && [ -r "$sensor" ] || return 1
        # `_input` is lux already; `_raw` wants (raw + offset) * scale. The
        # scale is a decimal string ("0.001000000"): kept in millionths.
        scale_u=1000000 lux_offset=0
        case "$sensor" in
          *_raw)
            local s="" o="" int frac
            read -r s < "''${sensor%_raw}_scale" || true
            read -r o < "''${sensor%_raw}_offset" || true
            case "$s" in
              ""|*[!0-9.]*) ;;
              *) int=''${s%%.*}; frac=
                 case "$s" in *.*) frac=''${s#*.} ;; esac
                 frac="''${frac}000000"; frac=''${frac:0:6}
                 scale_u=$(( 10#''${int:-0} * 1000000 + 10#$frac )) ;;
            esac
            o=''${o%%.*}
            case "$o" in ""|-|*[!0-9-]*) ;; *) lux_offset=$o ;; esac ;;
        esac
        return 0
      }

      # Millilux now, in $mlux. Fails when the sensor went away (a hub reset).
      read_mlux() {
        local raw=""
        read -r raw < "$sensor" 2>/dev/null || true
        raw=''${raw%%.*}
        case "$raw" in ""|*[!0-9]*) return 1 ;; esac
        mlux=$(( (raw + lux_offset) * scale_u / 1000 ))
        if (( mlux < 0 )); then mlux=0; fi
        return 0
      }

      # 100 * log2(1 + lux), linear between the powers of two → $lg.
      log_light() {
        local l=$(( mlux + 1000 )) n=0
        while (( (l >> (n + 1)) > 0 )); do n=$(( n + 1 )); done
        lg=$(( 100 * n + 100 * (l - (1 << n)) / (1 << n) - 997 ))
        if (( lg < 0 )); then lg=0; fi
      }

      # The curve, in tenths of a percent, for a light $1: 40 % in the dark,
      # 7.3 points per doubling (100 % at 300 lx), plus what the owner chose
      # around that light, kept inside 44.7–100 % on this scale: 4 % of the
      # light, the floor (Max, 2026-10-22: back at the computer in a dark room
      # twice to 33 % here — ~1 % of the light — "a min 4% floor and that is
      # it").
      curve() { tgt=$(( 400 + 73 * $1 / 100 )); }
      target_for() {
        curve "$1"
        offset_at "$1"
        tgt=$(( tgt + off ))
        if (( tgt > 1000 )); then tgt=1000; fi
        if (( tgt < 447 )); then tgt=447; fi
      }

      # The sensor hub can come up after the session (ISH firmware load).
      tries=0
      until find_sensor; do
        tries=$(( tries + 1 ))
        if (( tries > 5 )); then echo "autobrightness: no ambient light sensor on this machine"; exit 0; fi
        nap 3
      done
      find_backlight || { echo "autobrightness: no backlight on this machine"; exit 0; }
      [ -w "$bl/brightness" ] || { echo "autobrightness: $bl/brightness is not writable (owner not in video?)" >&2; exit 1; }

      # The owner's choices: "light offset" lines, the light (lg) at which the
      # keys were used and how far from the curve, sorted by light, one per
      # doubling at most. (A lone number = the first versions' single offset:
      # read as a choice made in the dark.)
      plg=() poff=()
      if [ -r "$state" ]; then
        while read -r a b _; do
          case "$a" in ""|-|*[!0-9-]*) continue ;; esac
          case "$b" in "") b=$a a=0 ;; -|*[!0-9-]*) continue ;; esac
          plg+=("$a") poff+=("$b")
        done < "$state"
      fi
      save_points() {
        local i
        mkdir -p "$(dirname "$state")"
        for i in "''${!plg[@]}"; do printf '%s %s\n' "''${plg[$i]}" "''${poff[$i]}"; done > "$state.tmp"
        mv -f "$state.tmp" "$state"
      }
      # A new choice at light $1, offset $2: it replaces any within a doubling.
      learn() {
        local i nl=() no=() put=0
        for i in "''${!plg[@]}"; do
          if (( plg[i] - $1 < 100 && $1 - plg[i] < 100 )); then continue; fi
          if (( put == 0 && plg[i] > $1 )); then nl+=("$1"); no+=("$2"); put=1; fi
          nl+=("''${plg[$i]}"); no+=("''${poff[$i]}")
        done
        if (( put == 0 )); then nl+=("$1"); no+=("$2"); fi
        plg=("''${nl[@]}") poff=("''${no[@]}")
        save_points
      }
      # The offset for a light $1 → $off: between two choices, a straight line;
      # beyond the last one, it fades to nothing over four doublings.
      offset_at() {
        local i l=-1 r=-1 dist
        off=0
        for i in "''${!plg[@]}"; do
          if (( plg[i] <= $1 )); then l=$i; elif (( r < 0 )); then r=$i; fi
        done
        if (( l >= 0 && r >= 0 )); then
          off=$(( poff[l] + (poff[r] - poff[l]) * ($1 - plg[l]) / (plg[r] - plg[l]) ))
        elif (( l >= 0 )); then
          dist=$(( $1 - plg[l] ))
          if (( dist < 400 )); then off=$(( poff[l] * (400 - dist) / 400 )); fi
        elif (( r >= 0 )); then
          dist=$(( plg[r] - $1 ))
          if (( dist < 400 )); then off=$(( poff[r] * (400 - dist) / 400 )); fi
        fi
      }

      # The keyboard: on in the dark, off in the light. kwant = what the room
      # asks for (1 dark, 0 lit; between the two thresholds it keeps its last
      # answer), klevel = the level "on" means, kheld = the room's answer at
      # the moment the owner used the keyboard's own keys.
      klevel="" kwant="" kheld="" kwritten=""
      if find_kbd; then
        [ -r "$state-kbd" ] && { read -r klevel < "$state-kbd" || true; }
        case "$klevel" in ""|0|*[!0-9]*) klevel=$(( (kmax + 1) / 2 )) ;; esac
        if (( klevel > kmax )); then klevel=$kmax; fi
      fi
      kbd_tick() {
        [ -n "$kbd" ] || return 0
        read_kbd || return 0
        if (( hi < 400 )); then kwant=1
        elif (( lo > 520 )); then kwant=0
        elif [ -z "$kwant" ]; then kwant=$(( kcur > 0 ? 1 : 0 ))
        fi
        if [ -n "$kwritten" ] && (( kcur != kwritten )) && (( slept == 0 )); then
          # The keyboard's own keys: kept until the room changes its answer.
          if (( kcur > 0 )); then
            klevel=$kcur
            mkdir -p "$(dirname "$state")"
            printf '%s\n' "$klevel" > "$state-kbd"
          fi
          kheld=$kwant kwritten=$kcur
          echo "autobrightness: owner set the keyboard light to $kcur/$kmax"
          return 0
        fi
        kwritten=$kcur
        if [ -n "$kheld" ]; then
          if (( kheld == kwant )); then return 0; fi
          kheld=""
        fi
        local to=0
        if (( kwant == 1 )); then to=$klevel; fi
        # On or off only: a level the owner picked while it is on is theirs.
        if (( (kcur > 0) != (to > 0) )); then
          echo "$to" > "$kbd/brightness" 2>/dev/null || true
          kwritten=$to
          echo "autobrightness: $(( mlux / 1000 )) lx → keyboard light $to/$kmax"
        fi
      }

      echo "autobrightness: sensor $sensor, backlight $bl (max $max), ''${#plg[@]} remembered"
      # first: the start, where the screen goes to the room without waiting.
      # held: the light (lg) at which the owner set a level with the keys.
      first=1 held="" prev="" lo=0 hi=0 down=0 last=$EPOCHSECONDS
      while :; do
        now=$EPOCHSECONDS
        # A gap in the ticks = the machine slept: whatever the backlight holds
        # now came from the sleep hooks, not the owner.
        slept=0
        if (( now - last > 15 )); then slept=1; prev="" down=0; fi
        last=$now

        lid=""
        for f in /proc/acpi/button/lid/*/state; do
          [ -r "$f" ] && { read -r lid < "$f" || true; }
        done
        if [[ "$lid" == *closed* ]] || ! read_actual || (( actual == 0 )); then
          written="" kwritten=""; nap 2; continue
        fi
        if [ -e "$away" ]; then
          written=$actual prev="" down=0; nap 2; continue
        fi
        if ! read_mlux; then
          find_sensor || true
          nap 2; continue
        fi
        log_light
        # Under ~2 lx is simply dark: these sensors read 0, 1 or 2 lx in the
        # same unlit room, and a curve still halving down there went under the
        # owner's own choice for the dark (32 % where they had set 38 %: "the
        # screen was turned off" — Max, 2026-10-21).
        if (( lg < 160 )); then lg=160; fi
        # The last two readings: the darker one decides a move up, the
        # brighter one a move down, so one odd reading (a hand, a lamp swept
        # past) moves nothing either way.
        if [ -z "$prev" ]; then prev=$lg; fi
        if (( lg < prev )); then lo=$lg hi=$prev; else lo=$prev hi=$lg; fi
        light=$(( (lo + hi) / 2 ))
        prev=$lg
        kbd_tick

        to_p10 "$actual"
        if [ -n "$written" ] && (( actual != written )) && (( slept == 0 )); then
          # Not our write: the keys. It stays until the light itself changes;
          # the curve keeps a bounded part of it.
          curve "$light"
          learn "$light" $(( p10 - tgt ))
          written=$actual held=$light down=0
          echo "autobrightness: owner set $(( p10 / 10 ))% at $(( mlux / 1000 )) lx"
          nap 2; continue
        fi
        written=$actual
        if [ -n "$held" ]; then
          # Both readings a doubling away from where the keys were used:
          # the light changed, the curve takes over again.
          if (( lo - held >= 100 || held - hi >= 100 )); then held=""
          else nap 2; continue
          fi
        fi

        target_for "$light"
        d=$(( tgt - p10 ))
        if (( first == 1 )); then
          first=0
          if (( d >= 10 || d <= -10 )); then
            fade "$p10" "$tgt" 0.016
            echo "autobrightness: $(( mlux / 1000 )) lx → $(( tgt / 10 ))% (start)"
          fi
          nap 2; continue
        fi
        # 5 points of dead band (the last step up to full in the sun aside).
        # Brighter once two readings agree (~4 s), dimmer after four (~10 s),
        # and with a slower fade.
        target_for "$lo"; du=$(( tgt - p10 )); tu=$tgt
        target_for "$hi"; dd=$(( tgt - p10 )); td=$tgt
        if (( du >= 50 )) || (( tu == 1000 && du > 0 )); then
          fade "$p10" "$tu" 0.016
          down=0
          echo "autobrightness: $(( mlux / 1000 )) lx → $(( tu / 10 ))%"
        elif (( dd <= -50 )); then
          down=$(( down + 1 ))
          if (( down >= 3 )); then
            fade "$p10" "$td" 0.033
            down=0
            echo "autobrightness: $(( mlux / 1000 )) lx → $(( td / 10 ))%"
          fi
        else
          down=0
        fi
        nap 2
      done
    '';
  };
  # `or false`: the fat profile imports this file without the census schema.
  lightSensor = config.standard.hardware.lightSensor or false;
in
{
  environment.systemPackages = [ (lib.hiPrio brightnessTool) pkgs.brightnessctl ]
    ++ lib.optional lightSensor (lib.hiPrio autobrightness);

  # On by default where the census found a sensor, absent everywhere else.
  # Never for the greeter's own session; off = the file, see above.
  systemd.user.services.golem-autobrightness = lib.mkIf lightSensor {
    description = "Golem auto brightness: the panel follows the ambient light sensor";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    unitConfig = {
      ConditionPathExists = "!%h/.config/golem/autobrightness-off";
      ConditionUser = "!@system";
    };
    serviceConfig = {
      ExecStart = "${autobrightness}/bin/autobrightness run";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  # THE KEYBOARD'S LIGHT. brightnessctl's rule (below) gives the LEDs to
  # the `input` group, and the owner left `input` on 12-Nov (it reads every
  # key: a road for any program of theirs to see their passwords). So the keys
  # Fn+light did nothing on installs (found writing the manual, 22-Nov).
  # Only the keyboard's light goes to `video` (the owner's group for the
  # screen's): no other LED. extraRules = 99-local.rules, after brightnessctl's
  # own rule, whose chmod g+w it keeps.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="leds", KERNEL=="*kbd_backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys/class/leds/%k/brightness"
  '';

  # brightnessctl's udev rule: the backlight becomes group-`video` writable, and
  # the owner is in `video`. Without it the keys fail with "Operation not
  # permitted": the logind fallback refuses because under uwsm the session's
  # apps belong to the systemd-user MANAGER session, which has no seat
  # (golem-parity, thinkpad 2026-09-29: the helper existed, the write didn't).
  services.udev.packages = [ pkgs.brightnessctl ddcUdevRules appleDisplayUdevRules ];

  # External screens over DDC/CI (the `brightness` tool's other half): the i2c
  # buses as /dev/i2c-N (the i2c-dev module), every one root's in a group
  # `i2c` nobody is in, and the seat's user given (uaccess) only a bus that IS
  # a screen's: a connector's `ddc` link, or an adapter that hangs under a
  # connector (DisplayPort AUX, an MST hub's ports). Not hardware.i2c, whose
  # rule gives the seat EVERY bus (the dev box's SMBus with the RAM's SPD, the
  # touchpad's: seen 2026-12-03, the first build of this), and not ddcutil's,
  # which gives every bus under any GPU (amdgpu's SMU bus, NVIDIA's RGB and
  # power controllers): a write there can break hardware.
  # The rule is its own file numbered 60, BEFORE systemd's 73-seat-late that
  # turns a `uaccess` tag into the seat's ACL: as an extraRule it landed in
  # 99-local, after it, and the tag did nothing — no bus opened, the TCL's
  # brightness keys dead after the reboot (2026-12-03). And applied to the
  # buses that already exist, at boot (a connector's `ddc` link can appear
  # after its bus) and whenever a rebuild changes the rule.
  boot.kernelModules = [ "i2c-dev" ];
  users.groups.i2c = { };
  systemd.services.golem-ddc-access = {
    description = "Golem: the seat's screens' DDC/CI buses (brightness of an external screen)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udevd.service" "systemd-modules-load.service" "systemd-udev-trigger.service" ];
    restartTriggers = [ ddcUdevRules appleDisplayUdevRules ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.systemd}/bin/udevadm trigger --subsystem-match=i2c-dev --subsystem-match=usbmisc --action=change";
    };
  };
}
