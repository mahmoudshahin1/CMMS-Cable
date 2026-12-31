#!/usr/bin/env bash
set -e
: "${ANDROID_KEYSTORE_FILE:?missing ANDROID_KEYSTORE_FILE}"
[ -f "$ANDROID_KEYSTORE_FILE" ] || { echo "Android keystore not found: $ANDROID_KEYSTORE_FILE" >&2; exit 1; }
cp /etc/cmms-ca.pem /usr/local/share/ca-certificates/company-root-ca.crt
update-ca-certificates >/dev/null 2>&1 || true
rm -f /tmp/ca_*.crt; awk '/-----BEGIN CERTIFICATE-----/{i++; f="/tmp/ca_" i ".crt"} i>0{print > f}' /etc/cmms-ca.pem
for ks in $(find / -name cacerts 2>/dev/null); do
  for c in /tmp/ca_*.crt; do
    keytool -importcert -noprompt -trustcacerts -alias "cmms_$(basename "$c")" -file "$c" -keystore "$ks" -storepass changeit >/dev/null 2>&1 || true
  done
done
git config --global --add safe.directory /sdks/flutter
git config --global --add safe.directory /app
cd /app
flutter pub get
flutter build apk --release --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
ls -lh /app/build/app/outputs/flutter-apk/app-release.apk
