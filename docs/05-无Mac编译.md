# 05 没有 Mac 怎么编出 ipa

## 一、先说「云电脑开 macOS 模拟器」能不能成

我在这台在线环境里实测了一遍，结论是**不行**，证据都是命令输出：

| 检查项 | 实测结果 | macOS 虚拟机要什么 |
| --- | --- | --- |
| `/dev/kvm` | 不存在 | KVM 加速必须，否则退回 QEMU 纯软件模拟 |
| CPU 虚拟化标志 | 没有 `vmx` / `svm` | 需要硬件虚拟化透传 |
| 虚拟化类型 | `container-other`（容器） | 需要能装内核模块 / 直通设备 |
| 磁盘可用 | **9.7 GB** | macOS 装完约 20 GB，加 Xcode 40 GB 起 |
| 内存 | **3 GB** | 8 GB 勉强，16 GB 才能编 Xcode 工程 |
| qemu | 未安装 | 需要 qemu-system-x86_64 + OpenCore |

纯软件模拟（TCG）虽然能启动 macOS，但**开一次机几十分钟、装 Xcode 要十几小时、编译一个 Swift 工程基本跑不完**——
这条路的时间成本远超「借台 Mac 十分钟编完」。

另外提一句：Apple 的许可协议只允许 macOS 跑在 Apple 硬件上，商用云厂商也都不提供 x86 的 macOS 虚拟机。

**所以要「云上编」，正确形态是租/蹭一台真正的 Mac**，不是模拟器。见下面三条。

## 二、首选：GitHub Actions 的 macOS runner（免费，零配置）

这是唯一「不用买设备、不用信用卡、不用自己搭虚拟机」的路。macOS runner 就是一台真 Mac（Apple Silicon + Xcode 15）。

### 方式 A：一条脚本跑完（推荐）

本目录已经是初始化好的 git 仓库（28 个文件已提交），只差一个 token：

```bash
cd ios-skeleton
export GITHUB_TOKEN=ghp_xxxxxxxx        # 或 printf '%s' 'ghp_xxx' > ~/.gh_token
bash scripts/github-publish.sh          # 默认建私有仓库 Mihomo-JHY-iOS
# bash scripts/github-publish.sh --public --repo 别的名字
```

脚本按顺序做七件事：确认身份 → 建仓库（已存在就跳过）→ `git push` →
触发 `build-troll-ipa` → 每 15 秒查一次状态（最多 10 分钟）→ 失败时打印每个 step 的结论 → 下载 artifact 并把
`Mihomo-JH.Y-troll.ipa` 落到工程根目录，最后打一行 SHA-256。

两个安全细节：token 只从 `GITHUB_TOKEN` 或 `~/.gh_token` 读，**不放命令行参数**（避免进 shell 历史）；
推送时用一次性的 `http.extraheader`，**不写进 `.git/config`**，所以推完仓库里查不到 token。

token 权限：

| 类型 | 怎么建 | 需要的权限 |
| --- | --- | --- |
| classic（省事） | Settings → Developer settings → Tokens (classic) | 勾 `repo` + `workflow` |
| fine-grained（更安全） | 先手动建空私有仓库，再生成 token | Repository access 只选该仓库；Contents / Actions / Workflows 都 Read and write |

### 方式 B：手工推

```bash
cd ios-skeleton
git remote add origin https://github.com/<你>/<仓库>.git
git push -u origin main
```

然后网页上：仓库 → **Actions** → 左侧 **build-troll-ipa** → **Run workflow**；
等 3–6 分钟，页面底部 **Artifacts** 下载 `Mihomo-JH.Y-troll-ipa`，解压得到 ipa；
把 ipa 传手机 → 巨魔 → Install IPA File。

workflow 文件已经写好：`.github/workflows/build-troll-ipa.yml`，它做四件事——
装 xcodegen、生成工程、跑 `make-ipa.sh --sign`、**自检扩展权限里有没有 `networkextension`**，
没有就直接让构建失败（省得你装到手机上才发现不对）。

额度（会变，以官网为准）：

| 仓库类型 | 额度 | 备注 |
| --- | --- | --- |
| 公开仓库 | 免费不限量 | 代码会公开，介意就建私有 |
| 私有仓库 | 2000 分钟/月，macOS 按 **10 倍**计 | 一次构建 5 分钟算 50 分钟，约够 40 次 |

Artifacts 保留 30 天（workflow 里设的），下载后自己存好。

## 三、备选：租一台云 Mac（按小时）

适合「要反复改、反复编」的情况：

| 服务 | 形态 | 注意 |
| --- | --- | --- |
| MacStadium | 整机 Mac mini 租用 | 月付为主，价格按官网 |
| Scaleway / MacinCloud 等 | 按小时/按天 | 装 Xcode 要 Apple ID 登录，登录环节可能需要你在浏览器里操作 |
| AWS EC2 `mac2.metal` | 按小时，但**最短 24 小时**起租 | 贵，只适合一次性 |

拿到机器后就是普通 Mac 流程：`xcodegen generate` → `bash scripts/trollstore/make-ipa.sh --sign`。

## 四、自己搭 OSX-KVM 的前提（只在你自有硬件上考虑）

真有台带 KVM 的 Linux 机器（Intel/AMD，支持 VT-x/AMD-V 且 BIOS 打开）也能搞：

- 磁盘 ≥ 80 GB、内存 ≥ 16 GB，CPU 需 AVX2；
- `qemu-system-x86_64` + OpenCore（OSX-KVM 项目）+ macOS 安装盘（约 12 GB）；
- 装完再装 Xcode（约 10 GB 下载、40 GB 占用），首次启动还要 `xcodebuild -runFirstLaunch`。

这条路的坑比前面两条加起来还多，除非你本来就有闲置机器，否则不值。

## 五、编译出来之后

ipa 是「骨架模式」——隧道能建、能停，但不转发流量，因为内核还没编进去。
接着按 `02-内核集成.md` 的四步走（内核也能在同一条 Actions 流水线里 gomobile bind，加一步 `bash scripts/build-core.sh`）。

装到手机后第一件事仍然是看 App 里「**配置目录**」栏是不是「共享：是」，原因见 `04-巨魔安装.md` 第五节。

## 六、实测记录（2026-12-14，真机真跑）

这一节不是推测，是这台工程实际跑通前踩到的四个坑，按发生顺序：

### 坑 1：`macos-14` 标签已退役

第一版写的 `runs-on: macos-14`，job 被系统**瞬间取消**：

```
created 19:48:28Z → completed/cancelled 19:48:31Z
steps: 0 个，日志 zip 只有 22 字节（空）
```

换 `macos-latest` 后立即正常。实测环境：

```
ProductVersion: 26.7.3
Xcode 26.6
```

macOS 26 / Xcode 26 时代，`macos-13`、`macos-14` 这类老标签按不下去。
**结论：一律用 `macos-latest`**（已改到 workflow 里）。

### 坑 2：Free 套餐的私有仓库分不到 macOS runner

同样是 `macos-latest`：

| 仓库可见性 | 结果 |
| --- | --- |
| 私有 | 排队 10 分钟，`runner: None`，一直 `queued`，日志为空 |
| 公开 | 2 分钟内出结果（第一次 1 分 11 秒，之后 3 分钟含排队） |

同一个仓库、同一份 workflow，只有可见性不同。所以在 Free 套餐下**想让 GitHub 免费编 iOS，仓库得是公开的**；
要保私有就得 GitHub Pro，或者换 Codemagic 这类给私有仓库 macOS 额度的服务。

### 坑 3：声明了不存在的 xcframework，`optional` 也挡不住

`project.yml` 里写过：

```yaml
- framework: Frameworks/Mihomo.xcframework
  optional: true
```

Xcode 直接报错：

```
error: There is no XCFramework found at '.../Frameworks/Mihomo.xcframework'.
```

**`optional: true` 只影响链接强度，不影响"文件必须存在"这个检查。**
现在 `project.yml` 不再声明它，编好内核后在 Xcode 里手动加（见 `Frameworks/README.txt`）。

### 坑 4：两个 Swift 编译错误（第一次真正编译才暴露）

```
PacketTunnelProvider.swift:44: error: type 'AppGroup' has no member 'writeLastError'
PacketTunnelProvider.swift:75: warning: string literal is not a valid Objective-C selector
```

前者是重构共享目录时把 `writeLastError` 挪进了 `ConfigStore`，扩展里没跟着改；
后者是 `Selector(("socket.fileDescriptor"))` 的写法，改用 `NSSelectorFromString(key)`。

修完这两个，构建全绿：8 个 step 全 success，产物 `Mihomo-JH.Y-troll.ipa` 105 KB。

## 七、v0.6 又踩到的三个坑（2026-12-15 实测）

1. **`workflow_dispatch` 带 `inputs` 负载 → run 永远 queued**。
   同一个 workflow 不带 inputs 触发，20 秒内就开跑；带 `{"inputs":{...}}` 就卡在
   `queued`、`runner_name: None`。所以现在的 workflow 干脆不定义 inputs。
2. **`runs-on: macos-latest` / `macos-13` 拿不到 runner**（排队十几分钟不动）。
   同仓库探针结果：`macos-15` 秒级起跑（macOS 15.8.3），`ubuntu-latest` 秒级起跑，
   `macos-13` 一直 queued。workflow 已固定 `runs-on: macos-15`。
3. **mihomo 仓库默认分支 `main` 已经不是内核源码**（指向一个无关的 Python 项目）。
   克隆必须 `--branch v1.19.35` 或 `Alpha`，否则拿到的是完全不相关的东西。
