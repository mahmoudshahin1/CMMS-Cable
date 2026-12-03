#!/usr/bin/env bash
# Prints the root CA certificate (PEM) that signs this server's HTTPS cert.
#   TLS_MODE=internal -> Caddy's local CA (generated on first start)
#   TLS_MODE=company  -> prints nothing; use your company root CA instead.
# Use it to: install on PCs/phones (Settings > Security > Install a certificate),
# bundle into the mobile app (mobile/assets/certs/factory_ca.pem).
source "$(dirname "$0")/lib.sh"
[ "$(env_get TLS_MODE)" = "company" ] && die "TLS_MODE=company: distribute your company root CA."
docker exec cmms-caddy cat /data/caddy/pki/authorities/local/root.crt \
  || die "Caddy CA not found (is the stack running and has it served HTTPS once?)"
