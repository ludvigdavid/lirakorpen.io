#!/usr/bin/env bash
# Copies the live web app (../pages) into www/ for Capacitor. The page is already built in live mode.
# Libraries and fonts that the web version loads from CDNs are packed into the app instead.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf www && mkdir -p www/fonts
for f in index.html version.json privacy.html terms.html icon.svg favicon.svg icon-192.png icon-512.png apple-touch-icon.png badge-72.png maplibre-gl.js maplibre-gl.css manifest.webmanifest; do
  [ -f "../pages/$f" ] && cp "../pages/$f" www/
done
grep -q 'data-mode="live"' www/index.html || { echo "pages/index.html is not the live build"; exit 1; }
cp node_modules/@supabase/supabase-js/dist/umd/supabase.js www/supabase.js
cp node_modules/qrcode-generator/qrcode.js www/qrcode.js
: > www/fonts.css
for w in 400 500 600 700 800; do
  cp "node_modules/@fontsource/figtree/files/figtree-latin-$w-normal.woff2" www/fonts/
  echo "@font-face{font-family:Figtree;font-weight:$w;font-display:swap;src:url(fonts/figtree-latin-$w-normal.woff2) format('woff2')}" >> www/fonts.css
done
node - <<'JS'
const fs = require("fs"), p = "www/index.html"; let s = fs.readFileSync(p, "utf8");
for (const [re, to] of [
  [/https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js@[^"]+/, "supabase.js"],
  [/https:\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/qrcode-generator\/[^"]+/, "qrcode.js"],
  [/https:\/\/fonts\.googleapis\.com\/css2[^"]+/, "fonts.css"],
  [/<link rel="preconnect"[^>]*>\n?/, ""],
]) { if (!re.test(s)) { console.error("Not found in index.html: " + re); process.exit(1); } s = s.replace(re, to); }
fs.writeFileSync(p, s);
JS
echo "www ready: $(find www -type f | wc -l) files"
