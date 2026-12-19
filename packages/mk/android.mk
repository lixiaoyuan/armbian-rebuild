# Run from packages/. See ANDROID.md for the VM configuration.
MPP_SRC ?= $(CURDIR)/downloads/mpp
MINIGBM_SRC ?= $(ANDROID_TOP)/external/minigbm
WAYDROID_HWC_SRC ?= $(ANDROID_TOP)/hardware/waydroid
export ANDROID_NDK_HOME MPP_SRC ANDROID_TOP ANDROID_LUNCH ANDROID_BUILD_SCRIPT
export MINIGBM_SRC WAYDROID_HWC_SRC JOBS
export C2_CXX C2_FLAGS

.PHONY: android download-android doctor-android mpp c2-rkmpp minigbm waydroid-hwc
download: download-android
mpp: download-android
android: c2-rkmpp minigbm waydroid-hwc
c2-rkmpp: mpp

download-android doctor-android mpp c2-rkmpp minigbm waydroid-hwc:
	$(PYTHON) mk/android.py $@
