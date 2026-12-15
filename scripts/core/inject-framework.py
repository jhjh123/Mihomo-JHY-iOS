#!/usr/bin/env python3
"""把内核框架注入 XcodeGen 的工程描述。

为什么需要这一步：project.yml 里不能常驻 `Frameworks/Mihomo.xcframework`，
因为文件不存在时 Xcode 会直接报 "There is no XCFramework found"（optional: true
也不豁免存在性检查）。所以 CI 里先编内核，再用本脚本把依赖插进 CORE_BEGIN /
CORE_END 之间，最后才 `xcodegen generate`。

用法：python3 scripts/core/inject-framework.py [project.yml 路径]
两个标记对应两种写法：
  CORE_ITEM_BEGIN/END  —— 主 App 已有 dependencies 列表，只插条目（6 空格缩进）
  CORE_BLOCK_BEGIN/END —— 扩展没有 dependencies，要连 key 一起生成（4 空格缩进）

给扩展写一个空的 `dependencies:` 会让 xcodegen 报
"Decoding failed at dependencies: Incorrect type, expected Array<Any> found"，
所以扩展那边只能整块生成。

没编内核（文件不存在）时什么都不做，工程仍能按骨架模式编出来。
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROJECT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "project.yml")
FRAMEWORK = "Frameworks/Mihomo.xcframework"

path = os.path.join(ROOT, FRAMEWORK)
if not os.path.exists(path):
    print(f"没找到 {FRAMEWORK}，保持骨架模式（不注入）")
    sys.exit(0)

with open(PROJECT, encoding="utf-8") as f:
    lines = f.read().splitlines()

if f"- framework: {FRAMEWORK}" in "\n".join(lines):
    print("已经注入过，跳过")
    sys.exit(0)

out, in_item, in_block, items, blocks = [], False, False, 0, 0

for line in lines:
    stripped = line.strip()
    indent = line[: len(line) - len(line.lstrip())]

    if stripped == "# CORE_ITEM_BEGIN":
        in_item = True
        out.append(line)
        out.append(f"{indent}- framework: {FRAMEWORK}")
        out.append(f"{indent}  embed: false")
        items += 1
        continue
    if stripped == "# CORE_ITEM_END":
        in_item = False
        out.append(line)
        continue
    if stripped == "# CORE_BLOCK_BEGIN":
        in_block = True
        out.append(line)
        out.append(f"{indent}dependencies:")
        out.append(f"{indent}  - framework: {FRAMEWORK}")
        out.append(f"{indent}    embed: false")
        blocks += 1
        continue
    if stripped == "# CORE_BLOCK_END":
        in_block = False
        out.append(line)
        continue
    if in_item or in_block:
        continue
    out.append(line)

if items == 0 and blocks == 0:
    print("没找到 CORE_ITEM/CORE_BLOCK 标记，请检查 project.yml", file=sys.stderr)
    sys.exit(1)

with open(PROJECT, "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
print(f"已注入：条目 {items} 处、整块 {blocks} 处")
