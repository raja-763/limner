#!/bin/bash
# Builds Limner, copies it to your Applications folder and opens it.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
destination="${DESTINATION:-/Applications}"
pkill -x Limner 2>/dev/null || true
rm -rf "$destination/Limner.app"
ditto "${OUTPUT:-dist}/Limner.app" "$destination/Limner.app"
xattr -cr "$destination/Limner.app"
open "$destination/Limner.app"
echo "Limner is installed and running. Look for it in the menu bar."
