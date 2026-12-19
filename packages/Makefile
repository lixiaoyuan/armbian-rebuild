.DEFAULT_GOAL := help
PYTHON ?= python3
JOBS ?= 4
-include config.local.mk
export WESTON_BUILDER
include mk/android.mk
include mk/linux.mk

.PHONY: help doctor all pack verify deploy release release-linux release-android clean distclean test
help:
	@echo "doctor | download | mpp | c2-rkmpp | minigbm | waydroid-hwc | weston-nv15"
	@echo "android | linux | all | pack | verify | deploy | release | release-linux | release-android"
	@echo "test | clean (keep downloads) | distclean (remove downloads too)"

doctor: doctor-linux doctor-android
all: linux android

# Separate targets also support moving a release between the VM and the checkout.
pack verify deploy:
	$(PYTHON) scripts/release.py $@ android linux

release: KINDS := android linux
release-linux: KINDS := linux
release-android: KINDS := android
release: all
release-linux: linux
release-android: android
release release-linux release-android:
	$(PYTHON) scripts/release.py pack $(KINDS)
	$(PYTHON) scripts/release.py deploy $(KINDS)

test:
	$(PYTHON) scripts/test_release.py
	$(PYTHON) scripts/test_android.py

clean:
	rm -rf -- build dist

distclean: clean
	rm -rf -- downloads
