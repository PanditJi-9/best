#!/usr/bin/env sh
# Writes the release keystore from CI secrets when configured.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ANDROID_DIR="$ROOT/android"

if [ -z "${ANDROID_KEYSTORE_BASE64:-}" ]; then
  echo "No ANDROID_KEYSTORE_BASE64 in the environment; using debug key."
  exit 0
fi

printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 -d > "$ANDROID_DIR/app/best-release.jks"

cat > "$ANDROID_DIR/key.properties" <<EOF
storePassword=${ANDROID_KEYSTORE_PASSWORD}
keyPassword=${ANDROID_KEY_PASSWORD}
keyAlias=${ANDROID_KEY_ALIAS}
storeFile=best-release.jks
EOF

chmod 600 "$ANDROID_DIR/key.properties" "$ANDROID_DIR/app/best-release.jks"
echo "Release signing configured."
