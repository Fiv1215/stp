#!/usr/bin/env bash
# 生成未签名 IPA（自签前的一步）。macOS + Xcode 环境运行。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUILD_DIR="$ROOT/build"
OUT_DIR="$BUILD_DIR/out"
DERIVED="$BUILD_DIR/DerivedData"

rm -rf "$BUILD_DIR"
mkdir -p "$OUT_DIR"

if [ ! -d "Lumen.xcodeproj" ]; then
  if ! command -v xcodegen >/dev/null 2>&1; then
    echo "缺少 xcodegen，请先执行: brew install xcodegen"
    exit 1
  fi
  xcodegen generate
fi

xcodebuild build \
  -project Lumen.xcodeproj \
  -scheme Lumen \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=NO \
  -quiet

APP="$DERIVED/Build/Products/Release-iphoneos/Lumen.app"
if [ ! -d "$APP" ]; then
  echo "构建产物缺失：$APP"
  exit 1
fi

mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$OUT_DIR/Lumen-unsigned.ipa" Payload)

echo "✅ 已生成未签名 IPA：$OUT_DIR/Lumen-unsigned.ipa"
echo "   下一步：用 Sideloadly / AltStore / ESign 载入它，用你自己的 Apple ID 或证书完成自签。"
