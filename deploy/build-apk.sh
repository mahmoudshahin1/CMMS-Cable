#!/usr/bin/env bash
# Builds the signed phone app inside a Flutter container (Flutter, Java and the Android tools are in the image).
# Started by deploy/windows/prepare.ps1, which mounts and passes:
#   /src          the mobile folder (read only); without it the build runs in /app as it is
#   /key          the company signing key           /out         where the app file goes
#   /served.apk   the app the phones have now (optional): the new one must carry the same signature
#   /etc/cmms-ca.pem  the firewall's own certificate (optional)
#   SUPABASE_URL SUPABASE_ANON_KEY ANDROID_KEYSTORE_PASSWORD [ANDROID_KEY_ALIAS] [ANDROID_KEY_PASSWORD]
#   KEY_ACCEPTED=1  go on with a key that is not that of the app the phones have now, or cannot be compared
# "check-key" as the only argument looks at the key and stops before the long build.
set -euo pipefail
export ANDROID_KEYSTORE_FILE="${ANDROID_KEYSTORE_FILE:-/key}"
[ -f "$ANDROID_KEYSTORE_FILE" ] || { echo "Android keystore not found: $ANDROID_KEYSTORE_FILE" >&2; exit 1; }
: "${ANDROID_KEYSTORE_PASSWORD:?missing ANDROID_KEYSTORE_PASSWORD}"
export ANDROID_KEY_PASSWORD="${ANDROID_KEY_PASSWORD:-$ANDROID_KEYSTORE_PASSWORD}"

# ---- the key
listing="$(keytool -list -v -keystore "$ANDROID_KEYSTORE_FILE" -storepass:env ANDROID_KEYSTORE_PASSWORD ${ANDROID_KEY_ALIAS:+-alias "$ANDROID_KEY_ALIAS"} 2>&1)" \
  || { echo "KEY: the key does not open: wrong password or alias." >&2; exit 2; }
if [ -z "${ANDROID_KEY_ALIAS:-}" ]; then
  aliases="$(sed -n 's/^Alias name: //p' <<<"$listing")"
  [ "$(grep -c . <<<"$aliases")" = 1 ] || { echo "KEY: this file holds several keys, say which one (-KeyAlias): $(paste -sd' ' <<<"$aliases")" >&2; exit 2; }
  ANDROID_KEY_ALIAS="$aliases"
fi
export ANDROID_KEY_ALIAS
mine="$(sed -n 's/^.*SHA256: *//p' <<<"$listing" | head -n1 | tr -d ': ' | tr 'A-F' 'a-f')"
[ -n "$mine" ] || { echo "KEY: no certificate was found in this file." >&2; exit 2; }
apksigner="$(command -v apksigner || ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android-sdk-linux}}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n1 || true)"
signers() { { "$apksigner" verify --print-certs "$1" 2>/dev/null || true; } | sed -n 's/^.*certificate SHA-256 digest: *//p'; }
echo "KEY: this key belongs to: $(sed -n 's/^Owner: //p' <<<"$listing" | head -n1), made $(sed -n 's/^Valid from: \(.*\) until.*/\1/p' <<<"$listing" | head -n1)"
# The key's own password may be another one than the file's: found out now, not after the long build.
keytool -certreq -keystore "$ANDROID_KEYSTORE_FILE" -storepass:env ANDROID_KEYSTORE_PASSWORD -keypass:env ANDROID_KEY_PASSWORD -alias "$ANDROID_KEY_ALIAS" >/dev/null 2>&1 \
  || { echo "KEY: the file opens, but the key in it has another password." >&2; exit 2; }
if [ "${KEY_ACCEPTED:-}" = 1 ]; then echo "KEY: accepted without comparing, as asked."
elif [ ! -f /served.apk ]; then echo "KEY: there is no present app to compare it with." >&2; exit 4
else
  [ -n "$apksigner" ] || { echo "KEY: apksigner is not in this image, so the signature of the present app cannot be compared." >&2; exit 2; }
  now="$(signers /served.apk)"
  [ -n "$now" ] || { echo "KEY: the signature of the app the phones have now could not be read." >&2; exit 2; }
  echo "KEY: the app the phones have now belongs to: $({ "$apksigner" verify --print-certs /served.apk 2>/dev/null || true; } | sed -n 's/^.*certificate DN: *//p' | head -n1)"
  grep -qx "$mine" <<<"$now" || { echo "KEY: this is not the key of the app the phones have now. They would refuse the new one." >&2; exit 3; }
  echo "KEY: the same key as the app the phones have now."
fi
[ "${1:-}" = check-key ] && exit 0

# ---- the firewall's certificate, for the downloads
if [ -f /etc/cmms-ca.pem ]; then
  cp /etc/cmms-ca.pem /usr/local/share/ca-certificates/company-root-ca.crt
  update-ca-certificates >/dev/null 2>&1 || true
  rm -f /tmp/ca_*.crt; awk '/-----BEGIN CERTIFICATE-----/{i++; f="/tmp/ca_" i ".crt"} i>0{print > f}' /etc/cmms-ca.pem
  for ks in $(find / -name cacerts -not -path '/proc/*' 2>/dev/null); do
    for c in /tmp/ca_*.crt; do
      keytool -importcert -noprompt -trustcacerts -alias "cmms_$(basename "$c")" -file "$c" -keystore "$ks" -storepass changeit >/dev/null 2>&1 || true
    done
  done
fi

# ---- the app; built on the container's own disk, where the links Flutter makes work on Windows too
git config --global --add safe.directory '*'
if [ -d /src ]; then
  mkdir -p /app; cp -r /src/. /app/; rm -rf /app/build /app/.dart_tool /app/android/.gradle /app/android/local.properties
fi
cd /app
flutter --version
flutter pub get
flutter build apk --release --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
apk=/app/build/app/outputs/flutter-apk/app-release.apk
if [ -n "$apksigner" ]; then
  signers "$apk" | grep -qx "$mine" || { echo "KEY: the new app does not carry the key's signature." >&2; exit 3; }
fi
if [ -d /out ]; then cp "$apk" /out/cmms-mobile.apk; fi
ls -lh "$apk"
