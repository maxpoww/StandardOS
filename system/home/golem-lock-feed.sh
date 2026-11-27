# golem-lock-feed — WHAT THE LOCK SCREEN SHOWS THAT CHANGES (the Standard lock
# screen, 2026-11-27; the study: "The Standard lock screen" doc). Run by
# `lock` (idle.nix) for as long as the screen is locked; it writes each part
# as a small file in $XDG_RUNTIME_DIR/golem/lock, and hyprlock's labels read
# those files themselves (`file[update:N] golem/lock/<part>`, Golem's hyprlock
# patch): no program is started by the lock screen while it stands. This loop
# is bash builtins only (reads of /sys and /proc), a quarter of a second a
# turn; the music is told by playerctl as it changes, the weather asked every
# 30 minutes, only when its switch is on.
#
#   date      the day, in the owner's language
#   name      whose computer it is
#   status    the network and the battery
#   caps      "Caps Lock is on", while it is
#   media     what plays (title · artist); prev, play, next: its buttons' signs
#   notes     the notifications that came while locked: app · count, never text
#   weather   the sky and the temperature (switch off: nothing)
#
# Words and switches come from the dock's file for the lock screen
# (~/.local/state/golem/theme/hyprlock.conf, the `$golem_*` lines); with none,
# English and the Standard's own defaults (music and notifications on, the
# weather off). Every file is emptied when it ends.

set -u
shopt -u patsub_replacement 2>/dev/null   # (& in a replacement is a plain &)

run="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/golem"
out=$run/lock
mkdir -p "$out" || exit 1
conf="${XDG_STATE_HOME:-$HOME/.local/state}/golem/theme/hyprlock.conf"
arrived=$run/notified
cache="${XDG_CACHE_HOME:-$HOME/.cache}/golem"
icons="JetBrainsMono Nerd Font Propo"

caps_word="Caps Lock is on" media=1 notes=1 weather=0 locale=
if [ -r "$conf" ]; then
  while IFS= read -r line; do
    case $line in
      '$golem_caps = '*) caps_word=${line#*= } ;;
      '$golem_lock_media = '*) media=${line#*= } ;;
      '$golem_lock_notes = '*) notes=${line#*= } ;;
      '$golem_lock_weather = '*) weather=${line#*= } ;;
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

parts=(date name status caps media prev play next notes weather)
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

# ------------------------------------------------------------- the weather
# Where: the time zone's own city (tzdata's zone1970.tab), never looked up
# from the network or a device. Asked of Open-Meteo (no key, no account) at
# most every 30 minutes, and only while locked with the switch on.
weather_at=0
weather_show() {
  local t code day g
  [ -r "$cache/lock-weather" ] || return
  read -r t code day _ < "$cache/lock-weather" || return
  [[ $t =~ ^-?[0-9]+$ ]] || return
  case $code in
    0 | 1) if [ "$day" = 0 ]; then g='󰖔'; else g='󰖙'; fi ;;
    2) g='󰖕' ;;
    3) g='󰖐' ;;
    45 | 48) g='󰖑' ;;
    65 | 67 | 82) g='󰖖' ;;
    5[1-7] | 6[0-6] | 80 | 81) g='󰖗' ;;
    7[1-7] | 85 | 86) g='󰖘' ;;
    9[5-9]) g='󰖓' ;;
    *) g='󰖐' ;;
  esac
  sign g "$g"
  put weather "$g  $t°"
}
coords() {
  local zone line cc at z sign_la la lo d m
  zone=${TZ#:}
  if [ -z "$zone" ]; then
    zone=$(readlink -f /etc/localtime 2>/dev/null)
  fi
  zone=${zone#*zoneinfo/}
  [ -n "$zone" ] && [ -r "${TZTAB:-}" ] || return 1
  while IFS=$'\t' read -r cc at z _; do
    [ "$z" = "$zone" ] && break
  done < "$TZTAB"
  [ "$z" = "$zone" ] || return 1
  # ISO 6709: ±DDMM[SS]±DDDMM[SS] → degrees with two decimals.
  if [[ $at =~ ^([+-])([0-9]{2})([0-9]{2})[0-9]*([+-])([0-9]{3})([0-9]{2})[0-9]*$ ]]; then
    d=$((10#${BASH_REMATCH[2]})) m=$((10#${BASH_REMATCH[3]}))
    la=$(( d * 100 + m * 100 / 60 ))
    d=$((10#${BASH_REMATCH[5]})) m=$((10#${BASH_REMATCH[6]}))
    lo=$(( d * 100 + m * 100 / 60 ))
    printf '%s%d.%02d %s%d.%02d %s' "${BASH_REMATCH[1]/+/}" $((la / 100)) $((la % 100)) "${BASH_REMATCH[4]/+/}" $((lo / 100)) $((lo % 100)) "${cc%%,*}"
    return 0
  fi
  return 1
}
# Where, once: the zone's city and its country; the degrees are that
# country's (Fahrenheit in the United States and the few that use it), not
# the language's — an owner in Argentina with an English desktop reads °C.
lat= lon= country= unit=celsius
if where=$(coords); then
  read -r lat lon country <<< "$where"
  case $country in US | PR | GU | VI | AS | MP | UM | LR | BS | BZ | KY | PW | FM | MH) unit=fahrenheit ;; esac
fi
weather_ask() {
  [ -n "$lat" ] || return
  mkdir -p "$cache"
  (
    got=$(curl -sf --max-time 8 \
      "https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code,is_day&temperature_unit=$unit" \
      | jq -r '[(.current.temperature_2m | round), .current.weather_code, .current.is_day] | @tsv' 2>/dev/null)
    [ -n "$got" ] && printf '%s\t%s\t%s\n' "$got" "$EPOCHSECONDS" "$unit" > "$cache/lock-weather.part" \
      && mv -f "$cache/lock-weather.part" "$cache/lock-weather"
  ) &
}
weather() {
  [ "$weather" = 1 ] || { put weather ""; return; }
  local t c d at=0 u=
  [ -r "$cache/lock-weather" ] && read -r t c d at u < "$cache/lock-weather"
  [[ $at =~ ^[0-9]+$ ]] || at=0
  # (A reading in other degrees is no reading.)
  [ "$u" = "$unit" ] || at=0
  # Shown while under three hours old; asked again past thirty minutes.
  if (( EPOCHSECONDS - at < 10800 )); then weather_show; else put weather ""; fi
  if (( EPOCHSECONDS - at >= 1800 && EPOCHSECONDS - weather_at >= 300 )); then
    weather_at=$EPOCHSECONDS
    weather_ask
  fi
}

# -------------------------------------------------------------------- run
name; day; status; caps; notes; weather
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
  (( tick % 20 == 0 )) && { status; weather; }
  (( tick % 120 == 0 )) && day
done
