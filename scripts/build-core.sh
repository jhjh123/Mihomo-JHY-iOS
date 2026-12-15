#!/bin/bash
# 把 mihomo 编成 iOS 可用的 Mihomo.xcframework（真内核，不是骨架）
#
# 产物：Frameworks/Mihomo.xcframework，两个 target 都链接它
# 用法：
#   bash scripts/build-core.sh              # 自动克隆 mihomo 到 scripts/mihomo-src
#   bash scripts/build-core.sh ~/mihomo     # 用已有的源码目录
#
# 为什么固定在 v1.19.35：这个 tag 的 tun 配置里已经有 file-descriptor 字段
# （listener/config/tun.go），不用给内核打补丁就能接管扩展给的 utun。
#
# 注意：mihomo 仓库的默认分支 main 已经不是内核源码了，必须用 tag 或 Alpha 分支。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WRAP="$ROOT/scripts/mihomo-ios"
OUT="$ROOT/Frameworks/Mihomo.xcframework"
SRC="${1:-$ROOT/scripts/mihomo-src}"
REF="${MIHOMO_REF:-v1.19.35}"

# CI 里缓存命中时产物已经在 Frameworks/ 下，直接复用，省掉 14 分钟
if [ -d "$OUT" ] && [ "${FORCE_CORE:-0}" != "1" ]; then
  echo "已有 ${OUT}，跳过编译（要强制重编：FORCE_CORE=1 bash $0）"
  du -sh "$OUT"
  exit 0
fi

echo "== 1/5 准备 mihomo 源码（${REF}）=="
if [ ! -d "$SRC/.git" ]; then
  git clone --depth 1 --branch "$REF" https://github.com/MetaCubeX/mihomo.git "$SRC"
else
  echo "复用已有源码：$SRC"
fi
echo -n "源码版本："; git -C "$SRC" describe --tags --always

echo "== 2/5 安装 gomobile =="
if ! command -v gomobile >/dev/null 2>&1; then
  go install golang.org/x/mobile/cmd/gomobile@latest
  export PATH="$(go env GOPATH)/bin:$PATH"
fi
gomobile init

echo "== 3/5 包装包指向本地源码 =="
cd "$WRAP"
# 路径用相对 lib 形式，任何机器上都能复现
REL_SRC="$(python3 -c "import os,sys;print(os.path.relpath(sys.argv[1], sys.argv[2]))" "$SRC" "$WRAP")"
go mod edit -replace "github.com/metacubex/mihomo=$REL_SRC"
GOFLAGS=-mod=mod go mod tidy
# gomobile bind 要求当前模块里就有 golang.org/x/mobile，否则报
# "gomobile bind requires golang.org/x/mobile in the current module"
GOFLAGS=-mod=mod go get golang.org/x/mobile/bind@latest

echo "== 4/5 gomobile bind -> xcframework =="
rm -rf "$OUT"
# 标签说明：
#   with_gvisor —— mihomo 官方 Makefile 的标签，tun 的 gvisor 栈要靠它
#   netgo osusergo —— 强制纯 Go 的 DNS/用户解析。不关 cgo 解析器时，Go 会引用
#     res_9_ninit / res_9_nsearch / res_9_nclose，而 iOS SDK 的 libresolv 里没有这几个符号，
#     链接阶段直接报 Undefined symbols for architecture arm64
gomobile bind -target=ios -tags "with_gvisor netgo osusergo" -o "$OUT" .

echo "== 5/5 完成 =="
ls -la "$OUT"
du -sh "$OUT"
cat <<'TIP'

下一步：
  1) python3 scripts/core/inject-framework.py   # 把框架写进 project.yml
  2) xcodegen generate
  3) bash scripts/trollstore/make-ipa.sh --sign

TIP
