#!/bin/sh
# Builds the site inside node:22 for prepare.ps1: /src = the web folder (read only), /out = where the files go.
set -e
if [ -f /etc/cmms-ca.pem ]; then
  # npm's own list is replaced by this one, so the public certificates go in too.
  cat /etc/ssl/certs/ca-certificates.crt /etc/cmms-ca.pem > /tmp/ca-bundle.pem 2>/dev/null || cp /etc/cmms-ca.pem /tmp/ca-bundle.pem
  export npm_config_cafile=/tmp/ca-bundle.pem NODE_EXTRA_CA_CERTS=/etc/cmms-ca.pem
fi
mkdir -p /build && cp -r /src/. /build/ && cd /build
rm -rf node_modules dist .env .env.local .env.production
# The phone app goes on the site by itself: an old one must not come along and replace it.
rm -rf public/downloads
npm ci --no-audit --no-fund
npm run build
test -f dist/index.html
rm -rf /out/* && cp -r dist/. /out/
