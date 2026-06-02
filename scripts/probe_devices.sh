#!/usr/bin/env zsh
set -u

devices=(192.168.96.169 192.168.96.113 192.168.96.101)
rx=192.168.96.101
aes_key='55688788177044826586258753455688'
default_ssn='actionssecurity'

encrypt() {
  local value="$1"
  local key_hex
  key_hex="$(/bin/echo -n "$aes_key" | /usr/bin/xxd -p -c 256)"
  /bin/echo -n "$value" | /usr/bin/openssl enc -aes-256-ecb -K "$key_hex" -nosalt -base64
}

decrypt() {
  local value="$1"
  local key_hex
  key_hex="$(/bin/echo -n "$aes_key" | /usr/bin/xxd -p -c 256)"
  /bin/echo "$value" | /usr/bin/openssl enc -d -aes-256-ecb -K "$key_hex" -nosalt -base64 2>/dev/null
}

probe_ports() {
  local ports=(22 23 80 81 443 554 8000 8080 8899 9999)
  for host in "${devices[@]}"; do
    print "== $host ports"
    for port in "${ports[@]}"; do
      nc -vz -G 1 "$host" "$port" 2>&1
    done
    print
  done
}

rx_query() {
  local type="$1"
  local encrypted_type encrypted_ssn body
  encrypted_type="$(encrypt "$type")"
  encrypted_ssn="$(encrypt "$default_ssn")"
  body="$(/usr/bin/curl -sS --connect-timeout 3 --max-time 8 \
    --data-urlencode "type=$encrypted_type" \
    --data-urlencode "ssn=$encrypted_ssn" \
    "http://$rx/cgi-bin/wifi_info_GET.cgi")"

  print "== receiver $type"
  decrypt "$body" || print "$body"
  print
}

rx_query_value() {
  local type="$1"
  local encrypted_type encrypted_ssn body
  encrypted_type="$(encrypt "$type")"
  encrypted_ssn="$(encrypt "$default_ssn")"
  body="$(/usr/bin/curl -sS --connect-timeout 2 --max-time 5 \
    --data-urlencode "type=$encrypted_type" \
    --data-urlencode "ssn=$encrypted_ssn" \
    "http://$rx/cgi-bin/wifi_info_GET.cgi")"

  decrypt "$body" 2>/dev/null || print -n "$body"
}

rx_conference_post() {
  local json="$1"
  local body
  body="$(/usr/bin/curl -sS --connect-timeout 3 --max-time 8 \
    -H 'Content-Type: application/json;charset=utf-8' \
    -d "$json" \
    "http://$rx/cgi-bin/conference_control.cgi")"

  decrypt "$body" 2>/dev/null || print "$body"
}

rx_conference_query() {
  local encrypted_type encrypted_ssn json
  encrypted_type="$(encrypt "query_tcp_connections")"
  encrypted_ssn="$(encrypt "$default_ssn")"
  json='{"type":"'"$encrypted_type"'","ssn":"'"$encrypted_ssn"'"}'

  print "== receiver conference query_tcp_connections"
  rx_conference_post "$json"
  print
}

rx_conference_assign_host() {
  local target="${1:-}"
  local encrypted_type encrypted_ssn json
  if [[ -z "$target" ]]; then
    print "usage: $0 conference assign-host <ip-or-multicast>" >&2
    exit 2
  fi

  encrypted_type="$(encrypt "control")"
  encrypted_ssn="$(encrypt "$default_ssn")"
  json='{"type":"'"$encrypted_type"'","control":"control_assign_host","ip_address":"'"$target"'","ssn":"'"$encrypted_ssn"'"}'

  print "== receiver conference control_assign_host $target"
  rx_conference_post "$json"
  print
}

rx_watch() {
  local interval="${1:-1}"
  local iterations="${2:-0}"
  local count=0
  local ts fixed paired resolution hid pairing

  print "# timestamp | fixedHost | resolution | hid | pairedTxList | pairingInfo"
  while true; do
    ts="$(/bin/date '+%Y-%m-%dT%H:%M:%S%z')"
    fixed="$(rx_query_value get_fixedHost | /usr/bin/tr '\t\r\n' '   ')"
    resolution="$(rx_query_value get_currentResolution | /usr/bin/tr '\t\r\n' '   ')"
    hid="$(rx_query_value get_hid_status | /usr/bin/tr '\t\r\n' '   ')"
    paired="$(rx_query_value get_paired_tx_list | /usr/bin/tr '\t\r\n' '   ')"
    pairing="$(rx_query_value get_pairing_info | /usr/bin/tr '\t\r\n' '   ')"
    print "$ts | $fixed | $resolution | $hid | $paired | $pairing"

    count=$((count + 1))
    if (( iterations > 0 && count >= iterations )); then
      break
    fi
    /bin/sleep "$interval"
  done
}

rx_watch_control() {
  local interval="${1:-1}"
  local iterations="${2:-0}"
  local count=0
  local ts fixed paired versions connections

  print "# timestamp | fixedHost | pairedTxList | allTxVersions | tcpConnections"
  while true; do
    ts="$(/bin/date '+%Y-%m-%dT%H:%M:%S%z')"
    fixed="$(rx_query_value get_fixedHost | /usr/bin/tr '\t\r\n' '   ')"
    paired="$(rx_query_value get_paired_tx_list | /usr/bin/tr '\t\r\n' '   ')"
    versions="$(rx_query_value get_all_tx_server_ver | /usr/bin/tr '\t\r\n' '   ')"
    connections="$(rx_query_value query_tcp_connections | /usr/bin/tr '\t\r\n' '   ' | /usr/bin/sed 's/  */ /g')"
    print "$ts | $fixed | $paired | $versions | $connections"

    count=$((count + 1))
    if (( iterations > 0 && count >= iterations )); then
      break
    fi
    /bin/sleep "$interval"
  done
}

rx_set_fixed_host() {
  local mode="${1:-}"
  local value uuid type

  case "$mode" in
    dynamic)
      value="N/A"
      uuid=""
      type=$'set_fixedHost\t0\tN/A\t'
      ;;
    ip)
      value="${2:-}"
      if [[ -z "$value" ]]; then
        print "usage: $0 fixed-host ip <address>" >&2
        exit 2
      fi
      uuid=""
      type="set_fixedHost"$'\t'"1"$'\t'"$value"$'\t'"$uuid"
      ;;
    *)
      print "usage: $0 fixed-host dynamic | fixed-host ip <address>" >&2
      exit 2
      ;;
  esac

  rx_query "$type"
  rx_query "get_fixedHost"
}

fetch_bundles() {
  /bin/mkdir -p discovery/raw/192.168.96.169 discovery/raw/192.168.96.113 discovery/raw/192.168.96.101
  for host in 192.168.96.169 192.168.96.113; do
    /usr/bin/curl -sS --connect-timeout 3 --max-time 8 -o "discovery/raw/$host/index.html" "http://$host/"
    /usr/bin/curl -sS --connect-timeout 3 --max-time 8 -o "discovery/raw/$host/build.js" "http://$host/js/build.js"
  done
  /usr/bin/curl -sS --connect-timeout 3 --max-time 8 -o "discovery/raw/$rx/index.html" "http://$rx/"
  /usr/bin/curl -sS --connect-timeout 3 --max-time 8 -o "discovery/raw/$rx/customize.js" "http://$rx/customize.js"
  /usr/bin/curl -sS --connect-timeout 3 --max-time 8 -o "discovery/raw/$rx/build-16b9b7eebc86a3582424.js" "http://$rx/build-16b9b7eebc86a3582424.js"
}

case "${1:-summary}" in
  ports)
    probe_ports
    ;;
  fetch)
    fetch_bundles
    ;;
  rx)
    shift
    if (( $# == 0 )); then
      set -- get_systemversion get_lan_ip get_lanMac get_pairing_info get_paired_tx_list
    fi
    for type in "$@"; do
      rx_query "$type"
    done
    ;;
  fixed-host)
    shift
    rx_set_fixed_host "$@"
    ;;
  conference)
    shift
    case "${1:-}" in
      query)
        rx_conference_query
        ;;
      assign-host)
        shift
        rx_conference_assign_host "$@"
        ;;
      *)
        print "usage: $0 conference query | conference assign-host <ip-or-multicast>" >&2
        exit 2
        ;;
    esac
    ;;
  watch-rx)
    shift
    rx_watch "$@"
    ;;
  watch-control)
    shift
    rx_watch_control "$@"
    ;;
  summary)
    probe_ports
    for type in get_systemversion get_lan_ip get_lanMac get_pairing_info get_paired_tx_list; do
      rx_query "$type"
    done
    ;;
  *)
    print "usage: $0 [summary|ports|fetch|rx [type...]|fixed-host dynamic|fixed-host ip <address>|conference query|conference assign-host <ip-or-multicast>|watch-rx [interval] [iterations]|watch-control [interval] [iterations]]" >&2
    exit 2
    ;;
esac
