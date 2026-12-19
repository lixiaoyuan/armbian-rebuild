#!/usr/bin/env bash
# Shared by the read-only board preflight and the GPU workload test.
vendor_kernel(){ [[ $1 =~ ^6\.1\.[0-9]+-vendor-rk35xx$ ]]; }

video_medium_ok(){
    [[ $1 == --isolated-lab && $2 == SD ]] ||
        [[ $1 == --temporary-emmc && $2 == MMC && $3 == tmpfs ]]
}

panthor_bound(){
    local node
    for node in /sys/class/drm/renderD*; do
        if [[ $(readlink -f "$node/device/driver") == */panthor && -c /dev/dri/${node##*/} ]]; then
            echo "Panthor: /dev/dri/${node##*/}"
            return 0
        fi
    done
    echo 'Missing Panthor render node' >&2
    return 1
}

renderer_ok(){
    awk '/OpenGL ES profile renderer:/ {
        if ($0 !~ /Mali-G610.*Panfrost/ || tolower($0) ~ /llvmpipe|softpipe|swrast/) bad=1
        found=1
    } END { exit (!found || bad) }'
}

# vulkaninfo can also enumerate a software ICD. Match both fields on one GPU.
panvk_ok(){
    awk '/^GPU[0-9]+:/ { mali=panvk=0 }
         /deviceName[[:space:]]*=/ { mali=($0 ~ /Mali-G610/) }
         /driverName[[:space:]]*=/ { panvk=($0 ~ /=[[:space:]]*panvk[[:space:]]*$/) }
         mali && panvk { found=1 }
         END { exit !found }'
}

# The BSP has two GPU nodes at one address. Only the CSF node may run.
gpu_tree_ok(){
    local gpu=$1/gpu-panthor@fb000000
    grep -azFxq disabled "$1/gpu@fb000000/status" &&
        grep -azFxq okay "$gpu/status" &&
        grep -azFxq arm,mali-valhall-csf "$gpu/compatible" &&
        [[ -s $gpu/mali-supply ]]
}
