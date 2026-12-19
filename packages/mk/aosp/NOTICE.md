# Fixed Android header snapshot

`c2/`, `deps/` and `inc/` contain the minimal header subset used to cross-compile the
Codec2, minigbm and Waydroid HWC components on the Linux build host. They are
fixed copies of Android Open Source Project headers (Android 16, plus Android 14
libhidl and Waydroid interface declarations). Upstream AOSP files are licensed
under the Apache License, Version 2.0:
https://www.apache.org/licenses/LICENSE-2.0

The neighboring `../include/` tree contains the small handwritten compatibility
declarations needed for these standalone components. `../headers.py` stages both
trees into the isolated build SDK under `packages/build/android/sdk/`.
