# golem-lock-feed — WHAT THE LOCK SCREEN SHOWS THAT CHANGES (the Standard lock
# screen, 2026-11-27; the study: "The Standard lock screen" doc). Run by
# `lock` (idle.nix) for as long as the screen is locked; it writes each part
# as a small file in $XDG_RUNTIME_DIR/golem/lock, and hyprlock's labels read
# those files themselves (`file[update:N] golem/lock/<part>`, Golem's hyprlock
# patch): no program is started by the lock screen while it stands. This loop
# is bash builtins only (reads of /sys and /proc), a quarter of a second a
# turn; the music is told by playerctl as it changes. Nothing asked of the
# network (the weather it once asked for is gone: Max, 2026-11-28).
#
#   date      the day, in the owner's language
#   name      whose computer it is
#   status    the network and the battery
#   caps      "Caps Lock is on", while it is
#   media     what plays (title · artist); prev, play, next: its buttons' signs
#   notes     the notifications that came while locked: app · count, never text
#
# Words and switches come from the dock's file for the lock screen
# (~/.local/state/golem/theme/hyprlock.conf, the `$golem_*` lines); with none,
# English and the Standard's own defaults (music and notifications on).
# Every file is emptied when it ends.

set -u
shopt -u patsub_replacement 2>/dev/null   # (& in a replacement is a plain &)

run="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/golem"
out=$run/lock
mkdir -p "$out" || exit 1
conf="${XDG_STATE_HOME:-$HOME/.local/state}/golem/theme/hyprlock.conf"
arrived=$run/notified
icons="JetBrainsMono Nerd Font Propo"

caps_word="Caps Lock is on" media=1 notes=1 locale=
if [ -r "$conf" ]; then
  while IFS= read -r line; do
    case $line in
      '$golem_caps = '*) caps_word=${line#*= } ;;
      '$golem_lock_media = '*) media=${line#*= } ;;
      '$golem_lock_notes = '*) notes=${line#*= } ;;
      '$golem_locale = '*) locale=${line#*= } ;;
    esac
  done < "$conf"
fi
# The day's words in the owner's language (bash's own printf %()T follows it).
[ -n "$locale" ] && export LC_ALL="$locale" 2>/dev/null
lang=${LC_ALL:-${LC_TIME:-${LANG:-en_US.UTF-8}}}

# A part's file, written only when it changed (hyprlock reads it on its own
# beat; an unchanged file is never drawn again).
declare -A last
put() {
  [ "${last[$1]-x}" = "$2" ] && return 0
  last[$1]=$2
  printf '%s' "$2" > "$out/$1.part" && mv -f "$out/$1.part" "$out/$1"
}
# (Into a variable: a $(…) would start a subshell, and the loop starts none.)
esc() {
  local -n _to=$1
  local s=$2
  s=${s//&/&amp;}; s=${s//</&lt;}; s=${s//>/&gt;}
  _to=$s
}
# (A sign a little bigger than the words beside it: the icon font's are drawn
# small for their size.)
sign() { printf -v "$1" "<span font_family='%s' size='larger'>%s</span>" "$icons" "$2"; }

parts=(date name status caps media prev play next notes)
finish() {
  for p in "${parts[@]}"; do : > "$out/$p"; done
  [ -n "${MEDIA_PID:-}" ] && kill "$MEDIA_PID" 2>/dev/null
  exit 0
}
trap finish TERM INT HUP

# ------------------------------------------------------------------ the day
day() {
  local fmt d
  case $lang in
    es*) fmt='%A %-d de %B' ;;
    pt*) fmt='%A, %-d de %B' ;;
    de*) fmt='%A, %-d. %B' ;;
    fr* | it*) fmt='%A %-d %B' ;;
    en_US* | C* | POSIX*) fmt='%A, %B %-d' ;;
    *) fmt='%A %-d %B' ;;
  esac
  printf -v d "%($fmt)T" -1
  put date "${d^}"
}

# ----------------------------------------------------------------- the name
name() {
  local me u x gecos found=
  me=${USER:-$(id -un)}
  while IFS=: read -r u x x x gecos x; do
    [ "$u" = "$me" ] && { found=${gecos%%,*}; break; }
  done < /etc/passwd
  esc x "${found:-$me}"
  put name "$x"
}

# --------------------------------------------------- the network, the battery
status() {
  local n net= wired= wifi= q iface rest level bat= cap st b t s kind
  for n in /sys/class/net/*; do
    [ -e "$n/device" ] || continue            # (the machine's own, not a bridge)
    read -r st < "$n/operstate" 2>/dev/null || continue
    if [ -d "$n/wireless" ]; then
      wifi=${wifi:-down}
      [ "$st" = up ] || continue
      level=4
      while read -r iface st q rest; do
        [ "${iface%:}" = "${n##*/}" ] || continue
        q=${q%.}
        level=$(( (q * 4 + 69) / 70 )); (( level < 1 )) && level=1; (( level > 4 )) && level=4
      done < /proc/net/wireless
      wifi=$level
    elif [ "$st" = up ]; then
      wired=1
    fi
  done
  if [ -n "$wired" ]; then sign net '󰈀'
  elif [ "$wifi" = down ]; then sign net '󰤫'
  elif [ -n "$wifi" ]; then
    case $wifi in 1) sign net '󰤟' ;; 2) sign net '󰤢' ;; 3) sign net '󰤥' ;; *) sign net '󰤨' ;; esac
  fi
  for b in /sys/class/power_supply/*; do
    read -r t < "$b/type" 2>/dev/null || continue
    [ "$t" = Battery ] || continue
    s=System; [ -r "$b/scope" ] && read -r s < "$b/scope"
    [ "$s" = Device ] && continue              # (a mouse's, a headset's)
    read -r cap < "$b/capacity" 2>/dev/null || continue
    read -r st < "$b/status" 2>/dev/null || st=
    if (( cap >= 88 )); then kind=$''; elif (( cap >= 63 )); then kind=$''
    elif (( cap >= 38 )); then kind=$''; elif (( cap >= 13 )); then kind=$''; else kind=$''; fi
    sign bat "$kind"; bat+=" $cap%"
    [ "$st" = Charging ] && { sign b ''; bat="$b $bat"; }
    break
  done
  put status "${net}${net:+${bat:+     }}${bat}"
}

# --------------------------------------------------------------- Caps Lock
caps() {
  local l v on= w=
  for l in /sys/class/leds/*::capslock; do
    read -r v < "$l/brightness" 2>/dev/null || continue
    [ "$v" != 0 ] && { on=1; break; }
  done
  [ -n "$on" ] && esc w "$caps_word"
  put caps "$w"
}

# ---------------------------------------------------------------- the music
music() {
  local state artist title line
  IFS=$'\t' read -r state artist title <<< "$1"
  if [ "$state" != Playing ] && [ "$state" != Paused ]; then
    put media ""; put prev ""; put play ""; put next ""
    return
  fi
  [ -z "$title" ] && title=$artist artist=
  (( ${#title} > 60 )) && title="${title:0:59}…"
  (( ${#artist} > 40 )) && artist="${artist:0:39}…"
  local a g
  esc line "$title"
  [ -n "$artist" ] && { esc a "$artist"; line+="<span alpha='62%'>  ·  $a</span>"; }
  put media "$line"
  sign g ''; put prev "$g"
  if [ "$state" = Playing ]; then sign g ''; else sign g ''; fi
  put play "$g"
  sign g ''; put next "$g"
}

# -------------------------------------------------- notifications while away
since_ms=${EPOCHREALTIME/[.,]/}; since_ms=${since_ms:0:13}
notes() {
  [ "$notes" = 1 ] && [ -r "$arrived" ] || { put notes ""; return; }
  local ts app lines= k e n=0 i=0 j
  local -A count newest
  local -a at
  while IFS=$'\t' read -r ts app; do
    [[ $ts =~ ^[0-9]+$ ]] && (( ts >= since_ms )) || continue
    [ -n "$app" ] || continue
    count[$app]=$(( ${count[$app]:-0} + 1 ))
    newest[$app]=$i
    at[i++]=$app
  done < "$arrived"
  # Newest first, four apps at most.
  for (( j = i - 1; j >= 0 && n < 4; j-- )); do
    k=${at[j]}
    [ "${newest[$k]}" = "$j" ] || continue
    esc e "$k"
    lines+="${lines:+$'\n'}$e<span alpha='62%'>  ·  ${count[$k]}</span>"
    n=$((n + 1))
  done
  put notes "$lines"
}

# -------------------------------------------------------------------- run
name; day; status; caps; notes
put media ""; put prev ""; put play ""; put next ""
if [ "$media" = 1 ] && command -v playerctl >/dev/null; then
  # (Told as it changes: one line a change, an empty one when the player goes.)
  coproc MEDIA { exec setpriv --pdeathsig TERM -- playerctl --follow metadata --format $'{{status}}\t{{artist}}\t{{title}}' 2>/dev/null; }
else
  coproc MEDIA { exec setpriv --pdeathsig TERM -- sleep infinity; }
fi
tick=0
while :; do
  if read -r -t 0.25 -u "${MEDIA[0]}" line 2>/dev/null; then
    music "$line"
  elif (( $? <= 128 )); then
    # The player's teller ended (no D-Bus, a crash): nothing plays, and the
    # loop keeps its quarter of a second without it.
    music ""
    coproc MEDIA { exec setpriv --pdeathsig TERM -- sleep infinity; }
  fi
  caps
  (( ++tick % 8 == 0 )) && notes
  (( tick % 20 == 0 )) && status
  (( tick % 120 == 0 )) && day
done
