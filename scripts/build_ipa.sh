#!/bin/bash
# 在 macOS + Xcode 上把重写工程编译成 iOS 16+ 可用的未签名 IPA。
# 用法：bash scripts/build_ipa.sh
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="Rex.xcodeproj"
SCHEME="Rex"
BUILD_DIR="build"
OUT_DIR="$BUILD_DIR/ipa"
OUT_IPA="$BUILD_DIR/Rex-1.0.1-ios16-unsigned.ipa"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/Payload"

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="$BUILD_DIR/DerivedData/Build/Products/Release-iphoneos/Rex.app"
if [ ! -d "$APP" ]; then
  echo "构建产物不存在: $APP"
  exit 1
fi

cp -R "$APP" "$OUT_DIR/Payload/"
if command -v ldid >/dev/null 2>&1; then
  ldid -S "$OUT_DIR/Payload/Rex.app/Rex"
fi

(
  cd "$OUT_DIR"
  rm -f "../Rex-1.0.1-ios16-unsigned.ipa"
  zip -qry "../Rex-1.0.1-ios16-unsigned.ipa" Payload
)

echo "IPA 已生成: $(pwd)/$OUT_IPA"
