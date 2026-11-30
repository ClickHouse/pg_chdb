#!/bin/bash

# Download ClickHouse from GitHub.
#
# Set INSTALL_VERSION to a release tag such as v26.11.6.4-stable.
# Set DESTDIR to install outside the current directory.

set -euo pipefail

command -v curl >/dev/null 2>&1 || { echo >&2 "Install curl to download ClickHouse."; exit 1; }

VERSION="${INSTALL_VERSION:?Set INSTALL_VERSION to a ClickHouse release tag}"
DESTDIR="${DESTDIR:-.}"
BASE="https://github.com/ClickHouse/ClickHouse/releases/download/$VERSION"

# Linux archives use the version number without the tag prefix or suffix.
NUMBER="${VERSION#v}"
NUMBER="${NUMBER%-*}"

mkdir -p "$DESTDIR"
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)  ASSET="clickhouse-common-static-$NUMBER-amd64.tgz" ;;
    Linux-aarch64) ASSET="clickhouse-common-static-$NUMBER-arm64.tgz" ;;
    Darwin-x86_64) ASSET=clickhouse-macos ;;
    Darwin-arm64)  ASSET=clickhouse-macos-aarch64 ;;
    *)
        echo >&2 "Unsupported platform $(uname -s) $(uname -m)"
        exit 1
        ;;
esac

echo "Downloading $BASE/$ASSET"
if [[ "$ASSET" == *.tgz ]]; then
    curl -fsSL "$BASE/$ASSET" | tar -xzf - -C "$DESTDIR" --strip-components=3 \
        "clickhouse-common-static-$NUMBER/usr/bin/clickhouse"
else
    curl -fsSL -o "$DESTDIR/clickhouse" "$BASE/$ASSET"
fi
chmod +x "$DESTDIR/clickhouse"
# macOS assets decompress over themselves on first run,
# run here to finish decompressing without racing.
"$DESTDIR/clickhouse" --version
printf 'Installed %s\n' "$DESTDIR/clickhouse"
