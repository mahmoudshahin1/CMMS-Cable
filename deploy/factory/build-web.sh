#!/usr/bin/env bash
# Builds the Vue dashboard for this server into deploy/web-dist (served by Caddy).
# Runs the build inside node:22 so the server needs no Node install. Needs
# npm registry access once (or a pre-populated npm cache / internal registry).
source "$(dirname "$0")/lib.sh"

URL="$(env_get SUPABASE_PUBLIC_URL)"
ANON="$(env_get ANON_KEY)"
[ -n "$URL" ] && [ -n "$ANON" ] || die "SUPABASE_PUBLIC_URL / ANON_KEY missing in .env"
OUT="$DEPLOY_DIR/web-dist"
mkdir -p "$OUT"

log "Building web dashboard for $URL"
docker run --rm \
  -v "$REPO_DIR/web:/src:ro" \
  -v "$OUT:/out" \
  -v cmms-npm-cache:/root/.npm \
  -e VITE_SUPABASE_URL="$URL" \
  -e VITE_SUPABASE_ANON_KEY="$ANON" \
  node:22-bookworm-slim sh -ec '
    cp -r /src /build && cd /build
    rm -rf node_modules dist
    npm ci --no-audit --no-fund
    npm run build
    rm -rf /out/* && cp -r dist/. /out/
  '
log "Web build written to $OUT"
