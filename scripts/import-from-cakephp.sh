#!/usr/bin/env bash
# One-time migration from the CakePHP platform (vow-website repository).
#
#   1. in vow-website:  docker compose exec php-fpm bin/cake jekyll_export
#   2. here:            scripts/import-from-cakephp.sh ../vow-website
#
# Replaces the content collections and _data with the export, and copies the static
# assets (CSS/JS bundles, images, fonts, uploads) from webroot/ under their old paths.
set -euo pipefail

SRC="${1:?usage: $0 <path to vow-website>}"
SITE="$(cd "$(dirname "$0")/.." && pwd)"
EXPORT="$SRC/tmp/jekyll-export"
WEBROOT="$SRC/webroot"

[ -d "$EXPORT" ] || { echo "no export in $EXPORT, run bin/cake jekyll_export first" >&2; exit 1; }
for bundle in _frontend.css _frontend.js _frontend_mobile.css _frontend_mobile.js; do
  [ -f "$WEBROOT/cache/$bundle" ] || { echo "missing $WEBROOT/cache/$bundle, run bin/cake asset_compress build" >&2; exit 1; }
done

echo "content ..."
for dir in _seiten _beitraege _werkstaetten _profile; do
  rm -rf "${SITE:?}/$dir"
  cp -R "$EXPORT/$dir" "$SITE/$dir"
done
mkdir -p "$SITE/_data"
cp "$EXPORT"/_data/*.json "$SITE/_data/"

echo "assets ..."
# uploads: same URLs as before (/files/uploadify/..., /files/kcfinder/..., /files/multiple/...)
rsync -a --delete "$WEBROOT/files/" "$SITE/files/"
for dir in img fonts webfonts documents cache; do
  rsync -a --delete "$WEBROOT/$dir/" "$SITE/$dir/"
done
mkdir -p "$SITE/node_modules/swiper"
cp "$WEBROOT/node_modules/swiper/swiper-bundle.css" "$SITE/node_modules/swiper/"
cp "$WEBROOT/favicon.ico" "$WEBROOT/robots.txt" "$SITE/"

echo "done: $(find "$SITE"/_seiten "$SITE"/_beitraege "$SITE"/_werkstaetten "$SITE"/_profile -type f | wc -l | tr -d ' ') content files"
