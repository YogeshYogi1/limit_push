#!/bin/sh
# Builds the web app into build/web. Takes the path it is served from.
set -e
cd "$(dirname "$0")/../.."
flutter build web --release --base-href "${1:-/}"
dart compile js -O2 --no-source-maps -o build/web/bike_worker.js \
  tool/web/bike_worker.dart
rm -f build/web/bike_worker.js.deps
