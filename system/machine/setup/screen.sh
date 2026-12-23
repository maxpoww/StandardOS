#!/usr/bin/env bash
# setup/screen.sh — THE SCREEN of "Finishing the installation" (run.sh starts
# it on tty1 and starts it again if it dies; ../setup-screen.nix;
# proyectos/pantalla-terminando-de-instalar.md §2.2, §2.12).
#
# It only draws, and asks: it reads $RUN/state (the orchestrator's key=value
# file, on /run: it never waits on the disk to draw) and writes the person's
# answers — a Wi-Fi network and its password, "use the computer now" — to
# $RUN/request. The build is another unit: nothing here touches it.
#
# THE INSTALLER'S LOOK (Max's decision 1: "it is like it rebooted to continue
# installing"): white on black, the two-space margin, no accent colour, the
# 42-cell bar, the pick list and the masked field of
# Installer/preinstall/mockup/install-cli — those pieces are copied from it
# below, each named where it came from, and changed only where this screen
# needs it (a line wrapped instead of cut; the bar's label moved under it
# when it does not fit).
#
# THE WORDS are the system's (system/i18n, golem-say), in the owner's
# language (GOLEM_SETTINGS: the settings.json the installer seeded) — every
# one resolved ONCE, at the start, never a process per repaint.
#
#   screen.sh                         the screen (a terminal on stdin/stdout)
#   screen.sh --dump STATE-FILE… [--sizes "80x25 100x37"] [--console]
#                                     frames as plain text, no terminal: each
#                                     state file at each size, headed
#                                     "=== <file> <size>" (checks.setup-screen-
#                                     states; --console: the letters the
#                                     console font draws). In a dumped state,
#                                     dump_mode / dump_ssid / dump_field /
#                                     dump_err stand for what the person typed,
#                                     and GOLEM_SETUP_NOW for the clock.
#   screen.sh --words [--console]     every word it says, id<TAB>text
set -uo pipefail
[[ ${LC_ALL:-} == *UTF-8* || ${LANG:-} == *UTF-8* ]] || export LC_ALL=C.UTF-8

RUN=${GOLEM_SETUP_RUN:-/run/golem-setup}
DUMP=""; DUMPS=(); SIZES="80x25"; COLS=""; ROWS=""; CONSOLE=no; WORDS=no
while [ $# -gt 0 ]; do
  case $1 in
    --dump) DUMPS+=("$2"); shift ;;
    --sizes) SIZES=$2; shift ;;
    --console) CONSOLE=yes ;;
    --words) WORDS=yes ;;
    *) echo "screen.sh: unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done
[ "${#DUMPS[@]}" -gt 0 ] || [ "$WORDS" = yes ] || [ "${TERM:-}" != linux ] || CONSOLE=yes
# NOW: seconds since the start (/proc/uptime), as run.sh counts them (its
# prep_since): the wall clock may be put right while the screen runs.
now() {
  local up=""
  if [ -n "${GOLEM_SETUP_NOW:-}" ]; then NOW=$GOLEM_SETUP_NOW; return; fi
  { read -r up _ < /proc/uptime; } 2>/dev/null
  if [ -n "$up" ]; then NOW=${up%.*}; else printf -v NOW '%(%s)T' -1; fi
}

say() { golem-say "$@"; }

# ══ LOOK (install-cli: the palette, unchanged) ════════════════════════════
esc=$'\e'
NORM="$esc[0m"; BOLD="$esc[1m"
fg() { printf '%s' "$esc[38;5;$1m"; }
C_ASK=$(fg 252); C_VALUE=$(fg 252); C_DIM=$(fg 240); C_LABEL=$(fg 244)
C_ACCENT=$(fg 255); C_ACCENT_TX="$(fg 255)$BOLD"; C_TICK=$(fg 250); C_RED=$(fg 174)
TICK='·'; CARET='›'; IND='  '

# ══ WIDTH (install-cli: dwidth, pad_to; wrap is this screen's) ════════════
# The width of $1 in cells (DW), without a process: the screen repaints every
# half second, and a fork per measure made a frame 0.2 s on the dev box.
# ASCII is one cell each; of the rest, combining marks none and CJK/Hangul
# two (install-cli's rule) — only the few letters past ASCII are looked at.
dw() {
  local rest=${1//[ -~]/} i c cp n=0
  if [ -z "$rest" ]; then DW=${#1}; return 0; fi
  for (( i = 0; i < ${#rest}; i++ )); do
    c=${rest:i:1}
    printf -v cp '%d' "'$c" 2>/dev/null || continue
    if (( cp >= 0x0300 && cp <= 0x036F )); then n=$(( n - 1 ))
    elif (( (cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0xA4CF) ||
            (cp >= 0xAC00 && cp <= 0xD7A3) || (cp >= 0xF900 && cp <= 0xFAFF) ||
            (cp >= 0xFF00 && cp <= 0xFF60) )); then n=$(( n + 1 ))
    fi
  done
  DW=$(( ${#1} + n ))
}
dwidth() { local DW; dw "$1"; printf '%d' "$DW"; }
pad_to() {
  local DW; dw "$1"
  printf '%s' "$1"
  (( $2 > DW )) && printf '%*s' "$(( $2 - DW ))" ''
  return 0
}
pad() {   # pad <text> <cols>: PAD, without a process
  local DW; dw "$1"
  PAD=$1
  (( $2 > DW )) && printf -v PAD '%s%*s' "$1" "$(( $2 - DW ))" ''
  return 0
}
# $1 cut to $2 columns, three dots where it was cut (never the one-glyph
# ellipsis: the console font draws it as one dot — install-cli's fit_to).
fit_to() { fit "$1" "$2"; printf '%s' "$FIT"; }
fit() {   # fit <text> <cols>: FIT, without a process
  local s=$1 n DW
  FIT=""
  (( $2 >= 6 )) || return 0
  dw "$s"; (( DW <= $2 )) && { FIT=$s; return 0; }
  n=$(( $2 - 3 )); s=${s:0:n}
  dw "$s"; (( DW > n )) && s=${s:0:n/2}
  while [[ $s == *' ' ]]; do s=${s%?}; done
  FIT="$s..."
}
# $1 broken into lines of at most $2 columns, at spaces (a word longer than a
# line is cut): the screen's sentences are long, and a cut one says half.
WRAPPED=()
wrap_to() {
  local text=$1 width=$2 word line="" w lw=0
  WRAPPED=()
  local DW
  for word in $text; do
    dw "$word"; w=$DW
    if (( lw == 0 )); then line=$word; lw=$w
    elif (( lw + 1 + w <= width )); then line+=" $word"; lw=$(( lw + 1 + w ))
    else WRAPPED+=("$line"); line=$word; lw=$w; fi
    if (( lw > width )); then fit "$line" "$width"; WRAPPED+=("$FIT"); line=""; lw=0; fi
  done
  (( lw > 0 )) && WRAPPED+=("$line")
  return 0
}

# ══ THE CONSOLE'S LETTERS (install-cli: console_draws, THE SHAPING NOTE) ══
# fbcon draws with the kernel's font: the 256 glyphs of code page 437 — ASCII,
# the Latin letters below, and the box and block shapes this screen draws
# with. A letter it lacks (Portuguese ã õ, ¿ is there, … is not) is written
# the nearest way it has, the rest of the line as it is (install-cli shows a
# whole row in Latin instead; here a sentence keeps every letter it can).
CP437='ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜáíóúñÑßªº¿¡«»°±²·█░▒▓›'
console_draws() {
  local s=$1 i c cp
  for (( i = 0; i < ${#s}; i++ )); do
    c=${s:i:1}
    printf -v cp '%d' "'$c" 2>/dev/null || return 1
    (( cp < 128 )) && continue
    [[ $CP437 == *"$c"* ]] || return 1
  done
  return 0
}
declare -A NEAR=( [ã]=a [õ]=o [Ã]=A [Õ]=O [Á]=A [Í]=I [Ó]=O [Ú]=U [À]=A [È]=E [Ì]=I [Ò]=O [Ù]=U
  [Â]=A [Ê]=E [Î]=I [Ô]=O [Û]=U [Ë]=E [Ï]=I [œ]=oe [Œ]=OE ['…']=... ['—']=- ['–']=- ['„']='"'
  ['“']='"' ['”']='"' ['‘']="'" ['’']="'" ['‹']='<' [ẽ]=e [ũ]=u [ĩ]=i )
console_text() {
  local s=$1 out="" i c cp
  if [ "$CONSOLE" != yes ] || console_draws "$s"; then printf '%s' "$s"; return 0; fi
  for (( i = 0; i < ${#s}; i++ )); do
    c=${s:i:1}
    printf -v cp '%d' "'$c" 2>/dev/null || cp=63
    if (( cp < 128 )) || [[ $CP437 == *"$c"* ]]; then out+=$c
    elif [ -n "${NEAR[$c]+x}" ]; then out+=${NEAR[$c]}
    else out+='?'; fi
  done
  printf '%s' "$out"
}

# ══ THE WORDS, once ═══════════════════════════════════════════════════════
# Every one a `say "…"` literal: system/i18n/check.sh holds the catalogues to
# exactly these. Holes ({0} {1}) are left in and filled per frame (fill).
declare -A W=()
w() { W[$1]=$(console_text "$2"); }
words() {
  w title      "$(say "Finishing the installation")"
  w almost     "$(say "Almost there. Do not turn off the computer.")"
  w usually    "$(say "It usually takes 5 to 30 minutes. It restarts by itself when it is done.")"
  w steps      "$(say "connection · download · building · done")"
  w checking   "$(say "Checking the connection")"
  w choose     "$(say "No internet. Connect a network cable or choose a Wi-Fi network:")"
  w no-device  "$(say "No Wi-Fi found. Connect a network cable, or your phone by USB with «Share internet» on.")"
  w no-internet "$(say "Connected to «{0}», but no internet: choose another network or connect a cable.")"
  w portal     "$(say "This network asks you to sign in on a web page: choose another network or connect a cable.")"
  # A cable with no internet behind it: it has no name, and the actions are
  # the ones the machine has (a Wi-Fi network only where a card can use one).
  w cable-wifi "$(say "Connected by cable, but no internet: choose a Wi-Fi network or try another cable.")"
  w cable      "$(say "Connected by cable, but no internet: check the router, or connect your phone by USB with «Share internet» on.")"
  w cable-portal-wifi "$(say "Connected by cable, but the network asks you to sign in on a web page: choose a Wi-Fi network or try another cable.")"
  w cable-portal "$(say "Connected by cable, but the network asks you to sign in on a web page: try another cable, or connect your phone by USB with «Share internet» on.")"
  w enterprise "$(say "This network needs a user name: choose another one or connect a cable.")"
  w hardblock  "$(say "Turn Wi-Fi on with its switch or its key")"
  w password   "$(say "Password for «{0}»")"
  w wrong      "$(say "That password did not work. Try again.")"
  w connecting "$(say "Connecting to «{0}»…")"
  w other      "$(say "Other network…")"
  w netname    "$(say "Network name")"
  w listkeys   "$(say "type to narrow  ·  ↑↓ move  ·  ENTER connects")"
  w fieldkeys  "$(say "ENTER connects  ·  ESC back")"
  w waiting-net "$(say "Waiting for the internet… it continues by itself")"
  w clock      "$(say "Setting the clock")"
  w prepare    "$(say "Preparing")"
  w download   "$(say "Downloading {0} of {1} MB")"
  w build      "$(say "Building your system")"
  w resumed    "$(say "Continuing where it left off")"
  w battery    "$(say "On battery ({0} %). Plug it in so it does not turn off halfway.")"
  w battery-low "$(say "Battery low ({0} %). Plug it in to continue.")"
  w stall      "$(say "The connection is very slow or stopped; it continues by itself.")"
  w long       "$(say "It is taking longer than usual; it continues by itself.")"
  w lock       "$(say "Waiting for another system task: {0}")"
  w finish     "$(say "Done. Restarting…")"
  w usb        "$(say "Remove the USB stick so it starts from its own disk.")"
  w crypt      "$(say "When it restarts it asks for the disk password once more.")"
  w offer      "$(say "Use the computer now — it finishes the next time there is internet")"
  w handover   "$(say "It could not finish installing now. It finishes by itself later.")"
  w shutdown   "$(say "Shutting down — when you turn it on, it continues where it left off.")"
  w poweroff   "$(say "Turning off to protect the battery; when you turn it on, it continues where it left off.")"
  W[deferred]=${W[offer]}
  # The four steps' names, one string (one row of the approved words); split
  # here, and English's own when a translation does not have four.
  local IFS=$'\x1f' parts
  parts=${W[steps]// · /$'\x1f'}
  read -r -a STEP <<< "$parts"
  if [ "${#STEP[@]}" != 4 ]; then STEP=(connection download building done); fi
}
fill() {   # fill <template> [values…]: {0} {1} … as golem-say fills them (FILLED)
  local t=$1 i=0 v; shift
  for v in "$@"; do t=${t//\{$i\}/$v}; i=$((i + 1)); done
  FILLED=$t
}

# ══ THE STATE ═════════════════════════════════════════════════════════════
declare -A S=()
STATE_SIG=""
read_state() {
  local f=${DUMP:-$RUN/state} k v sig
  sig=$(stat -c '%Y.%s.%i' "$f" 2>/dev/null) || sig=none
  [ "$sig" != "$STATE_SIG" ] || return 1
  STATE_SIG=$sig
  S=()
  [ -r "$f" ] || return 0
  while IFS= read -r line; do
    k=${line%%=*}; v=${line#*=}
    [ -n "$k" ] && S[$k]=$v
  done < "$f"
  return 0
}
st() { printf '%s' "${S[$1]:-}"; }

# The Wi-Fi networks the orchestrator found: in-use:ssid:signal:security.
NETS=(); NSIG=(); NSEC=()
read_nets() {
  local line rest ssid sig sec
  NETS=(); NSIG=(); NSEC=()
  [ -n "$DUMP" ] && [ -f "${DUMP%/*}/wifi" ] && f=${DUMP%/*}/wifi || f=$RUN/wifi
  # (No list — no Wi-Fi card, or none found yet — is no list: nothing on the
  # journal at every start, as "…/wifi: No such file" was.)
  [ -r "$f" ] || return 0
  while IFS= read -r line; do
    rest=${line#*:}                       # in-use
    sec=${rest##*:}; rest=${rest%:*}      # security (last)
    sig=${rest##*:}; ssid=${rest%:*}      # signal, then the name (it may hold '\:')
    ssid=${ssid//\\:/:}
    [ -n "$ssid" ] || continue
    local dup=no s
    for s in "${NETS[@]}"; do [ "$s" = "$ssid" ] && dup=yes; done
    [ "$dup" = yes ] && continue
    NETS+=("$ssid"); NSIG+=("${sig:-0}"); NSEC+=("$sec")
  done < "$f"
}

# ══ THE FRAME ═════════════════════════════════════════════════════════════
L=()                         # the lines of this frame, with their colours
line() { L+=("$1"); }
blank() { L+=(""); }
para() {   # para <colour> <text>: wrapped to the screen, the margin on each line
  local l
  wrap_to "$2" $(( COLS_NOW - ${#IND} - 1 ))
  for l in "${WRAPPED[@]}"; do L+=("$IND$1$l$NORM"); done
}

# install-cli's paint_bar, as one string: the 42 cells, the percentage, the
# phase's name (bright). Under the bar instead when it does not fit beside it.
bar_line() {
  local pct=$1 label=$2 w=42 fill f e room
  (( pct > 100 )) && pct=100
  fill=$(( pct * w / 100 ))
  printf -v f "%${fill}s" ''; f=${f// /█}
  printf -v e "%$(( w - fill ))s" ''; e=${e// /░}
  local p3; printf -v p3 '%3d' "$pct"
  room=$(( COLS_NOW - ${#IND} - w - 10 ))
  local DW; dw "$label"
  if [ -z "$label" ] || (( DW <= room )); then
    line "$IND$C_ACCENT$f$C_DIM$e$NORM   $C_VALUE$p3%$NORM   $C_VALUE$label$NORM"
  else
    line "$IND$C_ACCENT$f$C_DIM$e$NORM   $C_VALUE$p3%$NORM"
    para "$C_VALUE" "$label"
  fi
}

# The four steps, done · now › later.
steps_block() {
  local cur=${S[step]:-1} i mark col lw=0 n value DW
  for n in "${STEP[@]}"; do dw "$n"; (( DW > lw )) && lw=$DW; done
  for i in 0 1 2 3; do
    value=""
    if (( i + 1 < cur )); then mark="$C_TICK$TICK"; col=$C_LABEL
    elif (( i + 1 == cur )); then mark="$C_ACCENT$CARET"; col=$C_ACCENT_TX
    else mark=" "; col=$C_DIM; fi
    case $i in
      0) [ -n "${S[net]:-}" ] && (( cur > 1 )) && value="Wi-Fi «${S[net]:-}»" ;;
      1) [ -n "${S[dl_total]:-}" ] && [ "${S[dl_total]:-}" != 0 ] && (( cur >= 2 )) && value="${S[dl_done]:-} / ${S[dl_total]:-} MB" ;;
    esac
    pad "${STEP[$i]}" "$lw"; fit "$value" $(( COLS_NOW - lw - 8 ))
    line "$IND$mark$NORM $col$PAD$NORM   $C_VALUE$FIT$NORM"
  done
}

# The phase's own words, for the bar (LABEL).
phase_label() {
  local dots NOW el
  LABEL=""
  case ${S[state]:-} in
    clock) LABEL=${W[clock]} ;;
    prepare)
      # No measure here (fetch, merge, evaluation): the bar holds, a dot moves,
      # and after a minute the time it has taken.
      now
      dots=("·  " " · " "  ·"); el=$(( NOW - ${S[prep_since]:-$NOW} ))
      LABEL="${W[prepare]} ${dots[$(( NOW % 3 ))]}"
      (( el >= 60 )) && printf -v LABEL '%s %d:%02d' "$LABEL" $(( el / 60 )) $(( el % 60 ))
      ;;
    download) fill "${W[download]}" "${S[dl_done]:-}" "${S[dl_total]:-}"; LABEL=$FILLED ;;
    build | waiting-lock) LABEL=${W[build]} ;;
    finish | reboot) LABEL=${W[finish]} ;;
  esac
  return 0
}

frame() {
  local state cause arg pct label i r first view sel
  L=()
  state=${S[state]:-}; cause=${S[cause]:-}; arg=${S[arg]:-}; pct=${S[pct]:-0}
  [[ $pct =~ ^[0-9]+$ ]] || pct=0
  blank
  line "$IND$C_ASK$BOLD${W[title]}$NORM"
  case $state in
    handover | shutdown | poweroff) ;;
    *) para "$C_VALUE" "${W[almost]}"; para "$C_DIM" "${W[usually]}" ;;
  esac
  blank
  steps_block
  blank
  phase_label; label=$LABEL
  bar_line "$pct" "$label"
  blank

  # The cause and its action (a state without words does not exist).
  case $cause in
    choose | no-device | portal | hardblock | waiting-net | handover | deferred | shutdown | poweroff | \
    cable-wifi | cable | cable-portal-wifi | cable-portal)
      para "$C_VALUE" "${W[$cause]}" ;;
    no-internet) fill "${W[no-internet]}" "$arg"; para "$C_VALUE" "$FILLED" ;;
    battery-low) fill "${W[battery-low]}" "${S[battery]:-$arg}"; para "$C_RED" "$FILLED" ;;
    lock) fill "${W[lock]}" "$arg"; para "$C_VALUE" "$FILLED" ;;
    checking) [ "$state" = connect ] && para "$C_DIM" "${W[checking]}" ;;
  esac
  [ "${S[wifi_err]:-}" = enterprise ] && [ "$MODE" = list ] && para "$C_RED" "${W[enterprise]}"

  # The waits the build can meet, and the power.
  [ "${S[stall]:-}" = 1 ] && [ "$state" = download ] && para "$C_VALUE" "${W[stall]}"
  [ "${S[long]:-}" = 1 ] && para "$C_DIM" "${W[long]}"
  [ "${S[resumed]:-}" = 1 ] && [ "$state" != finish ] && [ "$state" != reboot ] && para "$C_DIM" "${W[resumed]}"
  if [ "${S[power]:-}" = battery ] && [ "$cause" != battery-low ]; then
    fill "${W[battery]}" "${S[battery]:-}"; para "$C_VALUE" "$FILLED"
  elif [ "${S[power]:-}" = low ] && [ "$cause" != battery-low ]; then
    fill "${W[battery-low]}" "${S[battery]:-}"; para "$C_RED" "$FILLED"
  fi
  [ "${S[usb]:-}" = 1 ] && para "$C_VALUE" "${W[usb]}"
  [ "${S[crypt]:-}" = 1 ] && { [ "$state" = finish ] || [ "$state" = reboot ]; } && para "$C_DIM" "${W[crypt]}"

  # The Wi-Fi: the list, a name, a password.
  if [ "$state" = wifi ] || [ "$MODE" != status ]; then
    case $MODE in
      list | status)
        [ "$state" = wifi ] || return 0
        blank
        view=$(( ROWS_NOW - ${#L[@]} - 6 )); (( view > 8 )) && view=8; (( view < 2 )) && view=2
        filter_nets
        (( SEL >= ${#MATCH[@]} )) && SEL=$(( ${#MATCH[@]} - 1 )); (( SEL < 0 )) && SEL=0
        first=0; (( SEL >= view )) && first=$(( SEL - view + 1 ))
        line "$IND$C_ACCENT$CARET$NORM $C_ASK$QUERY$NORM$( [ -z "$DUMP" ] && printf '%s[7m %s[0m' "$esc" "$esc")"
        for (( i = first; i < first + view && i < ${#MATCH[@]}; i++ )); do
          r=${MATCH[$i]}
          net_row "$r"
          if (( i == SEL )); then
            line "$IND  $C_ACCENT$CARET $C_ACCENT_TX$ROW$NORM"
          else
            line "$IND    $C_VALUE$ROW$NORM"
          fi
        done
        blank
        fit "${W[listkeys]}" $(( COLS_NOW - 3 ))
        line "$IND$C_DIM$FIT$NORM" ;;
      password | name)
        blank
        if [ "$MODE" = name ]; then line "$IND$C_ASK${W[netname]}$NORM"
        else fill "${W[password]}" "$PICKED_SSID"; fit "$FILLED" $(( COLS_NOW - 3 )); line "$IND$C_ASK$FIT$NORM"; fi
        blank
        local shown=$FIELD
        if [ "$MODE" = password ]; then printf -v shown '%*s' "${#FIELD}" ''; shown=${shown// /*}; fi
        line "$IND$C_ACCENT$CARET$NORM $C_VALUE$shown$NORM$( [ -z "$DUMP" ] && printf '%s[7m %s[0m' "$esc" "$esc")"
        blank
        if [ -n "$FIELD_ERR" ]; then para "$C_RED" "$FIELD_ERR"
        else line "$IND$C_DIM${W[fieldkeys]}$NORM"; fi ;;
      connecting)
        blank
        fill "${W[connecting]}" "$PICKED_SSID"; para "$C_VALUE" "$FILLED" ;;
    esac
  fi

  # Decision 2: no way online for a while — the computer now.
  if [ "${S[offer]:-}" = 1 ] && { [ "$state" = connect ] || [ "$state" = wifi ] || [ "$state" = wait-net ]; }; then
    blank
    wrap_to "${W[offer]}" $(( COLS_NOW - ${#IND} - 6 ))
    line "$IND${C_DIM}ESC$NORM  $C_VALUE${WRAPPED[0]}$NORM"
    for (( i = 1; i < ${#WRAPPED[@]}; i++ )); do line "$IND     $C_VALUE${WRAPPED[$i]}$NORM"; done
  fi
  return 0
}

# A network's row: its name, its signal in four cells (ROW).
net_row() {
  local r=$1 name sig n cells
  if [ "$r" = other ]; then ROW=${W[other]}; return; fi
  name=${NETS[$r]}; sig=${NSIG[$r]:-0}
  [[ $sig =~ ^[0-9]+$ ]] || sig=0
  n=$(( (sig + 24) / 25 )); (( n > 4 )) && n=4; (( n < 1 )) && n=1
  cells=$(printf "%${n}s" ''); cells=${cells// /█}
  local rest; rest=$(printf "%$(( 4 - n ))s" ''); rest=${rest// /░}
  fit "$name" 32; pad "$FIT" 32
  ROW="$PAD  $cells$rest"
}

# ══ THE PICK (install-cli's: type to narrow, ↑↓, ENTER) ═══════════════════
MODE=status; QUERY=""; SEL=0; MATCH=(); FIELD=""; FIELD_ERR=""; PICKED=""; PICKED_SSID=""; HIDDEN=0
filter_nets() {
  local i q=${QUERY,,}
  MATCH=()
  for i in "${!NETS[@]}"; do
    [ -z "$q" ] || [[ ${NETS[$i],,} == *"$q"* ]] && MATCH+=("$i")
  done
  MATCH+=(other)
}

REQ_ID=0
request() {   # request verb=… ssid=… — written whole, root's alone
  local tmp=$RUN/request.tmp
  REQ_ID=$((REQ_ID + 1))
  ( umask 077; printf '%s\n' "$@" "id=$REQ_ID" > "$tmp" ) && mv -f "$tmp" "$RUN/request"
}

# ══ KEYS (install-cli's read_key) ═════════════════════════════════════════
KEY=''
read_key() {
  local k rest r2 rc
  IFS= read -rsn1 -t "$1" k; rc=$?
  if (( rc != 0 )); then
    KEY=''
    (( rc > 128 )) && return 2
    exit 0                                # no terminal any more: run.sh starts one again
  fi
  case $k in
    '')       KEY=ENTER ;;
    $'\e')    IFS= read -rsn2 -t 0.05 rest
              case $rest in
                '[A') KEY=UP ;; '[B') KEY=DOWN ;;
                '') KEY=ESC ;;
                '[[') IFS= read -rsn1 -t 0.05 r2; KEY=OTHER ;;
                '[1' | '[2' | '[3' | '[5' | '[6') IFS= read -rsn2 -t 0.05 r2; KEY=OTHER ;;
                *) KEY=OTHER ;;
              esac ;;
    $'\177' | $'\b') KEY=BACK ;;
    $'\t')    KEY=OTHER ;;
    [[:cntrl:]]) KEY=OTHER ;;
    *)        KEY=$k ;;
  esac
  return 0
}

on_key() {
  local r
  case $MODE in
    status | list)
      if [ "$KEY" = ESC ] && [ "${S[offer]:-}" = 1 ]; then request verb=use-now; return; fi
      [ "${S[state]:-}" = wifi ] || return 0
      MODE=list
      filter_nets
      case $KEY in
        UP) SEL=$((SEL - 1)); (( SEL < 0 )) && SEL=0 ;;
        DOWN) SEL=$((SEL + 1)) ;;
        BACK) QUERY=${QUERY%?}; SEL=0 ;;
        ESC) QUERY=""; SEL=0 ;;
        ENTER)
          r=${MATCH[$SEL]:-}
          [ -n "$r" ] || return 0
          # (The search is spent on this choice: the list comes back whole.)
          QUERY=""; SEL=0; FIELD=""; FIELD_ERR=""
          if [ "$r" = other ]; then HIDDEN=1; PICKED_SSID=""; PICKED_SEC=""; MODE=name
          else
            HIDDEN=0; PICKED_SSID=${NETS[$r]}; PICKED_SEC=${NSEC[$r]}
            if [ -z "$PICKED_SEC" ] || [ "$PICKED_SEC" = -- ]; then
              request verb=wifi "ssid=$PICKED_SSID" psk= security= hidden=0; MODE=connecting; SENT=$REQ_ID
            else MODE=password; fi
          fi ;;
        OTHER) ;;
        *) QUERY+=$KEY; SEL=0 ;;
      esac ;;
    name | password)
      case $KEY in
        ENTER)
          if [ "$MODE" = name ]; then
            [ -n "$FIELD" ] || return 0
            PICKED_SSID=$FIELD; FIELD=""; MODE=password
          else
            request verb=wifi "ssid=$PICKED_SSID" "psk=$FIELD" "security=${PICKED_SEC:-WPA2}" "hidden=$HIDDEN"
            SENT=$REQ_ID; FIELD=""; MODE=connecting
          fi ;;
        ESC) MODE=list; FIELD=""; FIELD_ERR="" ;;
        BACK) FIELD=${FIELD%?}; FIELD_ERR="" ;;
        UP | DOWN | OTHER) ;;
        *) FIELD+=$KEY; FIELD_ERR="" ;;
      esac ;;
    connecting) ;;
  esac
}

# The orchestrator's answer to what was asked: connected (the state moves on),
# or the password again with its red line, or the list.
SENT=0; PICKED_SEC=""
follow_request() {
  [ "$MODE" = connecting ] || return 0
  [ -n "${S[connecting]:-}" ] && return 0
  [ "${S[wifi_id]:-}" = "$SENT" ] || { [ "${S[state]:-}" != wifi ] && [ "${S[state]:-}" != connect ] && MODE=status; return 0; }
  case ${S[wifi_err]:-} in
    wrong) MODE=password; FIELD=""; FIELD_ERR=${W[wrong]} ;;
    enterprise | failed) MODE=list ;;
    *) MODE=status ;;
  esac
}

# ══ PAINT ═════════════════════════════════════════════════════════════════
COLS_NOW=80; ROWS_NOW=25
size() {
  local s
  if [ -n "$COLS" ]; then COLS_NOW=$COLS; ROWS_NOW=${ROWS:-25}; return; fi
  s=$(stty size 2>/dev/null) || s="25 80"
  ROWS_NOW=${s% *}; COLS_NOW=${s#* }
  [[ $COLS_NOW =~ ^[0-9]+$ ]] && (( COLS_NOW >= 40 )) || COLS_NOW=80
  [[ $ROWS_NOW =~ ^[0-9]+$ ]] && (( ROWS_NOW >= 10 )) || ROWS_NOW=25
}
# Drawn over itself from the top, every line ended by an erase to its end and
# the rest of the screen erased after the last: no blank frame, no flicker
# (install-cli's paint_bar, for the whole screen) — and a line the kernel
# printed over the screen is gone at the next frame.
paint() {
  local l out="$esc[H" n=0
  for l in "${L[@]}"; do
    (( n < ROWS_NOW - 1 )) || break
    out+="$l$esc[K"$'\n'; n=$((n + 1))
  done
  printf '%s%s[J' "$out" "$esc"
}

if [ "$WORDS" = yes ]; then
  words
  for k in "${!W[@]}"; do printf '%s\t%s\n' "$k" "${W[$k]}"; done | sort
  exit 0
fi
if [ "${#DUMPS[@]}" -gt 0 ]; then
  words
  for DUMP in "${DUMPS[@]}"; do
    for sz in $SIZES; do
      COLS=${sz%x*}; ROWS=${sz#*x}
      STATE_SIG=""; read_state; read_nets; size
      MODE=status; QUERY=""; SEL=0; FIELD=""; FIELD_ERR=""; PICKED_SSID=""
      [ "${S[state]:-}" = wifi ] && MODE=list
      if [ -n "${S[dump_mode]:-}" ]; then
        MODE=${S[dump_mode]:-}; PICKED_SSID=${S[dump_ssid]:-}; FIELD=${S[dump_field]:-}
        [ -z "${S[dump_err]:-}" ] || FIELD_ERR=${W[wrong]}
      fi
      frame
      printf '=== %s %s\n' "${DUMP##*/}" "$sz"
      for l in "${L[@]}"; do printf '%s\n' "$l"; done | sed 's/\x1b\[[0-9;]*m//g; s/\x1b\[7m \x1b\[0m//g'
    done
  done
  exit 0
fi

# The console: never blank, never asleep (a black screen invites the power
# button), the cursor hidden; the keymap is the owner's (vconsole.conf).
setterm --blank 0 --powersave off 2>/dev/null
printf '%s[?25l%s[2J' "$esc" "$esc"
trap 'printf "%s[?25h" "$esc"' EXIT
trap 'exit 0' TERM
words
size; read_state; read_nets
last_size="$COLS_NOW $ROWS_NOW"
while :; do
  changed=no
  read_state && changed=yes
  follow_request
  size
  if [ "$COLS_NOW $ROWS_NOW" != "$last_size" ]; then last_size="$COLS_NOW $ROWS_NOW"; printf '%s[2J' "$esc"; fi
  [ "${S[state]:-}" = wifi ] && read_nets
  frame
  paint
  if read_key 0.5; then on_key; frame; paint; fi
done
