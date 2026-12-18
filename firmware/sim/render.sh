#!/usr/bin/env bash
# Renders every screen of the display to PNG, without the hardware.
#
#   firmware/sim/render.sh [output-folder]
#
# Needs a C/C++ compiler and Python 3 with Pillow. It uses the LVGL and
# ArduinoJson copies PlatformIO downloaded, so run `pio run` in firmware/
# once first.
set -euo pipefail

SIM="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIRMWARE="$(dirname "$SIM")"
OUT="${1:-$SIM/out}"
BUILD="$SIM/.build"
LVGL="$FIRMWARE/.pio/libdeps/display/lvgl"
JSON="$FIRMWARE/.pio/libdeps/display/ArduinoJson/src"

if [ ! -d "$LVGL" ] || [ ! -d "$JSON" ]; then
  echo "Libraries not found. Run 'pio run' in $FIRMWARE first." >&2
  exit 1
fi

mkdir -p "$BUILD/obj" "$OUT"
FLAGS=(-O1 -DLV_CONF_INCLUDE_SIMPLE -I"$FIRMWARE/include" -I"$LVGL" -I"$LVGL/src" -I"$JSON")

# LVGL is a few hundred C files; build it once.
if [ ! -f "$BUILD/liblvgl.a" ]; then
  echo "==> building LVGL (once)"
  index=0
  while IFS= read -r source; do
    index=$((index + 1))
    cc "${FLAGS[@]}" -w -c "$source" -o "$BUILD/obj/$index.o" &
    if [ $((index % 8)) -eq 0 ]; then wait; fi
  done < <(find "$LVGL/src" -name '*.c')
  wait
  ar rcs "$BUILD/liblvgl.a" "$BUILD"/obj/*.o
fi

echo "==> building the simulator"
c++ -std=c++17 "${FLAGS[@]}" -Wall "$SIM/main.cpp" "$FIRMWARE/src/ui.cpp" "$FIRMWARE/src/model.cpp" \
  "$BUILD/liblvgl.a" -lm -o "$BUILD/sim"

echo "==> rendering"
"$BUILD/sim" "$OUT"
python3 - "$OUT" <<'PY'
import glob, os, sys
from PIL import Image
for path in sorted(glob.glob(os.path.join(sys.argv[1], "*.ppm"))):
    Image.open(path).save(path[:-4] + ".png")
    os.remove(path)
PY
echo "==> $OUT"
