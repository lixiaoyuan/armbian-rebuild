#!/system/bin/sh
# Run inside the Waydroid container as root after copying probe.jar and a clip
# to /data/local/tmp. Usage: sh run-probe.sh CLIP [CODEC_NAME]
set -eu
clip=${1:?clip path}; shift
zygote=$(ps -A -o PID,NAME | awk '$2=="zygote64"{print $1;exit}')
[ -n "$zygote" ] || { echo 'zygote64 not found' >&2; exit 1; }
for kv in $(tr '\0' '\n' <"/proc/$zygote/environ" | grep -E '^(BOOTCLASSPATH|DEX2OATBOOTCLASSPATH|ANDROID_ROOT|ANDROID_DATA|ANDROID_ART_ROOT|ANDROID_I18N_ROOT|ANDROID_TZDATA_ROOT)='); do
  export "$kv"
done
export CLASSPATH=/data/local/tmp/probe.jar
exec app_process /system/bin Probe "$clip" "$@"
