SHELL := /bin/bash

.PHONY: build install dmg test garmin device device-screens run clean

# Build dist/Dayline.app (ad-hoc signed).
build:
	./scripts/build.sh

# Build, copy to /Applications and launch.
install:
	./scripts/install.sh

# Build dist/Dayline-<version>-<arch>.dmg for dragging into Applications.
# Tests gate packaging: a DMG that has not passed the checks is not worth
# shipping.
dmg: test
	./scripts/make-dmg.sh

# Behavioural checks and a release build.
test:
	./scripts/test.sh

# One-time Garmin helper install (python-garminconnect, pinned).
garmin:
	./scripts/setup-garmin.sh

# Build the desk display's firmware and flash it over USB (see docs/DEVICE.md).
device:
	./scripts/flash-device.sh

# Render every screen of the display to firmware/sim/out, without the hardware.
device-screens:
	./firmware/sim/render.sh

# Run the built app from dist/ with a year of sample data.
run: build
	DAYLINE_DEMO=1 ./dist/Dayline.app/Contents/MacOS/Dayline

clean:
	swift package clean
	rm -rf dist
