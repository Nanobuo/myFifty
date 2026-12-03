#!/usr/bin/env bash
# Genera ios/Config/Supabase.xcconfig con URL/chiave Supabase e versione dell'app.
# Fonti (in ordine): variabili d'ambiente SUPABASE_URL / SUPABASE_ANON_KEY (secret della CI),
# ../supabase.properties. La versione è appVersion di ../gradle.properties (condivisa con Android).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=..

prop() { # prop <file> <chiave>
  [ -f "$1" ] || return 0
  grep -E "^$2=" "$1" | head -1 | cut -d= -f2- | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^"//' -e 's/"$//'
}

URL="${SUPABASE_URL:-$(prop $ROOT/supabase.properties supabase.url)}"
KEY="${SUPABASE_ANON_KEY:-$(prop $ROOT/supabase.properties supabase.anonKey)}"
VERSION="${VERSION_NAME:-$(prop $ROOT/gradle.properties appVersion)}"
BUILD="${BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"
REPO="${GITHUB_REPOSITORY:-Nanobuo/myFifty}"

# solo l'host: "https://abc.supabase.co/rest/v1/" -> "abc.supabase.co"
HOST="$(printf '%s' "$URL" | sed -E 's#^[a-zA-Z]+://##; s#[/?].*$##')"

case "$KEY" in sb_secret_*) echo "Errore: è una chiave segreta, usa la chiave anon/publishable" >&2; exit 1;; esac
PAYLOAD="$(printf '%s' "$KEY" | cut -d. -f2 | tr '_-' '/+')"
if [ -n "$PAYLOAD" ] && printf '%s==' "$PAYLOAD" | base64 -d 2>/dev/null | grep -q service_role; then
  echo "Errore: è la chiave service_role, usa la chiave anon/publishable" >&2; exit 1
fi
if [ -z "$HOST" ] || [ -z "$KEY" ]; then
  echo "Attenzione: dati Supabase mancanti (SUPABASE_URL/SUPABASE_ANON_KEY o supabase.properties)" >&2
fi

cat > Config/Supabase.xcconfig <<CFG
// Generato da scripts/gen-config.sh — non modificare, non versionare.
SUPABASE_HOST = $HOST
SUPABASE_ANON_KEY = $KEY
APP_VERSION = ${VERSION:-1.0.0}
BUILD_NUMBER = $BUILD
UPDATE_REPO = $REPO
INVITE_HOST = $(printf '%s' "${REPO%%/*}" | tr '[:upper:]' '[:lower:]').github.io
INVITE_PATH = /${REPO#*/}/invito
CFG
echo "Config/Supabase.xcconfig: host=${HOST:-<vuoto>} versione=${VERSION:-1.0.0} build=$BUILD"
