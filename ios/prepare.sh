#!/bin/sh
# Links the native addons, packs the worklet and generates the Xcode project.
set -e
cd "$(dirname "$0")"
ROOT=..
"$ROOT/node_modules/.bin/bare-link" --preset ios --out app/addons worklet.js
"$ROOT/node_modules/.bin/bare-pack" --preset ios --linked --base "$ROOT" --out app/app.bundle worklet.js
{
  echo "targets:"
  echo "  DisasterBoard:"
  echo "    dependencies:"
  for f in app/addons/*.xcframework; do echo "      - framework: $(basename "$f")"; done
} > app/addons/addons.yml
xcodegen generate
