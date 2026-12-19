# desktop/usb-lock — while the screen is locked, a USB device plugged in does
# nothing unless it is a keyboard, a mouse or a hub (Max, 2026-11-25: "build
# it"; option A of the lock screen's security round).
#
# What a stranger at a locked computer could plug in, and what happens now:
#   a network adapter  ("PoisonTap"): NetworkManager brought it up on its own
#                      and it could take the computer's traffic — now it is
#                      never connected;
#   a stick            the dock mounted it (a stranger's filesystem and its
#                      pictures read with nobody there) — never connected;
#   a keyboard, mouse  connected at once: the owner must always be able to
#                      plug one in and type the password. A keyboard that
#                      types by itself meets the lockout (desktop/lockout.nix:
#                      ten tries) and the login's keymap.
# Nothing plugged in while locked connects by itself LATER: a gadget must not
# wait for the owner to unlock (a "keyboard + stick" that types once the
# desktop is open). After the unlock the owner is told what was left out:
# unplug it and plug it in again to use it.
# What was plugged in BEFORE the lock stays, and may come back while locked
# (a dock or an internal device that reconnects as the computer wakes up):
# the same port, the same maker and product numbers, the same serial.
#
# HOW: the lock screen says the session is locked through logind (the
# session's LockedHint, which its owner may set: home/idle.nix `lock`). This
# service follows it: locked → every USB bus brings new devices up
# UNAUTHORIZED (the kernel's authorized_default = 0, nothing of them bound)
# and the connected ones are written down; unlocked → back to normal. The
# udev rule below sees each device that comes up unauthorized and lets a
# keyboard, mouse, hub or a device written down in (its descriptors, read
# from sysfs: every interface HID, or a hub). A service that cannot run
# changes nothing: USB works as it always did.
#
# Not covered: Thunderbolt/USB4 devices (their own authorization; Golem runs
# no boltd), Bluetooth (pairing is the owner's).
{ config, lib, pkgs, ... }:

let
  owner = config.standard.owner;
  golemSay = pkgs.callPackage ../../i18n/golem-say.nix { };
  state = "/run/golem/usb-lock";

  # A device that came up unauthorized: in, or written down as left out.
  # $1 = its sysfs folder.
  plug = pkgs.writeShellApplication {
    name = "golem-usb-plug";
    runtimeInputs = [ pkgs.coreutils pkgs.util-linux ];
    text = ''
      dev=$1
      # (udev drops a program's output: the journal hears it through logger.)
      journal() { logger -t golem-usb-lock "$*"; }
      [ -e ${state}/locked ] || exit 0          # not ours: someone else's policy
      [ "$(cat "$dev/authorized" 2>/dev/null)" = 0 ] || exit 0
      id() { cat "$dev/$1" 2>/dev/null || true; }
      me="''${dev#/sys}"
      who="$(id idVendor):$(id idProduct) $(id serial)"

      allow() {
        echo 1 > "$dev/authorized"
        journal "$me ($who, $(id product)) connected: $1"
        exit 0
      }

      # Written down at the lock: the same port, numbers and serial.
      if grep -qxF "$me $who" ${state}/known 2>/dev/null; then allow "it was here before the lock"; fi

      # Its descriptors: the device's (class at byte 4), then each interface's
      # (type 4, class at byte 5). Every interface HID (3), or a hub (9).
      mapfile -t b < <(od -An -v -t u1 -w1 "$dev/descriptors" | tr -d ' ')
      n=''${#b[@]}
      [ "$n" -ge 18 ] || exit 0
      [ "''${b[4]}" = 9 ] && allow "a hub"
      i=0 seen=0 other=0
      while [ "$i" -lt "$n" ]; do
        len=''${b[$i]}
        [ "$len" -gt 0 ] 2>/dev/null || break
        if [ "''${b[$((i + 1))]}" = 4 ] && [ $((i + 5)) -lt "$n" ]; then
          seen=$((seen + 1))
          case "''${b[$((i + 5))]}" in 3 | 9) ;; *) other=$((other + 1)) ;; esac
        fi
        i=$((i + len))
      done
      if [ "$seen" -gt 0 ] && [ "$other" -eq 0 ]; then allow "a keyboard, mouse or other input device"; fi

      echo "$me $who $(id manufacturer) $(id product)" >> ${state}/left-out
      journal "$me ($who, $(id product)) left out: plugged in while the screen was locked"
    '';
  };

  # Follows the owner's sessions' LockedHint.
  guard = pkgs.writeShellApplication {
    name = "golem-usb-lock";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.glib pkgs.systemd pkgs.util-linux pkgs.libnotify golemSay ];
    text = ''
      mkdir -p ${state}
      locked_now() {
        local s
        for s in $(loginctl show-user ${owner} -p Sessions --value 2>/dev/null); do
          [ "$(loginctl show-session "$s" -p LockedHint --value 2>/dev/null)" = yes ] && return 0
        done
        return 1
      }
      buses() { for b in /sys/bus/usb/devices/usb*; do [ -e "$b/authorized_default" ] && echo "$b"; done; }
      lock() {
        [ -e ${state}/locked ] && return 0
        local d b real
        : > ${state}/known
        for d in /sys/bus/usb/devices/*; do
          [ -e "$d/idVendor" ] || continue
          real=$(readlink -f "$d")       # (udev names it by its real path)
          echo "''${real#/sys} $(cat "$d/idVendor"):$(cat "$d/idProduct") $(cat "$d/serial" 2>/dev/null || true)" >> ${state}/known
        done
        : > ${state}/locked
        for b in $(buses); do echo 0 > "$b/authorized_default"; done
        echo "golem-usb-lock: the screen is locked — new USB devices other than keyboards, mice and hubs wait"
      }
      unlock() {
        local b line uid
        for b in $(buses); do echo 1 > "$b/authorized_default"; done
        [ -e ${state}/locked ] || return 0
        rm -f ${state}/locked ${state}/known
        echo "golem-usb-lock: the screen is open — USB as usual"
        [ -s ${state}/left-out ] || return 0
        uid=$(id -u ${owner})
        while read -r line; do
          name=$(echo "$line" | cut -d' ' -f4-)
          [ -n "$name" ] || name=$(echo "$line" | cut -d' ' -f2)
          # The words in the OWNER's language, said AS the owner (the night
          # audit, 2026-12-18, NX-10): GOLEM_SETTINGS went to notify-send, and
          # the words, made before it in root's shell, came out in the
          # system's language — and root read the owner's file to make them
          # (a pipe put there held this unlock). Five seconds at most.
          say() { runuser -u ${owner} -- env GOLEM_SETTINGS=/home/${owner}/.config/golem/settings.json timeout 5 golem-say "$@"; }
          title=$(say "A USB device was not connected") || title="A USB device was not connected"
          body=$(say "{0} was plugged in while the screen was locked. To use it, unplug it and plug it in again." "$name") \
            || body="$name was plugged in while the screen was locked. To use it, unplug it and plug it in again."
          runuser -u ${owner} -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
            notify-send -a Golem "$title" "$body" || echo "golem-usb-lock: the notice could not be shown" >&2
          echo "golem-usb-lock: told the owner: $name was left out"
        done < ${state}/left-out
        rm -f ${state}/left-out
      }
      apply() { if locked_now; then lock; else unlock; fi; }

      apply
      # Every change of a session's properties on the system bus says "look
      # again" (a lock, an unlock, a new session after a log-in).
      gdbus monitor --system --dest org.freedesktop.login1 | while read -r line; do
        case "$line" in *LockedHint*|*SessionNew*|*SessionRemoved*) apply ;; esac
      done
    '';
  };
in
{
  systemd.services.golem-usb-lock = {
    description = "Golem: while the screen is locked, new USB devices other than keyboards and mice wait";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-logind.service" "dbus.service" ];
    serviceConfig = {
      ExecStart = "${guard}/bin/golem-usb-lock";
      # Stopped (or a switch), USB goes back to normal: never left shut.
      ExecStopPost = "${pkgs.writeShellScript "golem-usb-unlock" ''
        for b in /sys/bus/usb/devices/usb*/authorized_default; do echo 1 > "$b"; done
        ${pkgs.coreutils}/bin/rm -f ${state}/locked ${state}/known
      ''}";
      Restart = "always";
      RestartSec = 2;
    };
  };

  services.udev.extraRules = ''
    # desktop/usb-lock: a USB device that came up unauthorized while the screen is locked.
    ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{authorized}=="0", RUN+="${plug}/bin/golem-usb-plug %S%p"
  '';
}
