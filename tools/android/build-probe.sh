#!/bin/bash
# Build the Android MediaCodec probe without an Android SDK.
# Needs Java 8+ runtime, Eclipse ECJ and Android dx (Debian/Ubuntu packages:
# libecj-java, dalvik-exchange). Run on any Linux host; output is a dex jar.
set -euo pipefail
cd "$(dirname "$0")"
out=${1:-build}
ECJ=${ECJ:-/usr/share/java/ecj.jar}
DX=${DX:-/usr/share/java/com.android.dx.jar}
[[ -s $ECJ && -s $DX ]] || { echo 'Set ECJ and DX to ecj.jar and dx jar paths' >&2; exit 2; }
mkdir -p "$out"
java -cp "$ECJ" org.eclipse.jdt.internal.compiler.batch.Main \
  -source 8 -target 8 -nowarn -d "$out" Probe.java
java -cp "$DX" com.android.dx.command.Main --dex --output="$out/classes.dex" "$out"
python3 -I - "$out" <<'PY'
import sys, zipfile
from pathlib import Path
out = Path(sys.argv[1])
with zipfile.ZipFile(out / 'probe.jar', 'w') as z:
    z.write(out / 'classes.dex', 'classes.dex')
PY
echo "Built $out/probe.jar"
