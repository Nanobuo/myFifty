#!/usr/bin/env bash
# Avvia l'app nel simulatore in modalità demo e salva gli screenshot in ios/build/screenshots.
# uso: scripts/screenshots.sh <percorso di myFifty.app>
set -euo pipefail
APP="$1"
OUT="$(cd "$(dirname "$0")/.." && pwd)/build/screenshots"
mkdir -p "$OUT"
BUNDLE=com.nanobuo.myfifty

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devs = json.load(sys.stdin)["devices"]
cands = [(rt, d) for rt, l in devs.items() if "iOS" in rt for d in l if d["name"].startswith("iPhone") and "Pro Max" not in d["name"] and "Plus" not in d["name"]]
cands.sort(key=lambda x: x[0], reverse=True)
print(cands[0][1]["udid"])')
echo "Simulatore: $UDID"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

shot() {
  local name=$1; shift
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@" >/dev/null
  sleep 8
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null
  echo "  $name"
}

shot 0_avvio                                  # senza demo: login (verifica la configurazione Supabase)
shot 1_movimenti        -demo
shot 1_movimenti_scuro  -demo -demoDark
shot 2_statistiche      -demo -demoTab 1
shot 3_altro_scuro      -demo -demoDark -demoTab 2
shot 4_editor           -demo -demoEditor
shot 5_ricerca          -demo -demoSearch
shot 6_offline_scuro    -demo -demoDark -demoOffline
echo "Screenshot in $OUT"
