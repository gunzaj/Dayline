#!/usr/bin/env bash
# Behavioural checks plus a release build of both targets.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> swift build"
FLAGS=(-Xswiftc -warnings-as-errors -Xswiftc -strict-concurrency=complete)
swift build "${FLAGS[@]}"

echo "==> swift run dayline-checks"
swift run dayline-checks "${FLAGS[@]}"

echo "==> release build"
swift build -c release "${FLAGS[@]}"

echo "==> all checks passed"
