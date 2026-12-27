#!/bin/zsh
set -euo pipefail

# 枝格构建脚本
# 默认在 arm64 开发机上构建 arm64 + x86_64 Universal 二进制，最低支持 macOS 13.0。
#
# 常用环境变量：
#   ARCHS="arm64 x86_64"          需要编译的架构（默认双架构 Universal）
#   MIN_MACOS_VERSION=13.0        最低系统版本（默认 13.0）
#   SIGN_IDENTITY="Developer ID Application: ..."   启用正式签名；留空则为 ad-hoc 签名
#   ENTITLEMENTS=/path/to.entitlements               可选，附带授权文件
#   NOTARIZE=1                    签名后打包 DMG 并提交公证、装订票据（需 SIGN_IDENTITY）
#   NOTARY_PROFILE=PROFILE_NAME   使用 keychain 中已保存的 notarytool 凭据
#   APPLE_ID / APPLE_TEAM_ID / APPLE_APP_PASSWORD    或使用 Apple ID 三项凭据
#   SKIP_DMG=1                    仅构建 .app，不生成 DMG
#   DMG_NAME=Zhige.dmg            输出 DMG 文件名

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/枝格.app"
BIN="$APP/Contents/MacOS/Zhige"
EXT_ROOT="$ROOT/finder-extension"
EXT_APP="$APP/Contents/PlugIns/Zhige Finder.appex"
EXT_BIN="$EXT_APP/Contents/MacOS/ZhigeFinderSync"
MIN_MACOS="${MIN_MACOS_VERSION:-13.0}"
ARCHS="${ARCHS:-arm64 x86_64}"
DMG_NAME="${DMG_NAME:-Zhige.dmg}"
DMG="$ROOT/$DMG_NAME"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
ENTITLEMENTS="${ENTITLEMENTS:-}"
NOTARIZE="${NOTARIZE:-0}"
SKIP_DMG="${SKIP_DMG:-0}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

if [ "$NOTARIZE" = "1" ]; then
    [ -n "$SIGN_IDENTITY" ] || { echo "错误：公证需要 Developer ID 签名，请设置 SIGN_IDENTITY" >&2; exit 1; }
    [ "$SKIP_DMG" != "1" ] || { echo "错误：公证需要 DMG 安装包，请勿同时设置 SKIP_DMG=1" >&2; exit 1; }
fi

FRAMEWORKS=(
    -framework AppKit
    -framework QuickLook
    -framework QuickLookUI
    -framework QuickLookThumbnailing
)

TMP="$(mktemp -d "${TMPDIR:-/tmp}/zhige-build.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "==> 准备应用包：$APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT_APP/Contents/MacOS"

# 逐个架构编译；显式 -target 保证 LC_BUILD_VERSION 的 minos 与 Info.plist 一致
SLICES=()
EXT_SLICES=()
for arch in ${=ARCHS}; do
    out="$TMP/Zhige-$arch"
    echo "==> 编译 $arch（macOS $MIN_MACOS+）"
    swiftc -O -target "$arch-apple-macosx$MIN_MACOS" "$ROOT"/src/*.swift \
        -o "$out" "${FRAMEWORKS[@]}"
    SLICES+=("$out")
    ext_out="$TMP/ZhigeFinderSync-$arch"
    echo "==> 编译 Finder 扩展 $arch"
    swiftc -O -target "$arch-apple-macosx$MIN_MACOS" "$EXT_ROOT/FinderSyncController.swift" \
        -o "$ext_out" -framework FinderSync -framework AppKit
    EXT_SLICES+=("$ext_out")
done

if (( ${#SLICES[@]} == 1 )); then
    cp "${SLICES[1]}" "$BIN"
    cp "${EXT_SLICES[1]}" "$EXT_BIN"
else
    echo "==> 合成 Universal 二进制：${ARCHS}"
    lipo -create "${SLICES[@]}" -output "$BIN"
    lipo -create "${EXT_SLICES[@]}" -output "$EXT_BIN"
fi
chmod +x "$BIN" "$EXT_BIN"

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$EXT_ROOT/Info.plist" "$EXT_APP/Contents/Info.plist"
VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Info.plist")"
BUILD_NO="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/Info.plist")"
plutil -replace CFBundleShortVersionString -string "$VER" "$EXT_APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NO" "$EXT_APP/Contents/Info.plist"
cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
if [ -d "$ROOT/Resources" ]; then
    cp -R "$ROOT/Resources/." "$APP/Contents/Resources/"
fi

echo "==> 校验二进制"
lipo -info "$BIN"
vtool -show-build "$BIN" | grep -E "platform|minos|sdk"

# 签名：有 Developer ID 时启用 hardened runtime 与时间戳；否则 ad-hoc 签名以保证资源封条完整
if [ -n "$SIGN_IDENTITY" ]; then
    echo "==> 使用 Developer ID 签名：$SIGN_IDENTITY"
    APP_SIGN_ARGS=(--force --options runtime --timestamp --sign "$SIGN_IDENTITY")
    if [ -n "$ENTITLEMENTS" ]; then
        APP_SIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
    fi
    codesign --force --options runtime --timestamp --entitlements "$EXT_ROOT/ZhigeFinderSync.entitlements" --sign "$SIGN_IDENTITY" "$EXT_APP"
    codesign "${APP_SIGN_ARGS[@]}" "$APP"
else
    echo "==> 未指定 SIGN_IDENTITY，使用 ad-hoc 签名（仅本机运行，无法通过 Gatekeeper）"
    codesign --force --entitlements "$EXT_ROOT/ZhigeFinderSync.entitlements" --sign - "$EXT_APP"
    codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"

if [ "$SKIP_DMG" != "1" ]; then
    echo "==> 生成 DMG：$DMG（含 Applications 快捷方式）"
    rm -f "$DMG"
    DMG_ROOT="$TMP/dmg-root"
    mkdir -p "$DMG_ROOT"
    ditto "$APP" "$DMG_ROOT/枝格.app"
    ln -s /Applications "$DMG_ROOT/Applications"
    hdiutil create -volname "枝格" -srcfolder "$DMG_ROOT" -ov -format UDZO "$DMG" >/dev/null
fi

if [ "$NOTARIZE" = "1" ]; then
    echo "==> 提交 Apple 公证：$DMG"
    NOTARY_ARGS=()
    if [ -n "$NOTARY_PROFILE" ]; then
        NOTARY_ARGS+=(--keychain-profile "$NOTARY_PROFILE")
    else
        : "${APPLE_ID:?请设置 APPLE_ID 或 NOTARY_PROFILE}"
        : "${APPLE_TEAM_ID:?请设置 APPLE_TEAM_ID 或 NOTARY_PROFILE}"
        : "${APPLE_APP_PASSWORD:?请设置 APPLE_APP_PASSWORD 或 NOTARY_PROFILE}"
        NOTARY_ARGS+=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
    fi
    xcrun notarytool submit "$DMG" --wait "${NOTARY_ARGS[@]}"
    echo "==> 装订公证票据"
    xcrun stapler staple "$DMG"
    spctl -a -vv -t install "$DMG" || true
fi

echo "BUILT: $APP"
if [ "$SKIP_DMG" != "1" ]; then
    echo "DMG: $DMG"
fi
