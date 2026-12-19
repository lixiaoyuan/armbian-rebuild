#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
t=$(mktemp -d)
trap 'rm -rf -- "$t"' EXIT
printf apk > "$t/aerial-standard.apk"
printf apk > "$t/dangbei.apk"
android() {
    echo "$*" >> "$t/log"
    case "$*" in
        'getprop sys.boot_completed') echo 1 ;;
        'pm install -r --user 0 -S 3') [[ $(cat) == apk ]] || return 1; echo Success ;;
        'pm path --user 0 '*) [[ $5 != "${missing:-}" ]] || return 1; echo package:/data/app/base.apk ;;
        'cmd package set-home-activity --user 0 app.orchard.tv') echo Success ;;
        'cmd package resolve-activity --brief --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME') echo "${home:-app.orchard.tv}/.MainActivity" ;;
        'pm disable --user 0 com.android.tv.settings/.accessories.AddAccessoryActivity') echo "Component $5 new state: disabled" ;;
        'pm disable-user --user 0 com.android.vending') echo 'Package com.android.vending new state: disabled-user' ;;
        'am start --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME') : ;;
        *) echo "Unexpected Android call: $*" >&2; return 1 ;;
    esac
}
run_apps() ( source userpatches/extensions/rkx-atv/apps.sh "$t" )
run_apps
[[ $(grep -c '^pm install ' "$t/log") == 2 ]]
grep -Fxq 'pm disable --user 0 com.android.tv.settings/.accessories.AddAccessoryActivity' "$t/log"
grep -Fxq 'pm disable-user --user 0 com.android.vending' "$t/log"
rm "$t"/*.apk
: > "$t/log"
run_apps
! grep -q '^pm install ' "$t/log" || exit 1
: > "$t/log"
missing=com.dangbeimarket
set +e
run_apps
rc=$?
set -e
[[ $rc != 0 ]]
if grep -Eq '^pm (install|disable)|set-home-activity' "$t/log"; then exit 1; fi
unset missing
home=other.launcher
set +e
run_apps
rc=$?
set -e
[[ $rc != 0 ]]
! grep -q '^pm disable' "$t/log" || exit 1
echo 'ATV apps tests passed'
