#!/usr/bin/env bash
# Prepara il progetto su un Mac: configurazione + MyFifty.xcodeproj (richiede `brew install xcodegen`).
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/gen-config.sh
xcodegen generate
echo "Fatto: apri ios/MyFifty.xcodeproj con Xcode."
