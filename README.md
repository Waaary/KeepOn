# KeepOn

给长跑的 Agent 任务留一口气。macOS 菜单栏小工具：**合盖不失联、到条件自动放手、已经撑了多久一眼看到**。

它不是「一键永不睡眠」。默认只拦空闲睡眠，只有你打开合盖保活时才动系统休眠开关，而且温度、电量、时长三道闸门随时能把机器放回来。

![菜单栏面板](web/assets/panel.png)

## 核心功能

| 需求 | 做法 |
| --- | --- |
| 用 Agent 做任务时别断 | `IOPMAssertionCreateWithName` 持 `PreventUserIdleSystemSleep`，名字是 `KeepOn - Agent task running`（ASCII，中文名在 `pmset` 里会显示成空） |
| 合盖后仍联网 | 合盖模式写 `pmset -a disablesleep 1`（合盖也不睡）；关掉即复位 |
| 只在用某个 App 时保活 | 「按 App」规则：盯住的 App 一启动就自动保活，全部退出自动放开；另有 `keepon-hook` 心跳判断 Agent 是否在干活 |
| 提示已保持多久 | 菜单栏秒表 + 面板大字计时 + 距上次睡眠 / 本次开机 / 是否被打断 |
| 合盖后内容别晾着 | 合盖即熄屏，默认同时锁屏（可在设置/引导里关，只熄屏不锁屏） |
| 只在大文件下载时守着 | 「下载时保活」：网卡持续下行 > 400 KB/s 就自动开始，掉速 20 秒后放开 |

## 三道闸门（和「永不睡眠」类工具的核心差别）

- **时长**：**默认不限**。面板上按 时/分/秒 选本次时长（或点常用档位），设置里改的是默认值；选了上限就到点放开并响一声。
- **电量**：低于阈值（默认 20%）且没接电源就停；合盖模式必须接电源，拔电后结束保活。普通模式也可选择仅在接电时运行。
- **温度**：`ProcessInfo.thermalState` 到 `serious` / `critical` 立即停，并响一声。

不满足开启条件时面板会提示原因。合盖保活需先完成授权；开启前选择模式，运行中也可以切换，保留原计时和触发来源。

## 本次时长：点档位就开

面板上摆着七档：`∞ / 5 分 / 15 分 / 30 分 / 1 / 2 / 4 小时`（参考 Amphetamine 的一键会话）。

- **点一下立刻开始**；运行中点档位会从现在重新计时并转为手动保活，模式不变，无需先解除防休眠断言。
- 要更细就用下面的 **时 / 分 / 秒** 三个拨盘，最细到秒，再用主按钮开始。
- 开始后显示剩余倒计时，到点无条件放开并响一声。
- 面板上的选择只影响这一次，不写回设置；「设置 → 保活条件 → 默认本次时长」管的是下次的默认值。
- 手动停止或到期时，当前命中的自动规则暂停，直到相应触发条件消失后才能再次启动。

## 按 App 保活

「设置 → 自动化」里维护规则：可以「从运行中的 App 添加」，也可以「选择应用…」直接挑一个 `.app`。规则按 bundle id 记，App 改名不丢。

- 规则里的 App 启动（`NSWorkspace.didLaunchApplication` + 每 3 秒轮询兜底）就自动开始保活，全部退出就自动放开。
- 只管自己触发的那一次：手动开的、Agent 触发的不受规则影响。
- 「触发时直接用合盖保活」打开后，规则触发直接进合盖模式（需要接电源和授权）。
- **下载时保活**（同一个分页）：每 2 秒采样一次网卡收发字节，连续两拍下行超过 400 KB/s 就自动开始，掉速 20 秒后放开。它看的是网卡流量，局域网拷贝、云盘同步也会算进来——这是采样近似，不是系统级下载 API。

## 首次启动的引导

第一次打开会走六页引导，**一页一个图 + 一句标题 + 一句说明**，不再堆段落：

1. 菜单栏入口 → 2. 合盖运行条件 → 3. **选默认时长（默认「不限」）** → 4. **合盖后锁不锁屏（默认锁）** → 5. **选择 App** → 6. 可选授权。

之后可以在「设置 → 关于 → 重新查看引导」再看一遍。

- 时长、锁屏、按 App 三个选择直接写进设置，不是纯展示页。
- 最后一步的「去授权」会真的弹系统密码框；也可以先跳过。
- 关掉窗口也算看过，不会每次启动都弹。

## 合盖之后做了什么

合盖保活期间，检测到盖子合上（`AppleClamshellState` 由 No 变 Yes）：

1. `ScreenLock.lock()` 调 `login.framework` 的 `SACLockScreenImmediate` 锁屏（走系统自带入口，不需要辅助功能权限）；失败退到启动屏保。
2. `pmset displaysleepnow` 熄屏——只关显示，进程和网络照跑。
3. 开盖后是否需要解锁取决于锁屏是否成功及系统安全设置。

「合盖后锁定屏幕」默认开启，关掉就只熄屏不锁屏。

不合盖时也有独立开关「允许显示器睡眠」：默认允许（屏幕按系统设置黑掉，省电），关掉就额外持一根 `PreventUserIdleDisplaySleep` 断言让屏幕常亮。

## 工作方式

1. **断言层**：持防休眠断言，停止时立即释放，退出时兜底释放。
2. **提权层**：只在必要的一条命令上免密。授权写入 `/private/etc/sudoers.d/keepon-<uid>`：

   ```
   <user> ALL=(root) NOPASSWD: NOSETENV: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
   ```

   写入前 `visudo -c -f` 校验、属主 `root:wheel`、权限 `0440`，整体检查失败自动删除回滚。卸载 App 前在「设置 → 授权 → 撤销授权」清掉。
3. **回读层**：电量走 IOPS，合盖走 `IOPMrootDomain` 的 `AppleClamshellState`，睡眠开关解析 `pmset -g`，睡眠时间解析 `pmset -g log`（启动时解析一次，之后靠 `NSWorkspace.willSleep/didWake` 实时更新）。

## 目录

```
Sources/
  KeepOnApp.swift      @main + MenuBarExtra + AppDelegate（退出时复位）
  PowerKeeper.swift    状态机：持锁 / 闸门 / 合盖降级 / 计时 / 睡眠事件
  SystemProbe.swift    电量、合盖、热压力、睡眠开关、断言列表（IOKit）
  Privilege.swift      sudoers 白名单的检查/安装/撤销
  AgentBridge.swift    读 keepon-hook 写的会话心跳
  AppWatcher.swift     按 App 保活：列出前台 App、判断某个 bundle id 是否在跑、读 .app 信息
  ScreenLock.swift     login.framework 锁屏 + 屏保兜底
  AppSettings.swift    偏好（UserDefaults）
  LoginItem.swift      LaunchAgent 开机自启
  SelfTest.swift       --selftest / --powertest
  PreviewWindow.swift  开发用：把面板放进普通窗口截图
  PanelView.swift / SettingsView.swift / DesignSystem.swift
Resources/Info.plist   LSUIElement = 菜单栏应用
scripts/
  build.sh             编译 + 组 bundle + ad-hoc 签名
  install-privilege.sh 提权安装（root，visudo 校验，失败回滚）
  uninstall-privilege.sh
  keepon-hook          Agent 心跳写入器
  make-icon.swift      把方图裁成 824/1024 squircle，生成透明边距
web/index.html         项目介绍网页
```

## 构建与运行

需要 Command Line Tools（本机实测 Swift 6.2.4，无完整 Xcode）。

```bash
bash scripts/build.sh          # 产出 dist/KeepOn.app
open dist/KeepOn.app           # 菜单栏出现闪电图标
```

自检（打印真实系统读数，不用猜）：

```bash
./dist/KeepOn.app/Contents/MacOS/KeepOn --selftest    # 电量/合盖/温度/断言建与放
./dist/KeepOn.app/Contents/MacOS/KeepOn --powertest   # 真写一次 disablesleep 再复位
./dist/KeepOn.app/Contents/MacOS/KeepOn --locktest    # 真锁一次屏（需要密码解锁）
```

预览与截图（开发用）：`--preview [--idle] [--demo]`、`--preview-settings --tab=0..4 [--candidates]`、`--preview-onboarding --onboard-step=0..5`。`--demo` 只为截图临时塞一条规则和 1 小时 2 分 5 秒的默认时长，截完记得清掉。

本机实测结果：

```
✅ 电量读取：16% · 接电源 · 充电中
✅ 屏幕盖状态可读：打开
✅ 上次睡眠时间：2026-12-10 23:05:35 +0800
✅ 创建防休眠断言：result=0
✅ 断言已被系统登记
✅ 释放断言
```

跑过 `--powertest` 之后，`pmset -g` 会回到 `SleepDisabled 0`，不留状态。

**没有验证到的**：真正把盖子合上那一刻的表现。这一步物理上需要人手合盖，脚本验不了；能验的相邻环节（合盖状态读取、提权写入与回读、断言建与放、四道闸门）都已实测通过。

## 接上 Agent（可选）

`keepon-hook <session_id> <event>` 每次写一行 `时间戳 事件` 到 `~/Library/Application Support/KeepOn/sessions/<id>`。在 Claude Code 的 hooks 里挂上：

```json
{
  "hooks": {
    "PreToolUse": [{ "matcher": "*", "hooks": [{ "type": "command",
      "command": "/Applications/KeepOn.app/Contents/Resources/keepon-hook $CLAUDE_SESSION_ID tool" }] }],
    "Stop": [{ "matcher": "*", "hooks": [{ "type": "command",
      "command": "/Applications/KeepOn.app/Contents/Resources/keepon-hook $CLAUDE_SESSION_ID stop" }] }]
  }
}
```

然后在设置 → 通用里打开「检测到 Agent 任务时自动开始」。没挂 hook 也能用，只是要手动点。

## 已知限制

- 本地 ad-hoc 签名，没有公证：首次打开要右键 → 打开。
- 强制关机/崩溃可能残留 `SleepDisabled = 1`，下次启动面板会提示，可在设置里复位。
- 合盖保活要求接电源；电池模式下只做防空闲睡眠。
- 没有自动更新、没有账号、没有云同步。
- 「下载时保活」是网卡流量采样（2 秒一次），阈值 400 KB/s；不是系统级下载事件，局域网大文件拷贝也会触发。
- `pmset -g log` 在 GUI 进程里偶尔返回空（输出约 4 MB，非 TTY 时不稳定），所以只在启动和唤醒时解析一次；断言列表改走 `IOPMCopyAssertionsByProcess`，不依赖 `pmset -g assertions` 的文本输出。

## Git 与版本迭代

仓库：`git@github.com:Waaary/KeepOn.git`（私有）。`main` 跟着最新版本走，每次发版打一个 `vX.Y.Z` 标签，随时能按标签回滚。

```bash
bash scripts/release.sh 1.2.1 "修一处文案"   # 改版本号 → 编译 → 自检 → 打包 → 提交 → 打 tag → 推送
```

手工流程也一样：`git add -A && git commit && git tag -f vX.Y.Z && git push origin main --tags`。

出问题回到某个版本：

```bash
git checkout v1.1.0                 # 只看，不动 main
git switch main && git revert <sha> # 在 main 上反向提交，保留历史
git reset --hard v1.2.0             # 本地推倒重来（慎用，会丢未提交改动）
```

已打的标签：`v1.0.0`（首个可用版）、`v1.1.0`（合盖锁屏 + 默认不限 + 五页引导）、`v1.2.0`（本次时长 / 按 App / 新图标 / 官网改版）、`v1.3.0`（一键档位 / 允许熄屏 / 下载时保活 / 图文引导）。

## Git 提交

按功能分批提交，用 `git log --oneline` 能看到完整演进：

```
feat: 合盖后熄屏+锁屏、默认不限时长、五页首次引导
feat: 本次时长精确到秒、按 App 保活、六页引导、新图标与官网改版
feat: 一键档位、允许熄屏、下载时保活、引导图文化
chore: 初始化 KeepOn 工程与打包脚本
feat(core): 保活状态机、三重闸门与免密授权
feat(ui): 菜单栏计时面板与设置页
feat: 免密通道实测命令与预览窗口
feat(icon): 生成 KeepOn 应用图标
polish(ui): 设置页改用 Stepper，预览可指定分页
```
