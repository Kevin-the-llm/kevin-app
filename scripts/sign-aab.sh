#!/usr/bin/env bash
# sign-aab.sh -- signs a release app bundle (.aab) for Google Play.
#
#   sign-aab.sh <unsigned.aab> <signed.aab>
#
# It uses the same key as sign-apk.sh, from the same environment variables.
# Play App Signing is set up with that key, so Play and GitHub installs can
# update each other. App bundles are signed with jarsigner, not apksigner.
set -euo pipefail

unsigned_aab="$1"
signed_aab="$2"

keystore_file=$(mktemp --suffix=.jks)
trap 'rm -f "$keystore_file"' EXIT
echo "$ANDROID_SIGNING_KEYSTORE_BASE64" | base64 --decode > "$keystore_file"

jarsigner \
  -keystore "$keystore_file" \
  -storepass:env ANDROID_SIGNING_STORE_PASSWORD \
  -keypass:env ANDROID_SIGNING_KEY_PASSWORD \
  -signedjar "$signed_aab" \
  "$unsigned_aab" \
  "$ANDROID_SIGNING_KEY_ALIAS"
jarsigner -verify "$signed_aab"
