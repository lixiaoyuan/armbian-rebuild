#!/bin/sh
set -eu
# /dev/rtc0 can belong to another clock. Check the device and its actual driver.
device=/sys/bus/i2c/devices/6-0051
driver=/sys/bus/i2c/drivers/rtc-hym8563
if ! grep -azqx 'haoyu,hym8563' "$device/of_node/compatible"; then
    echo 'Expected haoyu,hym8563 at I2C 6-0051' >&2
    exit 1
fi
if [ ! -d "$driver" ]; then modprobe rtc-hym8563; fi
if [ ! -L "$device/driver" ]; then
    echo 'Binding HYM8563 at 6-0051' >&2
    echo 6-0051 > "$driver/bind"
fi
if [ "$(readlink -f "$device/driver")" != "$(readlink -f "$driver")" ]; then
    echo 'HYM8563 is not bound to rtc-hym8563 at 6-0051' >&2
    exit 1
fi
