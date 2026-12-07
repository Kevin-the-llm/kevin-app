#!/usr/bin/env bash
# sign-apk.sh -- signs a release APK with the project's signing key.
#
#   sign-apk.sh <unsigned.apk> <signed.apk>
#
# The key comes from the environment, never from a file in the repository:
#   ANDROID_SIGNING_KEYSTORE_BASE64   the keystore (.jks), base64-encoded
#   ANDROID_SIGNING_STORE_PASSWORD its password
#   ANDROID_SIGNING_KEY_ALIAS         the key's alias in the keystore
#   ANDROID_SIGNING_KEY_PASSWORD      the key's password
set -euo pipefail

unsigned_apk="$1"
signed_apk="$2"

find_apksigner() {
  # The newest build-tools in the Android SDK.
  local build_tools_directory
  build_tools_directory=$(ls -d "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"/build-tools/* | sort -V | tail -1)
  echo "$build_tools_directory/apksigner"
}

keystore_file=$(mktemp --suffix=.jks)
trap 'rm -f "$keystore_file"' EXIT
echo "$ANDROID_SIGNING_KEYSTORE_BASE64" | base64 --decode > "$keystore_file"

apksigner=$(find_apksigner)
"$apksigner" sign \
  --ks "$keystore_file" \
  --ks-pass env:ANDROID_SIGNING_STORE_PASSWORD \
  --ks-key-alias "$ANDROID_SIGNING_KEY_ALIAS" \
  --key-pass env:ANDROID_SIGNING_KEY_PASSWORD \
  --out "$signed_apk" \
  "$unsigned_apk"
"$apksigner" verify --print-certs "$signed_apk"
