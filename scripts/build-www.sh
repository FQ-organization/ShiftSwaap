#!/bin/sh
# Copies the app into www/ for the iOS build (the same files GitHub Pages publishes).
# APP_ENV picks the database the app talks to: dev (default) or prod.
set -e
cd "$(dirname "$0")/.."
rm -rf www && mkdir www
cp index.html manifest.webmanifest sw.js www/
cp -r icons vendor www/
env="${APP_ENV:-dev}"
case "$env" in dev|prod) ;; *) echo "APP_ENV must be dev or prod" >&2; exit 1;; esac
# tell the page which database to use (inside the app the address is always "localhost")
sed -i.bak "s#<head>#<head><script>window.SWAPECITO_ENV='$env'</script>#" www/index.html && rm www/index.html.bak
grep -q "SWAPECITO_ENV='$env'" www/index.html
echo "www/ ready for $env"
