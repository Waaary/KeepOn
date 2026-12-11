# KeepOn

给长跑的 Agent 任务留一口气。macOS 菜单栏小工具：**合盖不失联、到条件自动放手、已经撑了多久一眼看到**。

它不是「一键永不睡眠」。默认只拦空闲睡眠，只有你打开合盖保活时才动系统休眠开关，而且温度、电量、时长三道闸门随时能把机器放回来。

![菜单栏面板](web/assets/panel.png)

## 四个需求，四个答案

| 需求 | 做法 |
| --- | --- |
| 用 Agent 做任务时别断 | `IOPMAssertionCreateWithName` 持 `PreventUserIdleSystemSleep`，名字是 `KeepOn - Agent task running`（ASCII，中文名在 `pmset` 里会显示成空） |
| 合盖后仍联网 | 合盖模式写 `pmset -a disablesleep 1`（合盖也不睡）；关掉即复位 |
| 只在用某个 App 时保活 | `keepon-hook` 写会话心跳，App 读心跳判断 Agent 是否在干活，空闲超宽限期自动放开 |
| 提示已保持多久 | 菜单栏秒表 + 面板大字计时 + 距上次睡眠 / 本次开机 / 是否被打断 |
| 合盖后内容别晾着 | 合盖即熄屏，默认同时锁屏（可在设置/引导里关，只熄屏不锁屏） |

## 三道闸门（和「永不睡眠」类工具的核心差别）

- **时长**：**默认不限**（引导里可以选 1/2/4/8/12 小时），选了上限就到点放开。
- **电量**：低于阈值（默认 20%）且没接电源就停；合盖模式必须接电源，拔电立刻降级。
- **温度**：`ProcessInfo.thermalState` 到 `serious` / `critical` 立即停，并响一声。

闸门拒绝时面板顶部会用黄色横幅写清原因，不静默失败。

## 首次启动的引导

第一次打开会走五页引导：欢迎 → 场景 → **选默认时长（默认「不限」）** → **合盖后是否锁屏（默认锁）** → 授权。之后可以在「设置 → 关于 → 重新查看引导」再看一遍。

- 时长、锁屏两个选择直接写进设置，不是纯展示页。
- 最后一步的「去授权」会真的弹系统密码框；也可以先跳过。
- 关掉窗口也算看过，不会每次启动都弹。

## 合盖之后做了什么

合盖保活期间，检测到盖子合上（`AppleClamshellState` 由 No 变 Yes）：

1. `ScreenLock.lock()` 调 `login.framework` 的 `SACLockScreenImmediate` 锁屏（走系统自带入口，不需要辅助功能权限）；失败退到启动屏保。
2. `pmset displaysleepnow` 熄屏——只关显示，进程和网络照跑。
3. 开盖后屏幕亮起停在锁屏页，输密码才回桌面；面板会提示「已开盖」。

「合盖后锁定屏幕」默认开启，关掉就只熄屏不锁屏。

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
- `pmset -g log` 在 GUI 进程里偶尔返回空（输出约 4 MB，非 TTY 时不稳定），所以只在启动和唤醒时解析一次；断言列表改走 `IOPMCopyAssertionsByProcess`，不依赖 `pmset -g assertions` 的文本输出。

## Git 提交

按功能分批提交，用 `git log --oneline` 能看到完整演进：

```
chore: 初始化 KeepOn 工程与打包脚本
feat(core): 保活状态机、三重闸门与免密授权
feat(ui): 菜单栏计时面板与设置页
feat: 免密通道实测命令与预览窗口
feat(icon): 生成 KeepOn 应用图标
polish(ui): 设置页改用 Stepper，预览可指定分页
```
