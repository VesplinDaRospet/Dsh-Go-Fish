# DSH Go Fish：Windows 自管分支说明

> 给下一次维护这个分支的人或 Agent。上游的通用架构与开发规则仍看 [`AGENTS.md`](AGENTS.md)、[`CONTRIBUTING.md`](CONTRIBUTING.md)；这里只记 Fish 分支**改了什么、怎么验、怎么构建、怎么退回去**。

## 1. 这个分支是什么

| 项目 | 值 |
|---|---|
| 仓库 | `origin` = `https://github.com/VesplinDaRospet/Dsh-Go-Fish.git`（个人 fork） |
| 上游 | `upstream` = `https://github.com/ccch1mneyyy/dsh-Go.git`；只读参考，`upstream` push 已禁用 |
| 工作分支 | `fish/stable-v2.3.0`，跟踪 `origin/fish/stable-v2.3.0`，快进交付，不 force push |
| 基线 | 上游 tag `v2.3.0`，提交 `6887ed0eb` |
| 目标 | **Windows x64 桌面端自管稳定版**：数据独立、崩溃可恢复、不偷偷回退到上游在线更新 |
| 不在范围 | 没有新的 Android APK/iOS/鸿蒙发布，也没有 fork 自己的 GitHub Release 或版本 tag；手机仍走上游原渠道 |

这是给本机长期使用的硬补丁分支，不是给上游提 PR 的功能分支。升级方式是：**改源码 → 本轮验证 → 本机构建 → 明确重装**，不是应用内点更新。

## 2. 相对上游 v2.3.0 的 8 条代码改动

以下是 `v2.3.0..2b982231a` 的 8 个提交；后续只改这份文档的提交不计入。

| # | 提交 | 改了什么 / 为什么 |
|---|---|---|
| 1 | `d380f6cec` `fix(fork): freeze in-app updates for stable builds` | `build-desktop.ps1` 注入 `DSH_FORK_FROZEN_UPDATES=true`。fork 包不读缓存的更新报价、不探测上游 feed、不能从 UI 或偏好重新打开；自动/手动检查都不进上游下载安装路径。普通上游构建默认不变。 |
| 2 | `f0c2f22a6` `fix(host): keep busy inherited DSH engine tracked` | host 重启后，若继承的 DSH 引擎仍活着只是忙到拿不到验证 cookie（超时、429、5xx、坏 cookie），保留同一份 pid/log 账本并拒绝再启一个，避免覆盖账本留下孤儿进程。 |
| 3 | `aaa2fd7fa` `fix(host): keep ownership until DSH termination is confirmed` | 停止/启动失败清理必须确认进程真的没了。进程还活着就保留所有权、pid 文件和旧账本并报 `stop-failed`/`start-failed`，不再把“信号已发”当“已死亡”。 |
| 4 | `e2766054d` `feat(fork): isolate Fish profile and Windows identity` | Fish 使用自己的产品名与窗口/托盘显示名、单实例名、AppData 渲染目录、防火墙规则名、开机项 `DSHGoFish` 和宿主登录项 `dsh-go-fish-agents`。状态根是 `~/.dsh-go-fish`（`engine/`、`agents/`、`host/`），host 从安装位置推导默认值，不继承上游 `DSH_HOME`。 |
| 5 | `d725c0a2f` `fix(preferences): recover Windows preferences from interrupted writes` | 内置 `packages/shared_preferences_windows_fish`（由 `app/pubspec.yaml` 的 `dependency_overrides` 选中）：主 JSON 先写临时文件、刷新/轮转旧好副本为 `.bak` 再原子替换；主文件被断电写成全零/半截 JSON 时回退到上一份可解码副本或已刷盘的待提交文件，全坏才回默认值。修的是 Windows 重启后偏好被写空。 |
| 6 | `cb234dd10` `chore(preferences): record direct dev dependency resolution` | `app/pubspec.lock` 把本地覆盖的 `shared_preferences_windows` 记录为 `direct dev`（之前是 `direct overridden`），与 `pubspec.yaml` 的显式开发依赖一致，锁定解析结果；不改运行逻辑。 |
| 7 | `4c99ddaa4` `fix(host): ignore recycled engine PIDs after reboot` | Windows 重启后可把旧引擎 PID 发给无关进程（本机遇到过发给 `AMDRSServ.exe`）。比较 `Win32_Process.CreationDate` 与 `web.pid` 的 mtime，进程晚于账本超过 2 秒才认定“PID 被复用”，仅凭这种正证据释放所有权/允许启动；查询失败仍保守。发现和停止两条路径都生效。 |
| 8 | `2b982231a` `fix(chat): remove redundant full-access permission reminders` | 主聊天 UI 的空闲态与运行中都不再重复画橙色“完全权限”提示；权限照旧从加号面板改。独立的“自动允许中 ×”一键关闭胶囊保留；`StripRiskChip` 仍供它和 agent bypass 模式控制使用。删除旧胶囊及相关快照，只重生受影响的两档宽度/明暗生成模式快照。 |

对应回归测试散落在各提交里，主要入口：

- Host：`runtime/tests/agent-host-dsh.test.mjs`、`runtime/tests/agent-host-dsh-lifecycle.test.mjs`、`runtime/tests/agent-host-fork-profile.test.mjs`。
- Flutter：`app/test/update/fork_frozen_updates_test.dart`、`app/test/desktop/fork_profile_test.dart`、`app/test/desktop/windows_preferences_store_test.dart`，以及聊天/生成模式的测试（见下）。

## 3. 工具链：版本固定，缓存可丢，命令别记反

### 3.1 这台维护机上实际用过的工具

| 组件 | 固定版本 / 位置（本机参考路径） | 用途 |
|---|---|---|
| Flutter | **3.47.7 stable**，framework `abaf9c523780a608bd46686fd5e53740a07077f8`；`C:\Fish_tank\src\toolchains\flutter\bin\flutter.bat` | Flutter Windows release / widget tests |
| Dart | **3.13.5**（随该 Flutter SDK）；`...\flutter\bin\dart.bat` | 格式化、Dart 工具；`app/pubspec.yaml` 要求 SDK `^3.13.4` |
| Pub 缓存 | `C:\Fish_tank\src\toolchains\pub-cache` → `PUB_CACHE` | 离线复用依赖；丢了可联网恢复 |
| 测试字体 | `C:\Fish_tank\src\toolchains\test-fonts` → `DSH_TEST_FONT_DIR` | widget / golden 测试字体 |
| MSVC | Visual Studio 18 BuildTools，`...\18\BuildTools\Common7\Tools\VsDevCmd.bat -arch=x64 -host_arch=x64` | 编译 Windows runner/DLL |
| 发布用 Node | **22.24.0 win-x64**，固定 SHA-256；安装后在 `<安装目录>\data\node\node.exe` | 运行 host/engine；也可直接跑 host 测试 |
| PowerShell | Windows PowerShell 5.1 足够；官方脚本为 `.ps1` | 准备插件、构建、打包 |

这些工具链目录**不在 Git 仓库里**。换机器时安装同版本，或把下面的变量改成自己的路径；不要用随手升级的 Flutter stable 来冒充已验收版本。系统 PATH 里的 `node` 可能是别的版本（本机是 26.x）；验收 Host 时显式用固定 Node 22.24.0。

### 3.2 每次新 shell 先设环境

```powershell
$repo    = 'C:\Fish_tank\src\dsh-go-fish'
$flutter = 'C:\Fish_tank\src\toolchains\flutter\bin\flutter.bat'
$node    = 'C:\Fish_tank\Softwares\DSH_Go_Fish\data\node\node.exe'
$env:PUB_CACHE                    = 'C:\Fish_tank\src\toolchains\pub-cache'
$env:DSH_TEST_FONT_DIR            = 'C:\Fish_tank\src\toolchains\test-fonts'
$env:FLUTTER_SUPPRESS_ANALYTICS    = 'true'
$env:CI                           = 'true'
```

### 3.3 `app/.dart_tool` 不见了不等于工具链坏了

发布后为了不占盘，可以删这些**纯可再生成缓存**：

- `app/.dart_tool/`：包解析、插件依赖元数据；
- `app/build/`：Flutter/CMake 构建中间物和 Release；
- `tooling/.node-cache/`：发布 Node 的下载 zip、解压和 staging 临时目录；
- `app/test/**/failures`：golden 失败产物。

**删完后的第一条 Flutter 命令必须先准备依赖，不能直接 `--no-pub`。** 正确顺序：

```powershell
# 1) 必须让 Flutter 以为自己站在 Flutter 工程根 app/ 里；prepare 脚本内部会跑 flutter pub get
Push-Location "$repo\app"
& "$repo\tooling\desktop\prepare-plugins.ps1" -Flutter $flutter -App "$repo\app"
if ($LASTEXITCODE -ne 0) { throw 'prepare failed' }
# 2) 后续 test / analyze 都留在 $repo\app 里跑
```

`prepare-plugins.ps1` 先 `flutter pub get`；若 Windows 没开开发者模式、symlink 支持报错，它只在确认包配置生成后改走 `link-plugins.ps1` 建 junction。官方构建脚本内部已经按正确工作目录调用它，所以**从干净缓存直接跑构建脚本也是对的**。直接对仓库根或错误目录跑 `flutter test --no-pub` 只会得到 `Expected to find project root` / `No pubspec.yaml file found`，不是依赖损坏。准备完以后才可以用 `--no-pub` 加速。

## 4. 怎么验

### 4.1 Host / 引擎生命周期回归（不需要 Flutter 缓存）

从仓库根跑，显式用发布版 Node：

```powershell
Set-Location $repo
& $node --test `
  runtime/tests/agent-host-dsh.test.mjs `
  runtime/tests/agent-host-dsh-lifecycle.test.mjs `
  runtime/tests/agent-host-fork-profile.test.mjs
```

2026-12-23 在 `2b982231a` 实测：**24 tests / 24 pass / 0 fail**。这覆盖忙继承引擎不重复启动、终止未确认仍持有、回收 PID 不误判、fork 自己的根目录/登录项默认值。不是整仓库全部移动端 Host 测试；大改 `runtime/agent-host` 时再按 `AGENTS.md` 扩大。

### 4.2 Flutter：先 prepare，再按改动面跑

```powershell
# 先完成 3.3 的 prepare，并已在 $repo\app
& $flutter test --no-pub `
  test/update/fork_frozen_updates_test.dart `
  test/desktop/fork_profile_test.dart `
  test/desktop/windows_preferences_store_test.dart
```

2026-12-23 实测 **11/11 通过**：冻结更新不进网络、fork/上游布局选择、偏好原子写/备份/全零与截断恢复。

聊天权限提示这组（主聊天整文件也一起验，避免只看局部）：

```powershell
& $flutter test --no-pub test/chat/plus_panel_test.dart --plain-name 'full-access reminder'
& $flutter test --no-pub test/media/generate_mode_test.dart --plain-name 'with full access'
& $flutter test --no-pub test/chat/chat_screen_test.dart
```

2026-12-23 在最终源码格式上实测：分别 **3/3、2/2、33/33**。覆盖空闲不画、运行中活动条也不画、自动允许胶囊仍在且运行中不重复、生成胶囊贴左且不被警告挤开，以及整屏对话行为。

golden 的注意点：这套仓库/字体组合里，部分与本次无关的存量像素快照本来就报 diff（例如 dock 多张、plus panel 的金色图）；不要因此一把 `--update-goldens` 全量重写。只有确认 UI **有意改变**的测试才定向重生、再打开 PNG 看。本次用例如下，并只更新了生成模式 320dp 的明暗胶囊/面板四张图：

```powershell
& $flutter test --no-pub test/media/generate_mode_test.dart --plain-name '320dp' --update-goldens
```

变更涉及原生 Windows runner 身份或偏好插件时，最完整的验收仍是下面能真正编出 release 并以新二进制启动；单跑 Dart 测试不代替桌面编译。

## 5. 怎么构建 Windows 发布包

### 5.1 只走官方脚本，别裸 `flutter build`

`tooling/build-desktop.ps1` 会：清旧 Release → `prepare-plugins.ps1` → `flutter build windows --release --no-pub` → 注入 fork/版本 define → 验证并打包固定 Node。裸 `flutter build` 会漏掉 `DSH_FORK_PROFILE=true`、`DSH_FORK_FROZEN_UPDATES=true` 和 `DSH_APP_VERSION`，得到身份/更新行为不对的包。

先在一个 **x64 VS 开发环境**里启动 PowerShell（或在 cmd 里先 `call` 上述 `VsDevCmd.bat -arch=x64 -host_arch=x64`），然后：

```powershell
$out = 'C:\Fish_tank\src\builds\dsh-go-fish\<本次标签>'
& "$repo\tooling\build-desktop.ps1" -Flutter $flutter -Out $out -NoInstaller
```

- `-NoInstaller`：不做 Inno Setup 安装器，只出 Windows x64 便携 zip；固定 Node 22.24.0 已由脚本校验后放入 `data/node/`。
- 加 `-NoZip`：连 zip 都不压，仍会真正编译并校验 staging，Release 留在 `app/build/windows/x64/runner/Release/`。本次验收走的就是 `-NoInstaller -NoZip`；随后把该 Release 复制到独立产物目录、从在用安装的 `data\node\node.exe` 补入固定 Node 22.24.0，再用 `System.IO.Compression.ZipFile.CreateFromDirectory(..., $false)` 压成最终 zip。日常直接省掉 `-NoZip` 让官方脚本打包即可，别把缓存目录本身当成品。
- `-Out` 是产物输出处；不要把新包直接覆盖正在运行的安装目录。Windows 会锁住运行中的 exe/DLL，而且本机 Agent 的工具进程就挂在被更新的引擎下面。

脚本从 `app/pubspec.yaml` 取 `2.3.0`，`+1` 是占位；默认用当前 UTC+8 的构建分钟生成 build code，并写入 `--build-name`、`--build-number` 和 `DSH_APP_VERSION`，产物会打印 `version 2.3.0+<code>`。不要手改 `+1`，也不要拿文件名猜二进制版本。需要固定编号时脚本支持 `-BuildNumber`，但验收记录必须记下实际打印值。

### 5.2 本次验收记录（2026-12-23）

- 源码：`2b982231a`（加这份说明之前的代码 HEAD）。
- 工具链：Flutter 3.47.7 / Dart 3.13.5 / MSVC BuildTools 18 x64 / 发布 Node 22.24.0。
- Release 构建：官方脚本返回 0，`Building Windows application... 327.6s`，打印 `version 2.3.0+12232046`。
- 便携包：429 个文件、250,054,857 字节原始文件；zip 101,524,812 字节，SHA-256 `c038735e197e779c4fdee8cc5ab198c5cbe37aa5e28d95b56ff815de581fb2e8`。构建号随构建分钟变，重编的哈希不会必然相同；这组数字是追查本次产物的凭据。
- 安装后端到端：在用 GUI、agents host、DSH 引擎和独立稳定链路网关都换成新进程树；host 状态 `/dsh-go/v1/dsh` 报告 `running=true, managed=true`，Remote `signedIn=true, status=connected`，桌面端实际窗口已渲染、控件树可读。
- 保留产物：`C:\Fish_tank\src\builds\dsh-go-fish\permission-reminder-20261223\dsh-go-fish-stable-windows-x64-2.3.0-build12232046.zip`。缓存和旧备份不随仓库存放。

### 5.3 构建后仓库卫生

`prepare-plugins.ps1` / `pub get` 可能重写 Git 跟踪的生成注册文件（`app/linux/flutter/generated_*`、`app/macos/Flutter/GeneratedPluginRegistrant.swift`、`app/windows/flutter/generated_*` 等）。如果本轮没改插件，提交前只恢复这些生成物，再确认 `git status --short` 只剩真实源码、测试和有意更新的快照。不要 `git add .`/`git add -A`，不要把 `app/build`、`.dart_tool`、日志、本机路径配置提交进去。

收尾清缓存可删 3.3 列的可再生目录；**下次先 prepare 再 `--no-pub`**。本次最终只保留上述 zip 作为构建产物。

## 6. 怎么回滚

### 6.1 回滚代码改动

- 只退某一条：`git revert <提交>`，生成反向提交并正常推送 `fish/stable-v2.3.0`；保留历史，不改写已推送分支。
- 整分支退回上游基线 `v2.3.0`：同样用 `git revert` 的必要集合或另起修复提交，别 force push。若只是取回被本轮删掉的 UI，最新一条是 `git revert 2b982231a`；若退偏好持久化，退 `d725c0a2f` 和配套 `cb234dd10` 后须重新 `prepare`/测试 Windows 写入路径。
- Host 三条（`f0c2f22a6`、`aaa2fd7fa`、`4c99ddaa4`）是同一套所有权状态机上的递进修复，**不要只挑最新一条 revert**；要么保留链条，要么按依赖一起退并重跑 Host 回归。
- 回滚源码不会自动改变已安装二进制；必须重新构建并明确切包。也不要把代码回滚和删用户数据混为一件事。

### 6.2 回滚已安装桌面版本

更新/回滚都只换安装目录里的二进制，**不碰用户数据**。安全顺序：

1. 在应用内停止正在生成的回复或从托盘退出；确认 `dsh_go.exe` 及其安装目录下 host/engine 子树已退出。不要从挂在旧引擎下面的 Agent 工具调用里同步杀自己整棵树；用脱离该树的计划任务/独立终端，完成后重新检查进程和端口。
2. 把当前在用的 `C:\Fish_tank\Softwares\DSH_Go_Fish` 整体改名为备份（此前用 `DSH_Go_Fish.pre-<标签>`），把已验证的新便携目录放到原路径；`DSHGoFish` 开机项仍指原路径的 `dsh_go.exe`，不用改。
3. 启动新目录的 `dsh_go.exe --minimized`，检查 GUI 进程响应、host API 的托管引擎状态、Remote、安装 exe/app.so 哈希与预期一致，再做真实界面检查。
4. 若新版启动失败：退出新进程树 → 把失败目录改名留证 → 把备份目录改回 `DSH_Go_Fish` → 启动备份的 `dsh_go.exe --minimized`，复查托管引擎与数据。回滚安装包不会回写/降级 `~/.dsh-go-fish` 里的会话和偏好。

本机还有三项**部署外围，不属于 Git 分支**：

- `C:\Fish_tank\Softwares\DSH_Fish_Go` 只保留用户工程/数据与兼容 junction：`workland`、`chatland`、`fish-home -> C:\Users\Vesplin-Da-Rospet\.dsh-go-fish\engine`。记忆插件仍可能通过这个旧绝对路径写 `memory-fish`；**不要整目录删除，也不要拆掉/重建错方向的 junction**。
- 计划任务 `FishTank-DshLinkGateway` / `FishTank-Qwen*` / `FishTank-MemoryNightly` 及网关脚本属于本机长期服务。更新会占用安装目录的 `data\node\node.exe`，所以切包时应停掉网关、换完在新路径重启任务并确认监听恢复；不要动其他任务来“顺手清理”。
- 升级前备份安装目录只是二进制回滚；真正不可丢的是 `.dsh-go-fish` 的 `engine\sessions`、`memory-fish`、账号/网关身份及用户自己的 `workland`/`chatland`。清理临时构建目录时先确认路径不是这些数据或它们的 junction。

## 7. 下次开工最短清单

1. `git status` / `git log v2.3.0..HEAD` 看是否还是这 8 条加文档提交；确认 origin/branch。
2. 设固定工具链环境；若删过缓存，先在 `app/` 调 `prepare-plugins.ps1`，不要先 `--no-pub`。
3. 改动面测试：Host 用固定 Node 跑三条；Flutter 跑对应回归；UI 有意变更才定向更新并目检快照。
4. x64 VS 环境走 `tooling/build-desktop.ps1` 出独立 release；核对打印版本、哈希和仓库卫生。
5. 切包前备份在用安装；切完验进程树/托管引擎/Remote/真实 UI。失败就换回备份，数据不跟着删。


## 8. Fish 自管薄壳更新方案（本地候选，未打包、未部署）

状态日期：2026-12-25。**本提交只记录更新方案；实现仍在本地工作树，未随方案提交、打包、推送发布或切现役。** 先前隔离构建的 ZIP 已按用户要求撤回并删除，不作为交付物。现役安装、官方 DSH 引擎、插件与用户数据未改。

目标：把 DSH Go 外壳瘦成只负责自管官方 DSH 的薄壳，保留大肥鱼 Claude 风格、普通聊天/工具卡/Markdown/图片文件/会话/设置、手机 Remote LAN/P2P，以及官方完整 Cordis 插件生态；拆掉酒馆、蜂巢、伙伴和辅助宿主里的无关服务。

### 8.1 已完成但尚未提交的实现候选

- **薄壳宿主**：新入口 runtime/agent-host/bin/dsh-fish-shell.js；核心 lib/shell-host.js 只组合官方 createDsh、CLI 环境、持久壳身份、RemoteManager、诊断和实例账本。从入口静态可达的图不加载 AgentHub、webHive、旧 Gateway 或 agents routes；旧入口保留为兼容别名，不再启动旧宿主。历史后端源码尚在仓库/包内，不是全部物理清仓。
- **兼容协议**：根响应保持 name=dsh-go-agent-host，并带 shell=dsh-fish-shell、slim=true；原认证 Cookie 名和 ping 字段不变。旧 /dsh-go/v1/gateway、dsh 的 join-desktop、agent-host 的 restart-idle 返回 HTTP 410 REMOVED_FEATURE。安装/监督器/自启仍复用原所有权状态机；安装器校验新入口，运行中新宿主收到旧 restart-idle 后由安装器改发显式 restart，经 exit75 由监督器换版。
- **Remote 保留**：直接 LAN/P2P 策略不变（DSH_GO_P2P=1 且未开允许 Relay 时只广告 lan/p2p、过滤 relay candidate、非允许 transport 报 TRANSPORT_NOT_ALLOWED）；保留 remote.secure.16m.v1 与大历史传输修复及 multipart 图片恢复。host-tunnel 对旧 hub 资源改懒加载，空 hub 时 call/image/watch 返回/拒绝 UNSUPPORTED；watch 懒加载同时取 agentFailure、agentString。跨主机 Hive companion tunnel 明确不支持。
- **Flutter 删减**：已从源码删除 ui/tavern、tavern/、ui/hive、companion/、ui/companion/ 及相互依赖的伙伴语音、朗读、宠物/伙伴工坊、头像/日志/提醒/主题等附属入口；移除对应模式、深链、导入、Social、旧 Gateway 面板与过期专属测试。普通聊天、主题、工作模式和伙伴之外的核心设置保留；伙伴按用户决定整体退出。
- **改动规模与备份**：最后核对相对 HEAD 为 1,516 个跟踪文件变化（804 增、626,882 删），其中含开工前已有的未提交修复，不能全部算成本次创作。禁止用 git checkout/reset 回退整个工作树；改前基线备份在 workland/backups/shell-slim-pre-20261225T172715Z/，仅代表开工前状态。

### 8.2 已取得的验证证据

- **静态**：固定 Node --check 通过；从 shell-host 的静态递归图 19 个 JS 文件，无旧重模块；固定 Flutter 3.47.7 flutter analyze --no-pub exit 0，No issues found。
- **Node 自动回归**：固定 Node 22.24.0 执行 node --test tests/fish-shell-host.test.mjs tests/agent-host-remote.test.mjs：23 项，22 pass、1 skip（旧多主机 Hive CLI，功能已删）、0 fail。覆盖静态边界、认证/410、身份持久化、幂等关闭、Remote 登录/配对/隧道/传输限制/multipart 图片修复等。另在专用临时 profile 实测 CLI start → status → stop/uninstall 成功。
- **Flutter 定向回归**：需 DSH_TEST_FONT_DIR=C:/Fish_tank/src/toolchains/test-fonts。flutter test --no-pub test/remote/agent_host_link_test.dart test/remote/agent_host_state_test.dart test/desktop/local_computer_test.dart：+21 全通过，覆盖宿主安装/启动/发现/升级换版/停止/卸载、Remote 账户、桌面本机自管。
- **真实隔离首启冒烟（2026-12-25）**：从先前已编译候选解到专用测试目录，使用独立临时 USERPROFILE/APPDATA/LOCALAPPDATA/TEMP，以官方脚本打印的 2.3.0+12260224 候选在临时配置自动安装并启动。实际观察到 dsh_go.exe → 临时 profile 下 run.mjs 监督器 → 隔离版本目录 dsh-fish-shell.js → 官方 dsh web 的进程链；cua 找到窗口标题 DSH Go Fish，原生窗口可见，进程 Responding=True。临时令牌访问薄壳：ping 200 slim=true；根 200 且 name/shell/slim 正确；无令牌 401；三个已下线动作均 410 REMOVED_FEATURE 且不影响运行。托管引擎状态为 installed/running/managed=true、version=0.3.0-rc.4；其认证握手后官方页面返回 200 text/html、标题 DeepSeek Harness（51442 字节）。Remote 账户接口 signedIn=false、status=off（全新 profile 未登录）。宿主正常 stop 接口返回 200，监督器、薄壳、官方引擎三个隔离 node 进程全部退出。脱敏记录见 workland/reports/fish-shell-selftest-20261225.md；临时解包目录及生成的主机密钥/配置随后已删除。
- **本次冒烟的边界**：只验证新壳真实冷启动及基础接口；没有登录现役账号、发送真实模型消息或测试图片上传下载、设置持久性、Remote LAN/P2P 真机。cua 截图反复 WINDOW_CHANGED，未完成像素级目检；关闭按钮/后台快捷键没有让自测桌面退出，最终仅定向清理自己启动的桌面 PID，因此不把前台人工关闭/托盘退出算通过。真机可用性仍未宣布全绿。

### 8.3 已知未过关项与自测清单（打包前必须处理）

- **旧断言与金标**：较广的 Flutter 定向 test/theme、test/themes、test/onboarding、settings/search、chat_screen、chat_shell、test/remote 曾为 +980、~44 跳过、-78 失败；主要是仍期待酒馆/伙伴入口的旧文案断言与旧界面 golden 像素快照。报告 workland/reports/fish-shell-flutter-tests.txt。必须确认每条是有意删入口或有意界面变化，逐张目检后更新快照；不能把失败静默删掉或直接当绿，也未跑全仓 1300+ 测试。
- **界面走查**：在有可用截图/前台输入的条件下，从全新 profile 走一遍语言/引导、普通工作聊天首屏、历史会话打开、新建与发送、工具卡/权限提示、Markdown/代码/图片/文件预览、设置保存和重启恢复。当前仅证明进程、壳协议与引擎页面可用。
- **真消息与附件**：使用专用测试配置/账号验证真实回复流、停止生成、断线重连、手机图片/大文件 multipart 和 >16MB 历史；不拿正式用户数据做破坏性测试。
- **Remote 真机**：在隔离版本上验 LAN/P2P 配对、Remote 账户、主机切换、前后台重连与图片；确认直连策略未回归。不启用跨主机 Hive。
- **生命周期**：在有交互桌面的真实前台走清关闭按钮、托盘退出、退出时引擎收尾、更新/重启换版、崩溃恢复，确认无孤儿或误杀引擎。自动回归通过不替代这一项。
- **清理与说明**：对外候选说明中不保留酒馆/伙伴可用暗示；决定旧后端源码/旧包是否另做物理清理，清理时必须连带专用测试与打包清单，勿误删官方引擎或普通聊天/Remote。
- **隔离卫生**：构建脚本可能重写生成插件注册文件；提交实现前审查 git diff，只提交预期源码/测试，不提交 app/build、.dart_tool、日志、本机绝对路径配置或生成物。禁止 git add -A。

### 8.4 自测通过后的发布步骤（当前不执行）

1. 上述界面、真消息/附件、Remote 真机、生命周期验收全部通过，并记录剩余未测范围；未通过就不进入打包。
2. 清理/更新过时断言和金标后重跑受影响的 Flutter 集合、Node 薄壳/Remote 全量相关回归、analyze；固定工具链与字体，不用系统路径里的随手版本。
3. 经用户明确同意才打包：固定 x64 VS 环境调用 tooling/build-desktop.ps1 -Flutter 固定路径 -Out 新标签目录 -NoInstaller；产物放独立新目录，绝不覆盖在用安装。核对实际打印版本、归档含新入口、大小/哈希及仓库卫生。
4. 先保留现役安装/数据备份；用候选独立 profile 实机再验。切换只在明确批准后执行，失败按备份换回；数据不跟源码回滚一起删。本轮没有执行第 3–4 步。

### 8.5 回退与提交边界

- 本方案提交仅含 FORK.md：不改任何可执行文件、不部署、不创建发布包。实现候选仍留在本地工作树供后续自测；工作树有开工前的未提交改动和本轮大批删减，回退需结合备份/分文件审查，不能 reset --hard。
- 官方 DSH 引擎目录不动；临时自测引擎虽以本机已装官方入口运行，但只读写临时 profile 的引擎数据。现役 DSH Go 进程及手机此前修复的旧运行时不受本轮操作影响。
