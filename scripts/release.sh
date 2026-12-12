#!/bin/bash
# 一次版本迭代的收尾动作：改版本号 → 编译 → 自检 → 打 tag → 推到 GitHub。
# 用法: bash scripts/release.sh 1.2.1 "一句话说明这版改了什么"
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
VERSION="${1:?用法: bash scripts/release.sh <版本号> <说明>}"
NOTE="${2:-版本 $VERSION}"
ARCH="$(uname -m)"

echo "==> 版本号 → $VERSION"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" Resources/Info.plist

echo "==> 编译"
bash scripts/build.sh

echo "==> 自检"
./dist/KeepOn.app/Contents/MacOS/KeepOn --selftest

echo "==> 打包"
cd dist
rm -f "KeepOn-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent KeepOn.app "KeepOn-$VERSION.zip"
cd "$ROOT"

echo "==> 提交并打标签"
git add -A
git -c user.name=Waaary -c user.email=waaary@example.com commit -m "release: $VERSION — $NOTE" || echo "（没有新的改动要提交）"
git tag -f "v$VERSION"
git push origin main
git push origin "v$VERSION"

echo "==> 完成: v$VERSION 已推送到 $(git remote get-url origin)"
