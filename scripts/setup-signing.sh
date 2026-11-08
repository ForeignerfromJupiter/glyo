#!/bin/sh
# Writes Config/Signing.xcconfig from the "Apple Development" certificate in your keychain.
# Usage: scripts/setup-signing.sh [TEAM_ID]
set -eu
cd "$(dirname "$0")/.."
TEAM_ID="${1:-}"
if [ -z "$TEAM_ID" ]; then
  TEAM_ID=$(security find-certificate -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null \
    | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1)
fi
if [ -z "$TEAM_ID" ]; then
  echo "No Apple Development certificate found. Pass your Team ID: scripts/setup-signing.sh ABCDE12345" >&2
  exit 1
fi
sed "s/__TEAM_ID__/$TEAM_ID/" Config/Signing.xcconfig.tpl > Config/Signing.xcconfig
echo "Config/Signing.xcconfig written for team $TEAM_ID"
