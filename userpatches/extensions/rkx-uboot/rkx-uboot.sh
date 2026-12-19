#!/usr/bin/env bash
# Override the Orange Pi board hook with the same name, retaining the family vendor source.
function post_family_config__orangepi5plus_use_mainline_uboot() {
	[[ $BRANCH == vendor && $BOOTSOURCE == https://github.com/radxa/u-boot.git && $BOOTBRANCH == branch:next-dev-v2024.10 ]] ||
		exit_with_error 'Expected Radxa vendor U-Boot' "$BRANCH $BOOTSOURCE $BOOTBRANCH"
	declare -g BOOTDIR='u-boot-rockchip64'
}

function post_config_uboot_target__configure_vendor_uboot_loader() {
	[[ -f .config ]] || exit_with_error 'U-Boot .config not found' "$PWD"
	grep -Eq '^VERSION[[:space:]]*=[[:space:]]*2017$' Makefile && grep -Eq '^PATCHLEVEL[[:space:]]*=[[:space:]]*09$' Makefile ||
		exit_with_error 'Expected U-Boot 2017.09' "$PWD"
	local setting key
	local -a settings=(
		'DEFAULT_DEVICE_TREE="rk3588-evb"' SARADC_ROCKCHIP_V2=y DM_KEY=y ADC_KEY=y
		USB_GADGET=y USB_GADGET_DOWNLOAD=y USB_DWC3=y USB_DWC3_GADGET=y USB_DWC3_GENERIC=y
		'USB_GADGET_MANUFACTURER="Rockchip"' USB_GADGET_VENDOR_NUM=0x2207 USB_GADGET_PRODUCT_NUM=0x350a CMD_ROCKUSB=y
	)
	for setting in SARADC_ROCKCHIP=n "${settings[@]}"; do
		key=CONFIG_${setting%%=*}
		sed -i -E "/^(${key}=|# ${key} is not set\$)/d" .config
		if [[ $setting == *=n ]]; then printf '# %s is not set\n' "$key"; else printf 'CONFIG_%s\n' "$setting"; fi >> .config
	done
	make olddefconfig || exit_with_error 'Failed to resolve U-Boot configuration'
	if grep -Eq '^CONFIG_SARADC_ROCKCHIP=[ym]$' .config; then exit_with_error 'Unexpected SARADC v1'; fi
	for setting in "${settings[@]}"; do
		grep -Fxq "CONFIG_$setting" .config || exit_with_error 'U-Boot option lost after olddefconfig' "$setting"
	done
}
