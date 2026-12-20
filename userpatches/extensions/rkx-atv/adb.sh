# Sourced by atv. Only forward to an authenticated Android instance.
adb_lan_ip() {
  local octet='(0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])'
  [[ $1 =~ ^$octet\.$octet\.$octet\.$octet$ && $1 =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.) ]]
}

adb_guest_ip() {
  local ip
  ip=$(android ip -4 -o addr show eth0 | awk '$3 == "inet" {split($4,a,"/"); print a[1]}') || return 1
  adb_lan_ip "$ip" || return 1
  echo "$ip"
}

adb_prepare() {
  local port
  [[ $(android getprop sys.boot_completed) == 1 && $(android getprop ro.adb.secure) == 1 ]] || return 1
  # TvUsbDebuggingActivity dismisses the RSA prompt on USB disconnect without this property.
  port=$(android getprop service.adb.tcp.port) || return 1
  case $port in
    ''|0) android setprop service.adb.tcp.port 5555 || return 1 ;;
    5555) ;;
    *) echo "Conflicting Android ADB port: $port" >&2; return 1 ;;
  esac
  if [[ $(android settings get global adb_enabled) != 1 ]]; then
    android settings put global adb_enabled 1 || return 1
  fi
  [[ $(android getprop service.adb.tcp.port) == 5555 && $(android settings get global adb_enabled) == 1 ]]
}

adb_forward() {
  local guest
  guest=$(adb_guest_ip) || { echo 'No Waydroid IPv4 address' >&2; return 1; }
  adb_prepare || { echo 'Check Android boot, secure ADB and port settings' >&2; return 1; }
  exec /usr/bin/socat TCP4-LISTEN:5555,bind=0.0.0.0,reuseaddr,fork "TCP4:$guest:5555"
}
