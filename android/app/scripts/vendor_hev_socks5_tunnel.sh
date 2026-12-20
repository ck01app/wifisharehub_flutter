#!/usr/bin/env bash
# Vendors hev-socks5-tunnel (with submodules) into app/src/main/cpp/
set -euo pipefail

HEV_TAG="2.20.0"   # 上游标签不带 v 前缀；当前最新稳定版为 2.20.0
REPO="https://github.com/heiher/hev-socks5-tunnel.git"
DEST="$(dirname "$0")/../src/main/cpp/hev-socks5-tunnel"

if [ -d "$DEST/.git" ] || [ -f "$DEST/.git" ]; then
    echo "hev-socks5-tunnel already vendored at $DEST, skipping."
    exit 0
fi

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
git clone --depth 1 --branch "$HEV_TAG" "$REPO" "$DEST"
git -C "$DEST" submodule update --init --recursive --depth 1

echo "Vendored hev-socks5-tunnel $HEV_TAG into $DEST"