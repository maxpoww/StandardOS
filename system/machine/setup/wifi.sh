# setup/wifi.sh — A WI-FI NETWORK THE PERSON CHOSE, shared by the screen
# (run.sh) and the installer's Wi-Fi step (Installer/preinstall/mockup/
# install-cli): one code, sourced. Needs NMDIR, RUN and say_log.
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
