# setup/wifi.sh — A WI-FI NETWORK THE PERSON CHOSE, shared by the screen
# (run.sh) and the installer's Wi-Fi step (Installer/preinstall/mockup/
# install-cli): one code, sourced. Needs NMDIR, RUN, RESCAN_GRACE and
# say_log, and now() (setup/clock.sh).
# shellcheck shell=bash
# A NETWORK THE PERSON CHOSE, made by root as NetworkManager's own file: the
# password is never on a command line (/proc/*/cmdline is anyone's to read).
# Named after the network, kept for the owner's own system (gen-2 starts
# online).
kf_escape() {   # a keyfile string value
  local v=$1
  v=${v//\\/\\\\}; v=${v//$'\n'/\\n}; v=${v//$'\t'/\\t}; v=${v//$'\r'/\\r}
  [[ $v == ' '* ]] && v="\\s${v# }"
  printf '%s' "$v"
}
kf_ssid() {   # a name with nothing but plain characters as itself; else its bytes
  local s=$1
  if [[ $s =~ ^[A-Za-z0-9\ _.@+-]+$ ]] && [[ $s != ' '* ]] && [[ $s != *' ' ]]; then printf '%s' "$s"; return; fi
  printf '%s' "$s" | od -An -tu1 -v | tr -s ' \n' ' ' | sed 's/^ //; s/ $//; s/ /;/g; s/$/;/'
}
wifi_connect() {   # ssid psk security hidden → 0 connected, 1 refused (the password), 2 other
  local ssid=$1 psk=$2 sec=$3 hidden=$4 uuid name file mgmt=""
  if [[ $sec == *802.1X* ]]; then return 3; fi
  if [ -n "$psk" ]; then
    if [[ $sec == *WPA3* ]] && [[ $sec != *WPA2* ]] && [[ $sec != *WPA1* ]]; then mgmt=sae
    elif [[ $sec == *WEP* ]]; then mgmt=wep
    else mgmt=wpa-psk; fi
  fi
  uuid=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || od -An -tx1 -N16 /dev/urandom | tr -d ' \n' | sed 's/^\(.\{8\}\)\(.\{4\}\)\(.\{4\}\)\(.\{4\}\)/\1-\2-\3-\4-/')
  name=$(printf '%s' "$ssid" | tr -c 'A-Za-z0-9_.-' '_' | cut -c1-40)
  file=$NMDIR/${name:-wifi}-${uuid:0:8}.nmconnection
  install -d -m 700 "$NMDIR"
  (
    umask 077
    {
      printf '[connection]\nid=%s\nuuid=%s\ntype=wifi\nautoconnect=true\n\n' "$(kf_escape "$ssid")" "$uuid"
      printf '[wifi]\nmode=infrastructure\nssid=%s\n' "$(kf_ssid "$ssid")"
      [ "$hidden" = 1 ] && printf 'hidden=true\n'
      case $mgmt in
        wpa-psk | sae) printf '\n[wifi-security]\nkey-mgmt=%s\npsk=%s\n' "$mgmt" "$(kf_escape "$psk")" ;;
        wep) printf '\n[wifi-security]\nkey-mgmt=none\nwep-key-type=2\nwep-key0=%s\n' "$(kf_escape "$psk")" ;;
      esac
      printf '\n[ipv4]\nmethod=auto\n\n[ipv6]\nmethod=auto\n'
    } > "$file.tmp"
  )
  chmod 600 "$file.tmp" && mv -f "$file.tmp" "$file"
  nmcli connection load "$file" >/dev/null 2>&1 || nmcli connection reload >/dev/null 2>&1
  if nmcli --wait 45 connection up uuid "$uuid" >/dev/null 2>"$RUN/nmcli.err"; then
    wifi_file=$file   # (the installer gives the new system this same file)
    return 0
  fi
  say_log "the network '$ssid' did not come up: $(head -c 300 "$RUN/nmcli.err")"
  # A profile that did not work does not stay (nor reach the owner's system).
  nmcli connection delete uuid "$uuid" >/dev/null 2>&1
  rm -f "$file"
  if [ -n "$psk" ] && grep -qiE 'secrets were required|password|802-11-wireless-security|psk|auth' "$RUN/nmcli.err"; then return 1; fi
  [ -n "$psk" ] && return 1
  return 2
}

# What NetworkManager has: a device that works, Wi-Fi, its radio. A
# connection that is not Wi-Fi is a cable (a phone's USB tethering is one
# too): it has no name to say — the screen says "by cable".
wifi_dev=0; connected_ssid=""; connected=0; wired=0; radio=on
read_devices() {
  local line t st con
  wifi_dev=0; connected=0; wired=0; connected_ssid=""
  while IFS= read -r line; do
    t=${line%%:*}; line=${line#*:}; st=${line%%:*}; con=${line#*:}
    case $t in
      wifi) wifi_dev=1
            case $st in connected | 'connected '*) connected=1; connected_ssid=$con ;; esac ;;
      loopback | bridge | tun | wireguard | dummy | wifi-p2p) ;;
      *) case $st in connected | 'connected '*) connected=1; wired=1 ;; esac ;;
    esac
  done < <(nmcli -t -f TYPE,STATE,CONNECTION device 2>/dev/null)
  read_radio
}
read_radio() {
  local line
  radio=on
  line=$(nmcli -t -f WIFI-HW,WIFI radio 2>/dev/null) || line=""
  case $line in
    disabled:* | missing:*) radio=hard ;;
    *:disabled) radio=soft ;;
  esac
}
# THE WI-FI LIST. A radio switched off finds nothing, and a radio just turned
# back on finds nothing for a moment: neither empties the list the screen
# shows (a scan then once left "No Wi-Fi found" on a machine that has it,
# checks.setup-vm-wifi). Just after the radio is back, the list is asked for
# every RESCAN_EVERY seconds until networks are found or RESCAN_GRACE is up.
scan_at=0; rescan_until=0
scan() {
  scan_at=$(now)
  read_radio
  [ "$radio" = on ] || return 0
  # in-use:ssid:signal:security, as the screen lists them (strongest first,
  # one line a network; nmcli escapes a ':' in a name as '\:').
  nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list --rescan auto 2>/dev/null \
    | awk -F'\n' 'length($0) > 0' > "$RUN/wifi.tmp"
  if [ ! -s "$RUN/wifi.tmp" ] && [ "$(now)" -lt "$rescan_until" ]; then rm -f "$RUN/wifi.tmp"; return 0; fi
  mv -f "$RUN/wifi.tmp" "$RUN/wifi"
  [ ! -s "$RUN/wifi" ] || rescan_until=0
}
radio_on() {   # the radio was switched off in software: on again, and a scan at once
  say_log "the Wi-Fi radio was off: turned back on, and its networks asked for"
  nmcli radio wifi on >/dev/null 2>&1
  radio=on
  nmcli device wifi rescan >/dev/null 2>&1   # (refused while the card wakes: the list below asks again)
  rescan_until=$(( $(now) + RESCAN_GRACE )); scan_at=0
}
