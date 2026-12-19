# 由 atv apps 加载，复用宿主机的 android() 和 root 检查。
set -euo pipefail
fail() { echo "ATV apps: $*" >&2; exit 1; }
[[ $# -le 1 ]] || fail 'Usage: sudo atv apps [APK_DIR]'
dir=${1:-/usr/local/lib/d3588-atv/apks}
[[ -d $dir ]] || fail "Directory not found: $dir"
query_timeout=120
[[ $(android getprop sys.boot_completed) == 1 ]] || fail 'Run sudo atv start and wait for Android'

installed() {
  local paths
  paths=$(android pm path --user 0 "$1") && [[ $paths == package:* ]]
}

# 缺少本地文件时允许复用已安装的应用。先核对两份输入，再修改 Android。
launcher=app.orchard.tv
market=com.dangbeimarket
pairing=com.android.tv.settings/.accessories.AddAccessoryActivity
check_apk() {
  if [[ -e $1 ]]; then
    [[ -f $1 && -r $1 && -s $1 ]] || fail "Invalid APK: $1"
  else
    installed "$2" || fail "Missing APK: $1 ($2)"
  fi
}
install_apk() {
  local result size
  [[ -e $1 ]] || return 0
  size=$(stat -c %s -- "$1")
  echo "Installing $1"
  result=$(android pm install -r --user 0 -S "$size" < "$1") || fail "$1: $result"
  [[ $result == *Success* ]] && installed "$2" || fail "Expected $2 after installing $1: $result"
}
check_apk "$dir/aerial-standard.apk" "$launcher"
check_apk "$dir/dangbei.apk" "$market"
install_apk "$dir/aerial-standard.apk" "$launcher"
install_apk "$dir/dangbei.apk" "$market"

# 保留原桌面，确认 HOME 已切换后才处理配对界面及 Play 商店。
home_intent=(--user 0 -a android.intent.action.MAIN -c android.intent.category.HOME)
android cmd package set-home-activity --user 0 "$launcher"
resolved=$(android cmd package resolve-activity --brief "${home_intent[@]}")
[[ ${resolved##*$'\n'} == "$launcher/"* ]] || fail "Unexpected HOME: $resolved"
android am start "${home_intent[@]}"
result=$(android pm disable --user 0 "$pairing") || fail "$pairing: $result"
[[ $result == *'new state: disabled' ]] || fail "$pairing: $result"
if installed com.android.vending; then
  result=$(android pm disable-user --user 0 com.android.vending) || fail "Google Play: $result"
  [[ $result == *'new state: disabled-user' ]] || fail "Google Play: $result"
else
  echo 'Google Play not installed, skipping'
fi
echo 'ATV apps: Aerial HOME and Dangbei Market configured'
