#!/usr/bin/env bash
# Builds the desk display's firmware and flashes it over USB.
#
#   ./scripts/flash-device.sh            build and flash
#   ./scripts/flash-device.sh --build    build only
#
# For a Waveshare ESP32-S3-Touch-AMOLED-1.75C plugged into this Mac with a
# USB-C data cable. The first run downloads the ESP32 toolchain (about 1 GB)
# into ~/.platformio and takes several minutes; later runs take under one.
# PlatformIO itself lives in firmware/.venv, so nothing is installed globally.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIRMWARE="$ROOT/firmware"
VENV="$FIRMWARE/.venv"
PIO_MIN="6.1.18"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not found. Install the Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

if [ ! -x "$VENV/bin/pio" ]; then
  echo "==> installing PlatformIO into firmware/.venv"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet --upgrade pip
  "$VENV/bin/pip" install --quiet "platformio>=$PIO_MIN"
fi

cd "$FIRMWARE"
if [ "${1:-}" = "--build" ]; then
  "$VENV/bin/pio" run
  echo "==> built firmware/.pio/build/display/firmware.factory.bin"
  exit 0
fi

echo "==> building and flashing"
if ! "$VENV/bin/pio" run --target upload; then
  cat >&2 <<'HELP'

Flashing failed. The usual causes:
  - The cable only charges. Use one that carries data.
  - The board did not enter its bootloader. Hold the BOOT button, press and
    release RESET (or unplug and replug while holding BOOT), release BOOT,
    then run this again.
HELP
  exit 1
fi

echo "==> done. The display restarts and shows \"Waiting for Mac\"."
echo "    Now switch it on in Dayline: Settings > Desk Display."
