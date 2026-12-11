#!/usr/bin/env bash
# golem-parity collector: a snapshot of how THIS machine's desktop actually
# behaves, read from the running session (not from the config we think we
# shipped). Runs as the desktop's owner, on any Standard machine, with nothing
# but bash + coreutils + grep; `golem-parity` runs it over ssh and compares.
#
# Output: sections, each opened by a line "===<name>===".
set -u

# The compositor itself: its process name, never a command line that merely
# mentions it (container launchers carry HYPRLAND_CMD=… in theirs).
hpid=$(pgrep -u "$(id -u)" -x Hyprland 2>/dev/null || pgrep -u "$(id -u)" -x .Hyprland-wrapp 2>/dev/null)
hpid=${hpid%%$'\n'*}
section() { printf '===%s===\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

if [[ -z "$hpid" ]]; then
  section error; echo "no Hyprland session for $(id -un)"; exit 0
fi

# The environment every bind and app inherits. Hyprland applies its hl.env()
# values (SHELL, …) and its instance signature to the processes it starts, not
# to itself, so read a CHILD of the compositor; fall back to Hyprland's own.
envpid=$hpid
for c in $(pgrep -P "$hpid" 2>/dev/null); do
  grep -qz '^HYPRLAND_INSTANCE_SIGNATURE=' "/proc/$c/environ" 2>/dev/null && { envpid=$c; break; }
done
declare -A henv
while IFS= read -r -d '' kv; do henv["${kv%%=*}"]="${kv#*=}"; done < "/proc/$envpid/environ" 2>/dev/null

export XDG_RUNTIME_DIR="${henv[XDG_RUNTIME_DIR]:-/run/user/$(id -u)}"
# hyprctl from the compositor's own package. /proc/<pid>/exe can be unreadable
# (a Toolbx container sees the host session through another user namespace),
# but the command line names the binary too.
hexe=$(readlink -f "/proc/$hpid/exe" 2>/dev/null)
[[ -n "$hexe" ]] || hexe=$(tr '\0' '\n' < "/proc/$hpid/cmdline" | head -1)
hyprctl="$(dirname "$hexe")/hyprctl"
[[ -x "$hyprctl" ]] || hyprctl=$(command -v hyprctl)
# The live instance: the child's signature, else the first socket that answers
# (stale instance dirs from earlier sessions linger in $XDG_RUNTIME_DIR/hypr).
export HYPRLAND_INSTANCE_SIGNATURE="${henv[HYPRLAND_INSTANCE_SIGNATURE]:-}"
if ! "$hyprctl" version >/dev/null 2>&1; then
  for d in "$XDG_RUNTIME_DIR"/hypr/*/; do
    HYPRLAND_INSTANCE_SIGNATURE=$(basename "$d")
    "$hyprctl" version >/dev/null 2>&1 && break
  done
fi

# What a keybind would inherit RIGHT NOW: have the compositor spawn a probe
# (an old child still carries the environment of an earlier config). Falls
# back to the newest child of the compositor.
probe="$XDG_RUNTIME_DIR/golem-parity.env"
rm -f "$probe"
"$hyprctl" eval "hl.exec_cmd(\"env -0 > $probe.tmp && mv $probe.tmp $probe\")" >/dev/null 2>&1
for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$probe" ]] && break; sleep 0.2; done
if [[ -s "$probe" ]]; then
  unset henv; declare -A henv
  while IFS= read -r -d '' kv; do henv["${kv%%=*}"]="${kv#*=}"; done < "$probe"
  rm -f "$probe"
else
  c=$(pgrep -n -P "$hpid" 2>/dev/null)
  if [[ -n "$c" ]]; then
    unset henv; declare -A henv
    while IFS= read -r -d '' kv; do henv["${kv%%=*}"]="${kv#*=}"; done < "/proc/$c/environ" 2>/dev/null
  fi
fi

section meta
echo "host=$(hostname)"
echo "product=$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
echo "hyprland=$("$hyprctl" version 2>/dev/null | head -1)"

# Every option's EFFECTIVE value. `descriptions -j` lists the names, but its
# "current" field misreports options set from the Lua config (rounding 12 shows
# as 0), so the values come from getoption, in one batch.
section options
names=$("$hyprctl" descriptions -j 2>/dev/null | grep -oE '"name": "[^"]+"' | sed -E 's/"name": "(.*)"/\1/')
batch=$(printf 'j/getoption %s;' $names)
"$hyprctl" --batch "$batch" 2>&1
section binds;         "$hyprctl" binds -j 2>&1
section configerrors;  "$hyprctl" configerrors 2>&1
section plugins;       "$hyprctl" plugin list 2>&1

section env
for k in SHELL PATH XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_DATA_DIRS LANG TERMINAL BROWSER EDITOR; do
  echo "$k=${henv[$k]:-}"
done

# $SHELL must exist: every bare terminal (Super+E → foot) execs it.
section shell
s="${henv[SHELL]:-}"
if [[ -n "$s" && -x "$s" ]]; then echo "ok $s"; else echo "MISSING ${s:-<unset>}"; fi

# The config the session actually loaded: one file on a Standard from before
# the modules (system/home/hypr); since them, a generated entry that names
# this build's tree (one folder in the store: the tree's entry, every module,
# the machine's generated facts), and the owner's own file if there is one.
hyprdir="$HOME/.config/hypr"
hyprtree=$(sed -n 's/^local tree = "\(.*\)"$/\1/p' "$hyprdir/hyprland.lua" 2>/dev/null | head -1)
[[ -n "$hyprtree" && -d "$hyprtree" ]] || hyprtree=$hyprdir
lua=$(mktemp)
{ cat "$hyprdir/hyprland.lua"
  [[ "$hyprtree" == "$hyprdir" ]] || cat "$hyprtree/hyprland.lua"
  find -L "$hyprtree/golem" -name '*.lua' 2>/dev/null | sort | while IFS= read -r f; do cat "$f"; done
  cat "$hyprdir/user.lua"; } > "$lua" 2>/dev/null
section lua; cat "$lua" 2>/dev/null
# The dock's tool as the binds call it (the modules read it from the facts).
ctl=$(sed -n 's/^ *ctl = "\(.*\)",$/\1/p' "$hyprtree/standard/machine.lua" 2>/dev/null | head -1)

# Every command the config can run: does its program exist in the session PATH?
section commands
grep -oE 'exec_cmd\("([^"\\]|\\.)*"\)' "$lua" 2>/dev/null \
  | sed -E 's/^exec_cmd\("//; s/"\)$//' | sort -u | while IFS= read -r cmd; do
    prog=${cmd%% *}
    if [[ "$prog" == /* ]]; then
      [[ -x "$prog" ]] && r=ok || r=MISSING
    else
      PATH="${henv[PATH]:-$PATH}" command -v "$prog" >/dev/null 2>&1 && r=ok || r=MISSING
    fi
    printf '%s\t%s\n' "$r" "$cmd"
  done
if [[ -n "$ctl" ]]; then
  if [[ "$ctl" == /* ]]; then [[ -x "$ctl" ]] && r=ok || r=MISSING
  else PATH="${henv[PATH]:-$PATH}" command -v "$ctl" >/dev/null 2>&1 && r=ok || r=MISSING; fi
  printf '%s\t%s\n' "$r" "$ctl (the binds' dock tool)"
fi

# Is the RUNNING session using what is INSTALLED? A deploy updates the system,
# but the compositor, its plugin and the dock keep what they loaded at start —
# a machine can look updated and still run last week's titlebars (macbook,
# 2026-09-29: waveview 0.78 loaded, 1.80 installed).
section stale
# Compared by PACKAGE: the program that runs is the wrapper's
# .Hyprland-wrapped, and a session started through uwsm names it bare
# ("Hyprland") on its command line — which made every machine "stale".
running=$(readlink -f "/proc/$hpid/exe" 2>/dev/null)
installed=$(readlink -f /run/current-system/sw/bin/Hyprland 2>/dev/null)
if [[ -z "$running" ]]; then echo "ok hyprland (its program cannot be read here)"
elif [[ -n "$installed" && "${running%/bin/*}" != "${installed%/bin/*}" ]]; then
  echo "STALE hyprland running=$running installed=$installed"
else echo "ok hyprland"; fi
so=$(grep -oE 'plugin load [^"]+' "$HOME/.config/hypr/hyprland.lua" 2>/dev/null | head -1 | cut -d' ' -f3)
# (Since the modules, the plugin's path is one of the machine's facts.)
[[ -n "$so" ]] || so=$(sed -n 's/^ *plugin = "\(.*\)",$/\1/p' "$hyprtree/standard/machine.lua" 2>/dev/null | head -1)
if [[ -n "$so" ]]; then
  want=$(tr '\0' '\n' < "$so" 2>/dev/null | grep -xE '[0-9]+\.[0-9]{2}' | sort -u | head -1)
  have=$("$hyprctl" -j plugin list 2>/dev/null | grep -oE '"version": "[^"]+"' | head -1 | cut -d'"' -f4)
  if [[ -z "$have" ]]; then echo "STALE waveview-plugin running=<not loaded> installed=${want:-?}"
  elif [[ -n "$want" && "$have" != "$want" ]]; then echo "STALE waveview-plugin running=$have installed=$want"
  else echo "ok waveview-plugin $have"; fi
fi
wpid=$(pgrep -u "$(id -u)" -f 'bin/(\.)?waverunner(-wrapped)?$' | head -1)
if [[ -n "$wpid" ]]; then
  wrun=$(readlink -f "/proc/$wpid/exe" 2>/dev/null); wrun=${wrun%%/bin/*}
  # The unit starts a wrapper (golem-vulkan-drivers) that execs the daemon:
  # the daemon's own store path is in ExecStart, or inside that wrapper.
  # The unit as the system installed it, not as drop-ins left it: a test's
  # drop-in that pins an old dock is then the effective ExecStart and the two
  # agree. The ASUS ran a dock of 2026-10-16 that way for two weeks, unseen.
  wexec=$(grep '^ExecStart=' "$(readlink -f "$HOME/.config/systemd/user/waverunner.service" 2>/dev/null)" 2>/dev/null)
  [[ -n "$wexec" ]] || wexec=$(systemctl --user show waverunner -p ExecStart --value 2>/dev/null)
  wwant=$(grep -oE '/nix/store/[^ ;/]+-waverunner-daemon[^ ;/]*' <<<"$wexec" | head -1)
  if [[ -z "$wwant" ]]; then
    wwrap=$(grep -oE '/nix/store/[^ ;]+' <<<"$wexec" | head -1)
    [[ -f "$wwrap" ]] && wwant=$(grep -aoE '/nix/store/[^ ;/"]+-waverunner-daemon[^ ;/"]*' "$wwrap" | head -1)
  fi
  if [[ -n "$wwant" && -n "$wrun" && "$wrun" != "$wwant" ]]; then
    echo "STALE waverunner running=$wrun installed=$wwant"
  else echo "ok waverunner"; fi
fi

# A notification server must be on the session bus, or every notify-send,
# every browser and every app alert vanishes without a word (2026-09-30: the
# installed Golems had none: options-notify was never enabled outside the
# fat profile).
section notify
if have busctl; then
  if busctl --user list --no-legend 2>/dev/null | awk '{print $1}' | grep -qx org.freedesktop.Notifications; then
    echo "ok $(busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications GetServerInformation 2>/dev/null | cut -c1-60)"
  else echo "MISSING no org.freedesktop.Notifications on the session bus"; fi
else echo "n/a"; fi

# The user manager's display variables must be the live session's: every
# systemd user service (easyeffects, KDE Connect, the portals) starts with
# them. Hyprland imports them at startup, so a NESTED test Hyprland run
# without HYPRLAND_NO_SD_VARS=1 repoints them at its own socket and leaves them
# dangling when it exits (the dev box, 2026-09-29 → 30: WAYLAND_DISPLAY=wayland-2
# for a day; every display-needing user service aborted).
section sd_env
if have systemctl && [[ ${#henv[@]} -gt 0 ]]; then
  sdenv=$(systemctl --user show-environment 2>/dev/null)
  for k in WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE; do
    want=${henv[$k]:-}; got=$(printf '%s\n' "$sdenv" | sed -n "s/^$k=//p")
    if [[ -n "$want" && "$got" != "$want" ]]; then echo "STALE $k user-manager=${got:-unset} session=$want"; fi
  done
  echo "checked"
else echo "n/a"; fi

# Every default handler must resolve to an entry that exists and whose
# program runs (2026-09-30: every file-type default on the installed Golems
# pointed at apps the desktop never shipped, and "open folder" at a dead stub).
section xdg_defaults
if have xdg-mime; then
  for m in text/html x-scheme-handler/https inode/directory text/plain image/png image/jpeg video/mp4 audio/mpeg application/pdf application/zip; do
    id=$(xdg-mime query default "$m" 2>/dev/null); st=unset
    if [ -n "$id" ]; then
      f=""; for d in "$HOME/.local/share" ${henv[XDG_DATA_DIRS]//:/ }; do [ -e "$d/applications/$id" ] && { f="$d/applications/$id"; break; }; done
      if [ -z "$f" ]; then st="MISSING-entry"
      else
        prog=$(grep -m1 -E '^Exec=' "$f" | sed -E 's/^Exec=//; s/^env( [A-Za-z_]+=[^ ]*)+ //' | awk '{print $1}')
        if [ -z "$prog" ]; then st="DEAD-no-exec"
        elif [ "${prog#/}" != "$prog" ]; then [ -x "$prog" ] && st=ok || st="DEAD-exec"
        else PATH="${henv[PATH]:-$PATH}" command -v "$prog" >/dev/null 2>&1 && st=ok || st="DEAD-exec"; fi
      fi
    fi
    printf '%s\t%s\t%s\n' "$m" "${id:--}" "$st"
  done
else echo n/a; fi

# The upkeep that keeps a machine from filling up or rotting: the store's gc
# policy, the cleanup and check timers, how many system versions sit on disk,
# how full the disk is. The dev box ran its own age-based gc for weeks and
# reached 99 % full with 68 system versions while every installed Standard kept
# 15; nothing here compared it (2026-10-16).
section upkeep
# (Inside a Toolbx container — the dev box's reference run — systemd and
# /etc are the container's: the host's are read as files instead, or every
# upkeep key came out "absent" and parity flagged ten false findings.)
if [[ -e /run/.toolboxenv && -d /run/host/etc/static/systemd/system ]]; then
  units=/run/host/etc/static/systemd/system
  pre=$(cat "$units/nix-gc.service" "$units"/nix-gc.service.d/*.conf 2>/dev/null | grep -o -- '--delete-generations [^ "]*' | head -1)
  echo "gc.prune=${pre:-none}"
  start=$(cat "$units/nix-gc.service" 2>/dev/null | sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' | head -1)
  age=$( [ -n "$start" ] && grep -o -- '--delete-older-than [^ "]*' "$start" 2>/dev/null | head -1)
  echo "gc.age=${age:-none}"
  for t in nix-gc golem-store-check fstrim; do
    [[ -e "$units/timers.target.wants/$t.timer" ]] && echo "timer.$t=on" || echo "timer.$t=off"
  done
  for t in golem-disk-care golem-disk-warn; do
    [[ -e "$HOME/.config/systemd/user/timers.target.wants/$t.timer" || -e /run/host/etc/static/systemd/user/timers.target.wants/$t.timer ]] \
      && echo "usertimer.$t=on" || echo "usertimer.$t=off"
  done
  nixconf=/run/host/etc/static/nix/nix.conf
elif have systemctl; then
  pre=$(systemctl cat nix-gc.service 2>/dev/null | grep -o -- '--delete-generations [^ "]*' | head -1)
  echo "gc.prune=${pre:-none}"
  start=$(systemctl cat nix-gc.service 2>/dev/null | sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' | head -1)
  age=$( [ -n "$start" ] && grep -o -- '--delete-older-than [^ "]*' "$start" 2>/dev/null | head -1)
  echo "gc.age=${age:-none}"
  for t in nix-gc golem-store-check fstrim; do
    systemctl is-enabled "$t.timer" >/dev/null 2>&1 && echo "timer.$t=on" || echo "timer.$t=off"
  done
  for t in golem-disk-care golem-disk-warn; do
    systemctl --user is-enabled "$t.timer" >/dev/null 2>&1 && echo "usertimer.$t=on" || echo "usertimer.$t=off"
  done
fi
for k in min-free max-free auto-optimise-store; do
  v=$(sed -n "s/^$k = //p" "${nixconf:-/etc/nix/nix.conf}" 2>/dev/null | tail -1)
  echo "nix.$k=${v:-unset}"
done
echo "@generations=$(ls -d /nix/var/nix/profiles/system-*-link 2>/dev/null | wc -l)"
echo "@disk=$(df --output=pcent / 2>/dev/null | tail -1 | tr -dc 0-9)"

# Drop-ins nothing declared: home-manager's are links into the store, so a plain
# file here came from a hand or a test, and it outlives every update.
section user_dropins
find "$HOME/.config/systemd/user" -path '*.d/*' -type f 2>/dev/null | sed "s|^$HOME/.config/systemd/user/||"
section failed_user;   systemctl --user --failed --plain --no-legend 2>/dev/null
section failed_system; systemctl --failed --plain --no-legend 2>/dev/null

# What the menubox can show: desktop entries by ID (first match on the XDG
# path wins, the user dir first), minus NoDisplay/Hidden.
section menubox
{
  echo "$HOME/.local/share"
  tr ':' '\n' <<<"${henv[XDG_DATA_DIRS]:-/run/current-system/sw/share}"
} | while IFS= read -r d; do
  for f in "$d"/applications/*.desktop; do [[ -e "$f" ]] && printf '%s\t%s\n' "$(basename "$f")" "$f"; done
done | awk -F'\t' '!seen[$1]++' | while IFS=$'\t' read -r id f; do
  if grep -qiE '^(NoDisplay|Hidden)=true' "$f"; then continue; fi
  grep -qE '^Type=Application' "$f" || continue
  # Does the entry's program exist? A launcher that runs nothing is a bug.
  exe=$(grep -m1 -E '^Exec=' "$f" | sed -E 's/^Exec=//; s/^env( [A-Za-z_]+=[^ ]*)+ //')
  prog=${exe%% *}
  if [[ "$prog" == /* ]]; then [[ -x "$prog" ]] && r=ok || r=DEAD
  else PATH="${henv[PATH]:-$PATH}" command -v "$prog" >/dev/null 2>&1 && r=ok || r=DEAD; fi
  printf '%s\t%s\t%s\n' "$r" "$id" "$prog"
done

# What each package the owner installed from the dock IS here: how the dock opens
# it and under which icon (managed.json, as the dock recorded it, against the
# entries on the XDG path). One package must behave the same on every machine:
# btop (2026-10-31) opened a shell saying "btop is ready" under the box's icon on
# the ASUS and btop itself on the dev box, and nothing compared the two.
#   attr  how  entry  icon  terminal    how = entry | hidden | none, banner(…) = the
#   dock's command-line tile (gui=false) over what the entries say
section installed
# (The dev box is read from its toolbox: the host's /etc and /run are under
# /run/host there, and their links name the host's paths — followed by hand.)
hostroot=; [[ -e /run/.toolboxenv ]] && hostroot=/run/host
hreal() {
  local rest=$1 out= c t n=0
  while [[ -n $rest && $n -lt 40 ]]; do
    rest=${rest#/}; c=${rest%%/*}
    if [[ $rest == */* ]]; then rest=/${rest#*/}; else rest=; fi
    [[ -z $c ]] && continue
    out=$out/$c
    local real=$out; [[ $out == /nix/* || $out == "$HOME"* ]] || real=$hostroot$out
    if [[ -L $real ]]; then
      t=$(readlink "$real"); n=$((n + 1))
      [[ $t == /* ]] || t=${out%/*}/$t
      rest=$t$rest; out=
    fi
  done
  [[ $out == /nix/* || $out == "$HOME"* ]] && echo "$out" || echo "$hostroot$out"
}
appdirs=$( { echo "$HOME/.local/share"; tr ':' '\n' <<<"${henv[XDG_DATA_DIRS]:-/run/current-system/sw/share}"; } \
  | while IFS= read -r d; do [[ -n $hostroot ]] && hreal "$d" || echo "$d"; done )
awk '
  /"attr":/ { gsub(/[",]/, "", $2); attr = $2; ids = ""; inids = 0; next }
  /"desktop_ids":/ { inids = 1; next }
  inids && /\]/ { inids = 0; next }
  inids { gsub(/[",[:space:]]/, ""); if ($0 != "") ids = ids (ids == "" ? "" : " ") $0; next }
  /"gui":/ { gsub(/[",]/, "", $2); print attr "\t" $2 "\t" ids }
' "$HOME/.local/share/waverunner/managed.json" 2>/dev/null | while IFS=$'\t' read -r attr gui ids; do
  how=none entry=- icon=- term=false
  for id in $ids; do
    f=$(while IFS= read -r d; do [[ -e "$d/applications/$id.desktop" ]] && { echo "$d/applications/$id.desktop"; break; }; done <<<"$appdirs")
    [[ -n "$f" ]] || continue
    if grep -qiE '^(NoDisplay|Hidden)=true' "$f"; then how=hidden; continue; fi
    how=entry entry=$id
    icon=$(grep -m1 '^Icon=' "$f" | cut -d= -f2-); term=$(grep -m1 '^Terminal=' "$f" | cut -d= -f2-)
    break
  done
  [[ "$gui" == false ]] && how="banner($how)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$attr" "$how" "$entry" "${icon:--}" "${term:-false}"
done

# The owner's installed-app list (the menubox is Seam + these).
section apps
grep -vE '^\s*(#|$)' "$HOME/.config/waverunner/packages.list" 2>/dev/null
