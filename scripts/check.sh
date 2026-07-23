#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> DisplayTuneCoreChecks"
swift run DisplayTuneCoreChecks

echo "==> DisplayTuneICCChecks"
swift run DisplayTuneICCChecks

echo "==> Strict build"
swift build -Xswiftc -warnings-as-errors

echo "All checks passed."
