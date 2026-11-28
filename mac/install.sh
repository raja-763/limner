#!/bin/bash
# Builds EazyDesc, copies it to your Applications folder and opens it.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh
destination="${DESTINATION:-/Applications}"
pkill -x EazyDesc 2>/dev/null || true
rm -rf "$destination/EazyDesc.app"
ditto "${OUTPUT:-dist}/EazyDesc.app" "$destination/EazyDesc.app"
xattr -cr "$destination/EazyDesc.app"
open "$destination/EazyDesc.app"
echo "EazyDesc is installed and running. Look for it in the menu bar."
