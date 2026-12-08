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
#   status    the banner's pill: the network (if up), the battery, Bluetooth
#             (if connected), as the system's gear shows them
#   caps      "Caps Lock is on", while it is
#   media     what plays (title · artist); prev, play, next: its buttons' signs
#             — none while the battery's countdown stands in their place under
#             the clock (the dock's file `battery`: battery.rs)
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
# (The bar's symbols come from the Mono cut, each scaled to its neighbours'
# ink by the dock; here the proportional one, which draws them their own size.)
nerd="JetBrainsMono Nerd Font Propo"
ink_r=235 ink_g=235 ink_b=235         # (the lock's ink; the dock's palette below)

caps_word="Caps Lock is on" media=1 notes=1 locale=
if [ -r "$conf" ]; then
  while IFS= read -r line; do
    case $line in
      '$golem_caps = '*) caps_word=${line#*= } ;;
      '$golem_ink = rgb('*)
        IFS=', ' read -r r g b <<< "${line#*rgb(}"; b=${b%)*}
        [[ $r$g$b =~ ^[0-9]+$ ]] && ink_r=$r ink_g=$g ink_b=$b ;;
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
# A FRESH INSTALL runs under the account its image was built with until the
# first rebuilt version renames it (base/users.nix; it needs the internet and
# a restart), and that account is called "Max": the first screen a person
# ever saw of their own computer called them by somebody else's name. The
# installer leaves the name they typed in ~/.config/golem/owner-name (the
# account's name, then the name to show), and the lock calls them by it
# meanwhile. Once the account has that name, /etc/passwd is the truth again
# and the file says nothing (2026-12-08).
name() {
  local me u x gecos found= typed= shown=
  me=${USER:-$(id -un)}
  if [ -r "$HOME/.config/golem/owner-name" ]; then
    { IFS= read -r typed; IFS= read -r shown; } < "$HOME/.config/golem/owner-name"
    [ -n "$typed" ] && [ "$typed" != "$me" ] && found=${shown:-$typed}
  fi
  if [ -z "$found" ]; then
    while IFS=: read -r u x x x gecos x; do
      [ "$u" = "$me" ] && { found=${gecos%%,*}; break; }
    done < /etc/passwd
  fi
  esc x "${found:-$me}"
  put name "$x"
}

# ----------------------------------- THE BANNER: the network, the battery, BT
# (Max, 2026-11-29: "the banner as on the system but on the lockscreen… the
# pills of the wifi (if connected), baterry, and BT (if connected)"). The
# gear's readings as the system shows them (the dock's stats.rs): its symbols
# from its icon font, each in the ink with 28 % of how it stands — blue
# connected, green fine, yellow worth a look, red at the limit, the bar's own
# colours and limits — and the battery's figure. What is not connected is not
# there.
tint() {   # $1 var · $2 symbol · $3 how it stands · $4 its size, % of the words'
  # (Its own names: a local g would hide the caller's g that $1 names.)
  local _r _g _b
  case $3 in
    blue) _r=0x4a _g=0xa3 _b=0xff ;;
    green) _r=0x35 _g=0xd0 _b=0x6a ;;
    yellow) _r=0xff _g=0xd2 _b=0x3f ;;
    red) _r=0xff _g=0x5b _b=0x52 ;;
    *) _r=$ink_r _g=$ink_g _b=$ink_b ;;
  esac
  printf -v "$1" "<span font_family='%s' size='%s%%' foreground='#%02x%02x%02x'>%s</span>" "$nerd" "$4" \
    $(( (ink_r * 72 + _r * 28) / 100 )) $(( (ink_g * 72 + _g * 28) / 100 )) $(( (ink_b * 72 + _b * 28) / 100 )) "$2"
}
status() {
  local n st q iface rest pct= wired= wifi= cap b t s kind state g line= p
  local -a pills=()
  for n in /sys/class/net/*; do
    [ -e "$n/device" ] || continue            # (the machine's own, not a bridge)
    read -r st < "$n/operstate" 2>/dev/null || continue
    if [ -d "$n/wireless" ]; then
      [ "$st" = up ] || continue
      wifi=1 pct=100
      while read -r iface st q rest; do
        [ "${iface%:}" = "${n##*/}" ] || continue
        q=${q%.}
        [[ $q =~ ^[0-9]+$ ]] && pct=$(( q * 100 / 70 ))
      done < /proc/net/wireless
    elif [ "$st" = up ]; then
      wired=1
    fi
  done
  # The link: the cable, else the Wi-Fi at its strength (yellow under 40 %).
  if [ -n "$wired" ]; then
    tint g $'\U000F0200' blue 125; pills+=("$g")
  elif [ -n "$wifi" ]; then
    case $(( pct * 4 / 101 )) in 0) kind=$'\U000F091F' ;; 1) kind=$'\U000F0922' ;; 2) kind=$'\U000F0925' ;; *) kind=$'\U000F0928' ;; esac
    state=blue; (( pct < 40 )) && state=yellow
    tint g "$kind" "$state" 135; pills+=("$g")
  fi
  # The battery: its level's symbol (green, yellow under 40 %, red under 15),
  # the bolt while it charges (blue), and its figure.
  for b in /sys/class/power_supply/*; do
    read -r t < "$b/type" 2>/dev/null || continue
    [ "$t" = Battery ] || continue
    s=System; [ -r "$b/scope" ] && read -r s < "$b/scope"
    [ "$s" = Device ] && continue              # (a mouse's, a headset's)
    read -r cap < "$b/capacity" 2>/dev/null || continue
    [[ $cap =~ ^[0-9]+$ ]] || continue
    read -r st < "$b/status" 2>/dev/null || st=
    if [ "$st" = Charging ]; then
      tint g $'' blue 120
    else
      case $(( cap * 5 / 101 )) in 0) kind=$'' ;; 1) kind=$'' ;; 2) kind=$'' ;; 3) kind=$'' ;; *) kind=$'' ;; esac
      state=green; (( cap < 40 )) && state=yellow; (( cap < 15 )) && state=red
      tint g "$kind" "$state" 135
    fi
    pills+=("$g $cap%")
    break
  done
  # Bluetooth, while something is connected to it (the kernel's own: a link
  # is an hciN:<handle> beside its adapter).
  for b in /sys/class/bluetooth/hci*:*; do
    [ -e "$b" ] || continue
    tint g $'\U000F00B1' blue 125; pills+=("$g")
    break
  done
  for p in "${pills[@]}"; do line+="${line:+  }$p"; done
  put status "$line"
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
playing=   # the player's last line, kept while the countdown hides it
counting=  # the battery's countdown stands under the clock (1)
music() {
  local state artist title line
  playing=$1
  IFS=$'\t' read -r state artist title <<< "$1"
  if [ -n "$counting" ] || { [ "$state" != Playing ] && [ "$state" != Paused ]; }; then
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
  # The battery's countdown came or went: the music steps aside or back.
  c=; [ -s "$out/battery" ] && c=1
  [ "$c" != "$counting" ] && { counting=$c; music "$playing"; }
  caps
  (( ++tick % 8 == 0 )) && notes
  (( tick % 20 == 0 )) && status
  (( tick % 120 == 0 )) && day
done
