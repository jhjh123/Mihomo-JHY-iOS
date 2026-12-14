#!/bin/bash
# 在 macOS 上把 mihomo 编成 iOS 可用的 Mihomo.xcframework
# 产物放工程根的 Frameworks/Mihomo.xcframework，Xcode 里就能 import Mihomo
#
# 前提：
#   1) macOS + Xcode 命令行工具（xcode-select --install）
#   2) Go 1.22+（brew install go）
#   3) 已克隆 mihomo 源码：git clone https://github.com/MetaCubeX/mihomo.git ~/mihomo
#
# 用法：bash scripts/build-core.sh ~/mihomo
set -euo pipefail

MIHOMO_DIR="${1:-$HOME/mihomo}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Frameworks/Mihomo.xcframework"
WRAP="$ROOT/scripts/mihomo-ios"

if [ ! -d "$MIHOMO_DIR" ]; then
  echo "找不到 mihomo 源码目录：$MIHOMO_DIR" >&2
  exit 1
fi
if ! command -v go >/dev/null 2>&1; then
  echo "没装 Go，先 brew install go" >&2
  exit 1
fi

echo "== 1/4 安装 gomobile =="
go install golang.org/x/mobile/cmd/gomobile@latest
export PATH="$(go env GOPATH)/bin:$PATH"
gomobile init

echo "== 2/4 让包装包指向本地 mihomo 源码 =="
cd "$WRAP"
# 用 replace 指到本地源码：不用改 go.mod 里的版本号，也不依赖网络代理
if ! grep -q 'replace github.com/metacubex/mihomo' go.mod 2>/dev/null; then
  go mod edit -replace "github.com/metacubex/mihomo=$MIHOMO_DIR"
fi
GOFLAGS=-mod=mod go mod tidy || true

echo "== 3/4 gomobile bind -> xcframework =="
rm -rf "$OUT"
# -target=ios 只出 arm64（真机）；要模拟器再加 -target=ios,iossimulator
gomobile bind -target=ios -o "$OUT" .

echo "== 4/4 完成 =="
ls -la "$OUT"
cat <<'TIP'

接下来在 Mac 上：
  1) xcodegen generate           # 生成 MihomoJHY.xcodeproj
  2) open MihomoJHY.xcodeproj    # 填好 DEVELOPMENT_TEAM
  3) 选真机 → Run → 首次会提示「不受信任的开发者」，去 设置→通用→VPN与设备管理 里信任

如果 gomobile bind 报 mihomo 内部包不可导入，说明包装层要跟着 mihomo 版本调，
见 docs/02-内核集成.md 里的「包装层要改哪几行」。
TIP
