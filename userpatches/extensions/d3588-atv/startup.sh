# Sourced by atv after selecting the Panthor render node.
gpu_configured() {
  local work=$1 node=$2
  grep -Fqx "drm_device = $node" "$work/waydroid.cfg" &&
    grep -Fqx "gralloc.gbm.device=$node" "$work/waydroid_base.prop" &&
    grep -Fq "lxc.mount.entry = $node ${node#/} " "$work/lxc/waydroid/config_nodes"
}

configure_gpu() {
  local work=$1 node=/dev/dri/$2 cfg=$1/waydroid.cfg
  [[ $2 =~ ^renderD[0-9]+$ ]] || return 1
  gpu_configured "$work" "$node" && return 0
  # Waydroid caches both the LXC mount and the Android GBM property at init.
  grep -qxF '[waydroid]' "$cfg" || return 1
  sed -i -e '/^\[waydroid\]$/,/^\[/ { /^[[:space:]]*drm_device[[:space:]]*[:=]/d; }' \
    -e "/^\\[waydroid\\]$/a drm_device = $node" "$cfg" || return 1
  waydroid upgrade -o || return 1
  gpu_configured "$work" "$node"
}

mpp_configured() {
  local cfg=$1/lxc/waydroid/config
  grep -Fqx 'lxc.mount.entry = /dev/mpp_service dev/mpp_service none bind,create=file,optional 0 0' "$cfg" ||
    grep -Fqx 'lxc.mount.entry = /dev/mpp_service dev/mpp_service none bind,create=file 0 0' "$cfg"
}

configure_mpp() {
  local work=$1 cfg=$1/lxc/waydroid/config
  [[ -f $cfg ]] || return 1
  mpp_configured "$work" && return 0
  printf '%s\n' 'lxc.mount.entry = /dev/mpp_service dev/mpp_service none bind,create=file,optional 0 0' >> "$cfg"
  mpp_configured "$work"
}

wait_for_android() {
  local deadline=$((SECONDS + 300)) query_timeout
  while (( (query_timeout = deadline - SECONDS) > 0 )); do
    # android() normally allows five seconds, clipped to the remaining budget.
    if (( query_timeout > 5 )); then query_timeout=5; fi
    if [[ $(android getprop sys.boot_completed 2>/dev/null || :) == 1 ]]; then
      (( SECONDS < deadline ))
      return
    fi
    (( SECONDS < deadline )) || break
    sleep 1
  done
  return 1
}
