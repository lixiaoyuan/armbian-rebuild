#!/usr/bin/env bash
function image_specific_armbian_env_ready__rkx_rtc() {
	local units="$SDCARD/etc/systemd/system"
	install -Dm0755 "$EXTENSION_DIR/rtc-hym8563-rebind.sh" "$SDCARD/usr/local/sbin/rtc-hym8563-rebind"
	mkdir -p "$units/multi-user.target.wants"
	cat > "$units/rtc-hym8563-rebind.service" <<'EOF'
[Unit]
Description=Bind D-3588 HYM8563 RTC on I2C6
After=systemd-modules-load.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/rtc-hym8563-rebind

[Install]
WantedBy=multi-user.target
EOF
	ln -sf ../rtc-hym8563-rebind.service "$units/multi-user.target.wants/rtc-hym8563-rebind.service"
}
