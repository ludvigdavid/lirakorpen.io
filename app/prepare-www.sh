#!/usr/bin/env bash
# Copies the live web app (../pages) into www/ for Capacitor. The page is already built in live mode.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf www && mkdir -p www
for f in index.html version.json privacy.html terms.html icon.svg favicon.svg icon-192.png icon-512.png apple-touch-icon.png badge-72.png leaflet.js leaflet.css manifest.webmanifest; do
  [ -f "../pages/$f" ] && cp "../pages/$f" www/
done
grep -q 'data-mode="live"' www/index.html || { echo "pages/index.html is not the live build"; exit 1; }
echo "www ready: $(ls www | wc -l) files"
