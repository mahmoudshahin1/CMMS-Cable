#!/usr/bin/env bash
# Builds the Vue dashboard for this server into deploy/web-dist (served by Caddy).
# Runs the build inside node:22 so the server needs no Node install. Needs
# npm registry access once (or a pre-populated npm cache / internal registry).
#
# Behind a TLS-inspecting firewall (e.g. FortiGate) set EXTRA_CA_CERT to the
# company root CA (PEM) — in deploy/.env or the environment:
#   EXTRA_CA_CERT=/etc/ssl/company-root-ca.pem factory/build-web.sh
source "$(dirname "$0")/lib.sh"

URL="$(env_get SUPABASE_PUBLIC_URL)"
ANON="$(env_get ANON_KEY)"
[ -n "$URL" ] && [ -n "$ANON" ] || die "SUPABASE_PUBLIC_URL / ANON_KEY missing in .env"
OUT="$DEPLOY_DIR/web-dist"
mkdir -p "$OUT"
CA="${EXTRA_CA_CERT:-$(env_get EXTRA_CA_CERT)}"
ca_args=()
if [ -n "$CA" ]; then
  [ -f "$CA" ] || die "EXTRA_CA_CERT=$CA not found"
  ca_args=(-v "$(host_path "$CA"):/etc/cmms-ca.pem:ro"
           -e NODE_EXTRA_CA_CERTS=/etc/cmms-ca.pem -e npm_config_cafile=/etc/cmms-ca.pem)
  log "using extra CA certificate $CA"
fi

if [ "${1:-}" = "--host" ]; then
  # Build with the Node/npm installed on this machine (e.g. a dev PC whose npm
  # is allowed through the firewall), then copy web-dist to the server.
  command -v npm >/dev/null || die "--host needs node/npm on this machine"
  log "Building web dashboard for $URL on the host"
  (cd "$REPO_DIR/web" && [ -d node_modules ] || npm ci --no-audit --no-fund) >/dev/null
  (cd "$REPO_DIR/web" && VITE_SUPABASE_URL="$URL" VITE_SUPABASE_ANON_KEY="$ANON" npm run build >/dev/null)
  rm -rf "${OUT:?}"/* && cp -r "$REPO_DIR/web/dist/." "$OUT/"
  [ -f "$OUT/index.html" ] || die "build produced no index.html"
  log "Web build written to $OUT"
  exit 0
fi

log "Building web dashboard for $URL"
docker run --rm \
  -v "$(host_path "$REPO_DIR/web"):/src:ro" \
  -v "$(host_path "$OUT"):/out" \
  -v cmms-npm-cache:/root/.npm \
  "${ca_args[@]}" \
  -e VITE_SUPABASE_URL="$URL" \
  -e VITE_SUPABASE_ANON_KEY="$ANON" \
  node:22-bookworm-slim sh -ec '
    if [ -n "${npm_config_cafile:-}" ]; then
      # npm cafile REPLACES the default bundle: append the public roots too.
      cat /etc/ssl/certs/ca-certificates.crt /etc/cmms-ca.pem > /tmp/ca-bundle.pem 2>/dev/null \
        && export npm_config_cafile=/tmp/ca-bundle.pem || true
    fi
    mkdir -p /build && cp -r /src/. /build/ && cd /build
    rm -rf node_modules dist
    npm ci --no-audit --no-fund
    npm run build
    rm -rf /out/* && cp -r dist/. /out/
  '
[ -f "$OUT/index.html" ] || die "build produced no index.html"
log "Web build written to $OUT"
