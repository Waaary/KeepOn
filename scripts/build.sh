#!/bin/bash
# 把 Sources 编译成 dist/KeepOn.app（本机没有完整 Xcode，手工组 bundle）
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
APP="$ROOT/dist/KeepOn.app"
ARCH="$(uname -m)"

echo "==> 清理旧产物"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译 Swift (${ARCH}, macOS 14.0+)"
swiftc -O -parse-as-library \
    -target "${ARCH}-apple-macos14.0" \
    "$ROOT"/Sources/*.swift \
    -o "$APP/Contents/MacOS/KeepOn"

echo "==> 组装 bundle"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/scripts/install-privilege.sh" "$APP/Contents/Resources/"
cp "$ROOT/scripts/uninstall-privilege.sh" "$APP/Contents/Resources/"
cp "$ROOT/scripts/keepon-hook" "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/install-privilege.sh" \
         "$APP/Contents/Resources/uninstall-privilege.sh" \
         "$APP/Contents/Resources/keepon-hook"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> ad-hoc 签名"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || \
    echo "（签名失败，本地运行一般不受影响）"

echo "==> 完成: $APP"
du -sh "$APP" | awk '{print "    体积: " $1}'
