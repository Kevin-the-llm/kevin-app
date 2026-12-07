#!/usr/bin/env bash
# install-flutter.sh -- installs the Flutter version this app is built with,
# for CI. The archive is checked against the SHA-256 that Google publishes.
#
#   bash scripts/install-flutter.sh      # adds Flutter to $GITHUB_PATH
set -euo pipefail

flutter_version="3.50.2"
flutter_archive_url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${flutter_version}-stable.tar.xz"
flutter_archive_sha256="7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462"
install_directory="/opt/flutter-${flutter_version}"

curl -fsSL -o /tmp/flutter.tar.xz "$flutter_archive_url"
echo "$flutter_archive_sha256  /tmp/flutter.tar.xz" | sha256sum -c -
mkdir -p "$install_directory"
tar -xf /tmp/flutter.tar.xz -C "$install_directory"
rm /tmp/flutter.tar.xz

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$install_directory/flutter/bin" >> "$GITHUB_PATH"
else
  echo "Flutter is in $install_directory/flutter/bin. Add it to your PATH."
fi
