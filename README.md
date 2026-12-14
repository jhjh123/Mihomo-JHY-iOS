# Mihomo-JH.Y · iOS 客户端 v0.6（真内核 + 五页界面）

**v0.6 相对 v0.5 的变化**

| 项 | v0.5（骨架） | v0.6（现在） |
| --- | --- | --- |
| 内核 | 空壳，隧道建立但不转发 | mihomo v1.19.35 真内核，走 `file-descriptor` 接管 utun |
| 界面 | 单页 Form | 五个 Tab：首页/配置/规则/设置/关于（对齐 Windows 2.6） |
| 数据更新 | 无 | 设置页可更新 geoip.dat / geosite.dat / country.mmdb |
| MTU | 9000 | 1500（两端口径统一，避免「连上打不开网页」） |
| CI | 只编 App | 先 `gomobile bind` 编内核 → 注入工程 → 再编 App |

Windows 版 2.6 现在是 WinForms + mihomo 子进程。iOS 不允许起子进程，也不允许自己建虚拟网卡，
所以 iOS 版的结构只能是这样：

```
Mihomo-JH.Y.app（主 App，SwiftUI）
  └─ 打包一个 NetworkExtension（PacketTunnelProvider）
        └─ 调 Go 编出来的 mihomo（Mihomo.xcframework）
              └─ 用系统给的 utun fd 收发报文
```

本包给的就是这套结构的**全部源码 + 工程描述 + 打包脚本 + 文档**，
但没有 `.xcodeproj`（用 XcodeGen 现场生成，避免版本不兼容）。

## 巨魔（TrollStore）路线：不用账号、不用证书

iOS 14.0–16.6.1 / 16.7 RC / 17.0 且已装巨魔的话，可以完全不做 Apple 签名：

```bash
xcodegen generate
bash scripts/trollstore/make-ipa.sh --sign    # 不做 Apple 签名编译 + ad-hoc 塞 entitlements → Mihomo-JH.Y-troll.ipa
```

**没有 Mac 也行**：本目录已经是一个初始化好的 git 仓库（28 个文件、1 个提交），

```bash
export GITHUB_TOKEN=ghp_xxx                      # classic token 勾 repo + workflow
bash scripts/github-publish.sh                   # 建私有仓库 → 推送 → 触发 → 下载 ipa
```

脚本会在最后把 `Mihomo-JH.Y-troll.ipa` 落到工程根目录；不想用脚本就手工推上去，
仓库里 Actions → `build-troll-ipa` → Run workflow 也一样。见 `docs/05-无Mac编译.md`。
那条 workflow 会自检扩展权限里有没有 `networkextension`，没有就让构建失败。

装进巨魔后看 App 里「**配置目录**」那栏：显示「共享：是」就说明主 App 和扩展能交换配置，
显示「否」就换 `--min` 之外的另一份 entitlements 重签。细节全在 `docs/04-巨魔安装.md`。

**但编译这一步绕不开**：巨魔省的是签名（99 美元账号、证书、7 天重签），
省不掉 Xcode —— iOS 二进制必须用 iOS SDK 编，这套东西只在 macOS 上。

## 现在能做到什么

- 在 Mac 上 `xcodegen generate` → 直接 Run 到 iPhone；
- App 装得上、VPN 配置建得起来、能起能停、状态和日志都能看到；
- **流量还不转发**，因为内核还没编进去（`docs/02` 有完整接法）。

## 目录

```
ios-skeleton/
├── project.yml                       XcodeGen 工程描述（bundle id / 扩展 / framework 挂载）
├── App/                              主 App
│   ├── MihomoJHYApp.swift            入口
│   ├── ContentView.swift             界面：隧道 / 配置 / 日志
│   ├── TunnelManager.swift           VPN 配置创建、启停、状态映射、订阅下载
│   ├── Info.plist
│   └── MihomoJHY.entitlements        App Group
├── PacketTunnel/                     隧道扩展
│   ├── PacketTunnelProvider.swift    TUN 参数 + 取 utun fd + 调内核
│   ├── Info.plist                    NSExtensionPointIdentifier = packet-tunnel
│   └── PacketTunnel.entitlements     networkextension + App Group
├── Shared/AppGroup.swift             共享目录三级探测 + 配置读写 + 日志尾部（两个 target 共用）
├── .github/workflows/build-troll-ipa.yml   云端 macOS 一键出 ipa（无需本地 Mac）
├── scripts/github-publish.sh               一条龙：建仓库 → 推 → 触发 → 下载 ipa
├── scripts/
│   ├── build-core.sh                 在 Mac 上 gomobile bind → Mihomo.xcframework
│   ├── trollstore/
│   │   ├── make-ipa.sh               无签名编译 + 组 Payload + ldid 签 entitlements → ipa
│   │   ├── entitlements-full.plist   App Group + NE + no-container（先用这份）
│   │   └── entitlements-min.plist    只有 App Group + NE（full 起不来时换）
│   └── mihomo-ios/                   内核包装层（Go，导出 StartTun / StopTun）
├── Frameworks/                       内核放这里（现在是空的）
└── docs/
    ├── 01-签名与安装.md              付费账号路线、三种账号情况、出 ipa 的命令
    ├── 02-内核集成.md                两条路线、四个步骤、三个硬坑
    ├── 03-配置与订阅.md              App Group 文件、订阅导入、yaml 要改哪几行
    ├── 04-巨魔安装.md                无签名编译、ad-hoc 塞权限、装机后要看哪一栏、失败对照
    └── 05-无Mac编译.md               GitHub Actions / 租云 Mac / 自搭 OSX-KVM 的可行性实测
```

## 三条命令跑起来

```bash
brew install xcodegen go
cd ios-skeleton
xcodegen generate && open MihomoJHY.xcodeproj
```

Xcode 里填好 Team，选真机 Run。第一次点「启动」允许 VPN 权限后，状态变「已连接」即算骨架通了。

## 首次真实编译（2026-12-14）

不是"应该能编"，是已经编出来了：

| 项 | 值 |
| --- | --- |
| 构建环境 | macOS 26.7.3 + Xcode 26.6（`macos-latest`） |
| 流水线 | 8 个 step 全 success，耗时 71 秒（不含排队） |
| 产物 | `Mihomo-JH.Y-troll.ipa` 107,026 B |
| SHA-256 | `49814F10EC8B1BF798DECD8FFCD77D30B57DEED1E0634F53F8761F938237624` |
| 架构 | 两个二进制都是 `Mach-O 64-bit arm64`（真机） |
| 权限 | 主 App 与 appex 都嵌入了 `networkextension: packet-tunnel-provider` + App Group |
| 扩展 | `com.apple.networkextension.packet-tunnel` / `PacketTunnel.PacketTunnelProvider` |

这一路上修掉的四个坑（`macos-14` 退役、Free 私有仓库没 macOS runner、xcframework 声明、两个 Swift 错误）
都记在 `docs/05-无Mac编译.md` 第六节，带真实报错原文。

## 图标

图标槽位已经建好（`App/Assets.xcassets/AppIcon.appiconset`），
把 2.6 那版绿色猫头导出一张 **1024×1024 的 png**，命名 `AppIcon-1024.png` 丢进去就行。
不放也能编，只是手机上是个白图标。

## 关键常量（改 bundle id 时这几处要一起改）

| 位置 | 值 |
| --- | --- |
| App bundle id | `com.jianghu.MihomoJHY` |
| 扩展 bundle id | `com.jianghu.MihomoJHY.PacketTunnel` |
| App Group | `group.com.jianghu.mihomojhy` |
| `TunnelManager.swift` 里 `providerBundleIdentifier` | 必须等于扩展 bundle id |
| TUN 地址 / 网关 / MTU / DNS | `172.19.0.2/30` / `172.19.0.1` / `9000` / `172.19.0.1` |
| framework 模块名 | `Mihomo`（代码里 `#if canImport(Mihomo)`） |

**改 bundle id 时必须同时改三处**：`project.yml` 两个 target、两个 entitlements 里的 App Group、
`TunnelManager.swift` 的 providerBundleIdentifier。漏一个就是「点启动没反应」。

## 已验证 / 未验证（说清楚，不吹）

已在本机（Linux 沙箱）验证：

- 4 份 `Info.plist`/`.entitlements` + 2 份巨魔 entitlements 都能被 `plistlib` 解析，键名与 Apple/巨魔约定一致；
- `project.yml` 能被 `yaml` 解析，target 依赖闭合（App→PacketTunnel、App→framework）；
- 四个脚本 `bash -n` 通过；`.github/workflows/build-troll-ipa.yml` 可被 `yaml` 解析（8 个 step）；
- `scripts/github-publish.sh` 的三条失败分支实测：无 token → 提示并退出 1；假 token → 被 GitHub 401 拒后退出 1；非法参数 → 退出 2（说明到 API 的链路是通的）；
- 本目录已是 git 仓库，28 个文件已提交，`git status` 干净；
- Go 包装层 `GOOS=darwin GOARCH=arm64 go build` 通过；
- 跨文件常量一致：App Group、扩展 bundle id、TUN 地址/网关/MTU/DNS；
- zip 用 verifier 校验过格式与必含条目。

**未验证**（这里没有 macOS、Xcode、iOS SDK，`clang`/`swiftc` 都不存在）：

- Swift 代码未编译。可能出错的地方：`#Preview` 已换成 `PreviewProvider`、
  三个系统 API 用 continuation 包过、`Mihomo.startTun` 的参数类型（`Int32` vs `Int`）；
- `make-ipa.sh` / `build-core.sh` / GitHub Actions 流水线都未实际执行（本机无 clang/swiftc/无 KVM）；
- ldid/zsign 签名后 entitlements 是否被 `networkextensiond` 接受，只能在你的巨魔机器上实测；
- 巨魔上 App Group 是否真能拿到容器：代码做了三级探测 + 界面显示结果，装完一眼就能看出来。

## 下一步

1. 没 Mac 的：`docs/05` 一条脚本跑完 GitHub Actions，直接拿到 ipa；
2. 有 Mac 的：`docs/04` 第一节确认系统版本 → `make-ipa.sh --sign` → 装机 → 看「配置目录」栏是否「共享：是」；
3. 有付费账号：`docs/01` 走正常签名；
4. 装成功后，按 `docs/02` 的「验证顺序」四步接内核，每步单独确认，不要一次全改。
