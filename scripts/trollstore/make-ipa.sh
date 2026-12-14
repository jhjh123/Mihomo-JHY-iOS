#!/bin/bash
# 巨魔（TrollStore）路线：在 macOS 上不做 Apple 签名地编译，再可选地 ad-hoc 签一次塞 entitlements
#
# 这条路不需要 Apple 开发者账号，不需要证书，不需要 provisioning profile。
# 签名用的是 codesign -s -（ad-hoc，Xcode 自带），不用装 ldid。
# 但它仍然需要 macOS + Xcode —— 编译 iOS 二进制这件事跟签名是两回事，绕不开。
#
# 用法：
#   bash scripts/trollstore/make-ipa.sh                 # 只编译 + 打包成未签名 ipa
#   bash scripts/trollstore/make-ipa.sh --sign          # 再 ad-hoc 签一次，把 entitlements 塞进二进制（推荐）
#   bash scripts/trollstore/make-ipa.sh --sign --min    # 用精简版 entitlements
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

SIGN=0
ENTS="$ROOT/scripts/trollstore/entitlements-full.plist"
for arg in "$@"; do
  case "$arg" in
    --sign) SIGN=1 ;;
    --min)  ENTS="$ROOT/scripts/trollstore/entitlements-min.plist" ;;
    *) echo "未知参数：$arg" >&2; exit 2 ;;
  esac
done

if [ "$(uname -s)" != "Darwin" ]; then
  echo "这个脚本只能在 macOS 上跑（需要 Xcode 编译 iOS 二进制）" >&2
  exit 1
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "没有 xcodebuild，先装 Xcode 或 xcode-select --install" >&2
  exit 1
fi
if [ ! -d MihomoJHY.xcodeproj ]; then
  echo "先生成工程：xcodegen generate" >&2
  exit 1
fi

echo "== 1/4 无签名编译 Release =="
rm -rf build
xcodebuild build \
  -project MihomoJHY.xcodeproj \
  -scheme MihomoJHY \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  EXPANDED_CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM=""

APP="build/Build/Products/Release-iphoneos/MihomoJHY.app"
if [ ! -d "$APP" ]; then
  echo "没有产出 $APP —— 看上面 xcodebuild 的报错" >&2
  exit 1
fi

echo "== 2/4 组 Payload =="
rm -rf build/Payload
mkdir -p build/Payload
cp -R "$APP" build/Payload/
# Xcode 可能留下空的 _CodeSignature，删掉，避免巨魔误判
rm -rf "build/Payload/MihomoJHY.app/_CodeSignature"

if [ "$SIGN" = "1" ]; then
  echo "== 3/4 ad-hoc 签名并写入 entitlements（不用证书，不用 ldid）=="
  # 先清掉 Xcode 留下的签名痕迹和扩展属性，否则 codesign 会报 detritus not allowed
  xattr -cr "build/Payload/MihomoJHY.app" 2>/dev/null || true
  codesign --remove-signature "build/Payload/MihomoJHY.app/MihomoJHY" 2>/dev/null || true

  APPEX="build/Payload/MihomoJHY.app/PlugIns/PacketTunnel.appex"
  if [ -d "$APPEX" ]; then
    codesign --remove-signature "$APPEX/PacketTunnel" 2>/dev/null || true
    # 先签内层扩展，再签外层 App，顺序不能反
    codesign --force --sign - --timestamp=none --entitlements "$ENTS" "$APPEX"
  else
    echo "警告：没找到 PacketTunnel.appex，扩展没被打进包" >&2
  fi
  codesign --force --sign - --timestamp=none --entitlements "$ENTS" "build/Payload/MihomoJHY.app"

  echo "已签：$(basename "$ENTS")"
  echo "--- 扩展实际拿到的权限 ---"
  codesign -d --entitlements :- "$APPEX" 2>/dev/null | head -40 || true
else
  echo "== 3/4 跳过签名（未签名的 ipa 也能进巨魔，但可能没有隧道权限）=="
fi

echo "== 4/4 打包 ipa =="
OUT="$ROOT/Mihomo-JH.Y-troll.ipa"
rm -f "$OUT"
(cd build && zip -qry "$OUT" Payload)
echo "产物：$OUT"
ls -l "$OUT"

cat <<'TIP'

下一步（手机上）：
  1) 确认系统在巨魔支持窗口内：iOS 14.0–16.6.1、16.7 RC、17.0
  2) 把 ipa 传到手机 → 巨魔 → Apps → 右上 + → Install IPA File → 选这个 ipa
  3) 打开 App → 看「配置目录」那栏：
       共享：是 → 正常，继续填订阅、点启动
       共享：否 → 换 entitlements-full.plist 重签（--min 去掉）
  4) 首次启动会弹「添加 VPN 配置」，巨魔也绕不过这一步，点允许
TIP
