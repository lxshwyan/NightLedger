<p align="center"><img src="docs/icon.png" width="80" height="80" alt="眠迹图标"></p>

<h1 align="center">眠迹 · NightLedger</h1>

<p align="center"><strong>用 ⌥ Tab 预览 Mac 窗口，查应用卡顿，回看 MacBook 合盖后的耗电与唤醒。</strong></p>

<p align="center">
  <a href="https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg"><strong>下载 3.2.0 测试版 · DMG</strong></a>　 · 　
  <a href="https://github.com/lxshwyan/NightLedger/releases/tag/v3.2.0">版本与校验值</a>　 · 　
  <a href="https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/install-nightledger.zip">AI 安装 Skill</a>
</p>

<p align="center">Apple 芯片 · macOS 14 及以上 · 无需账号 · 数据本地保存 · MIT 开源</p>

[![眠迹的 Option + Tab 窗口切换器，在同一应用的五个独立窗口中选中第三个窗口](docs/screenshots/switch.png)](docs/screenshots/switch.png)

**像 Windows 的 Alt+Tab 一样，直接挑窗口。** 图中是同一应用的五个独立窗口。搜「配图」后，从第一张开始按两次 Tab 就能选中第三张。想知道这个应用占了多少内存，点右下角的「任务管理」。

[安装与更新](#安装与更新) · [窗口与分屏](#窗口与分屏) · [任务管理](#任务管理与性能监控) · [剪贴板](#剪贴板历史) · [合盖耗电](#合盖耗电与后台唤醒) · [电池健康](#耗电日历与电池健康) · [自动化](#场景模式与自动化) · [从源码运行](#从源码运行)

## 安装与更新

1. 下载 [Mac 安装包](https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg)，打开 DMG，把「眠迹」拖入「应用程序」。无需 Xcode。当前安装包仅支持 Apple 芯片，合盖报告和电池功能面向 MacBook。
2. 首次打开，按 **Command + /** 搜索功能。例如输入「蓝牙」「分屏」或「充电」，按回车直达对应页面。只看睡眠报告可以跳过辅助功能和录屏授权。
3. 关闭主窗口后，眠迹会留在菜单栏。想让合盖规则每天运行，在「快捷操作」开启「登录时启动眠迹」。

> **首次打开前请留意**　3.2.0 为测试版，使用本地临时签名，尚未经过 Apple 公证。请核对[发布页](https://github.com/lxshwyan/NightLedger/releases/tag/v3.2.0)的 SHA-256。遇到系统拦截时先确认来源，参考 [Apple 说明](https://support.apple.com/zh-cn/102445)。

**已有旧版？** 在侧边栏点「检查更新」。可选「包含测试版」和「每天自动检查更新」，每日检查默认关闭。下载校验完成后退出眠迹，把新版拖回原位置替换，历史和设置会保留。「眠迹 3 预览」使用独立的数据目录。

<details>
<summary><strong>用 WorkBuddy 或其他 AI 助手安装</strong> · 展开复制指令</summary>

把下面整段复制到能操作这台 Mac 的助手里即可，无需预装技能。下载、安装和首次启动可能需要你确认。

```text
请帮我安装眠迹 NightLedger 3.2.0 测试版（构建 24）。
先确认是 Apple 芯片，系统为 macOS 14 或更高版本。
如果已有眠迹，告诉我安装位置和版本，请勿覆盖。

请用浏览器下载官方安装包
https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg
核对 SHA-256，不匹配就停止。
6099522222c42049a753ba5f80ec82437d76b19aed2ca75bbe0afe4f059c8e84

通过后只读挂载并检查签名完整性，复制到 ~/Applications/眠迹.app。
推出镜像，核对版本并尝试打开。保留系统安全检查，权限由我确认。
最后告诉我安装路径、实际版本和是否启动成功。
```

如需复用，下载 [安装技能 ZIP](https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/install-nightledger.zip)，在 WorkBuddy 的「技能 → 添加技能 → 上传技能」中导入，再新建对话发送「帮我安装眠迹」。仅导入技能不会安装应用。

[查看技能说明](skills/install-nightledger/SKILL.md) · [查看安装脚本](skills/install-nightledger/scripts/install.zsh) · [WorkBuddy 技能说明](https://www.codebuddy.cn/docs/workbuddy/From-Beginner-to-Expert-Guide/Function-Description/Skills-Market)

</details>

## 窗口与分屏

**工具箱 → 窗口布局 → 切换窗口**。将全局快捷键设为 `⌥ Tab`，外观选「缩略图」。按住 Option 连按 Tab 往后选，加 Shift 往前选，Esc 取消。可以选择松手直接切换，或停留在面板中搜索窗口标题、应用名和拼音。

| 窗口布局 | 自定义快捷键 |
| :---: | :---: |
| [![左右半屏、四角分屏、居中、还原及跨屏移动](docs/screenshots/layout.png)](docs/screenshots/layout.png) | [![给切换窗口、任务管理、剪贴板和分屏动作设置全局快捷键](docs/screenshots/keys.png)](docs/screenshots/keys.png) |

- **选具体窗口**　同一应用开的独立窗口可以分开选。浏览器同一窗口内的标签页仍算一个窗口。右键缩略图可最小化、还原、关闭窗口或查看 CPU 与内存。
- **调整外观**　可选窗口标题、应用图标或缩略图。展开「更多设置」调整大小、主题、显示屏幕，以及是否包含隐藏应用、最小化窗口或排除指定应用。
- **一键摆好窗口**　在「工具箱 → 快捷键」点「使用推荐分屏键」。下表是推荐组合，也可以单独录制任务管理、工具箱和四角分屏等动作。

| 按键 | 动作 | 按键 | 动作 |
| --- | --- | --- | --- |
| `⌃⌥ ←` | 左半屏 | `⌃⌥ →` | 右半屏 |
| `⌃⌥ ↑` | 最大化 | `⌃⌥ ↓` | 下一屏幕 |
| `⌃⌥ C` | 居中 | `⌃⌥ R` | 还原位置与尺寸 |

⌃ 是 Control，⌥ 是 Option。如果快捷键没反应，先点「立即切换」。能打开时，检查 AltTab 等应用是否占用了相同按键。

## 任务管理与性能监控

**Mac 卡住了，先找应用。** 从切换面板点「任务管理」，眠迹会按进程编号（PID）定位。下图中五个窗口都属于同一个进程，72 MB 是这个进程的内存估值。

| 任务管理 · 定位应用或进程 | 性能与提醒 · 观察持续占用 |
| :---: | :---: |
| [![按 PID 查找配图预览，显示运行状态、CPU 和内存](docs/screenshots/task.png)](docs/screenshots/task.png) | [![整机 CPU、内存、网速、应用排行和异常提醒阈值](docs/screenshots/performance.png)](docs/screenshots/performance.png) |

- **查卡顿**　在「应用」或「我的进程」中搜名称、拼音或 PID，按 CPU、内存排序，展开子进程或暂停刷新。开启「检测响应」后，连续两次超时的普通应用会置顶。
- **处理进程**　右键可切换应用、在访达中显示、复制 PID 或退出。受保护进程仅供查看。先保存工作，正常退出无效时再考虑强制结束。
- **看菜单栏**　在「工具箱 → 性能与提醒」选择 CPU、内存和网速。整机 CPU 按全机统计，应用以单核 100% 计算，多核占用可能超过 100%。
- **等异常持续再提醒**　设置应用 CPU、内存和持续时间，也可关注反复无响应、内存压力、磁盘不足或放电过快。每项异常半小时内最多提醒一次，不会自动退出应用。

## 剪贴板历史

**工具箱 → 剪贴板 → 开始记录**。默认关闭，只能找回开启之后复制的内容。按 `⌥ V` 搜索，按文字、图片、文件或收藏筛选。

| 记录设置 | 搜索与粘贴 |
| :---: | :--- |
| [![剪贴板历史默认关闭，可设置保留天数](docs/screenshots/clipboard.png)](docs/screenshots/clipboard.png) | 选中条目后，按回车复制或粘贴。用 `Shift + 回车` 取纯文本，`⌘ D` 收藏。支持连续粘贴。 |
| **保留 1、7 或 30 天** | 最多 120 条或 32 MB。收藏不按天数过期，清空时可保留收藏。 |

文件只记录路径，原文件移走或删除后无法从历史恢复。眠迹会跳过部分常见密码管理器，仍可能记录敏感内容。经常复制密钥或客户资料时，建议保持关闭。

## 合盖耗电与后台唤醒

**昨晚唤醒了 70 次，算耗电吗？** 下面两张图来自同一晚。合盖 11 小时 58 分，电量从 68% 降到 66%，平均每小时下降约 0.17 个百分点。70 次后台唤醒估算合计 6 分 14 秒。

| 今日概览 · 昨晚与近七晚 | 睡眠报告 · 哪段时间掉电最多 |
| :---: | :---: |
| [![近七晚合盖耗电趋势和蓝牙关闭恢复时间](docs/screenshots/home.png)](docs/screenshots/home.png) | [![电量曲线、后台唤醒、无线标记与掉电高峰](docs/screenshots/sleep.png)](docs/screenshots/sleep.png) |

1. **合盖前**　打开「合盖检查」，看谁在请求保持唤醒，检查运行中的应用、USB 和蓝牙设备。需要第二天对照时，可选「保存合盖快照」。
2. **开盖后**　从「今日概览」进入睡眠报告。在「整段」「掉电高峰」「最后约 2 小时」间切换，点「查看活动」查看对应时段的电源请求。
3. **找重复线索**　在「睡眠分析 → 后台活动」搜索进程、筛选新请求。再到「深度分析 → 活动排行」看它在多少个重点夜晚出现过。

> 电源请求只提供排查线索，无法换算成某个应用消耗的电量。无线唤醒标记也无法区分 Wi-Fi、蓝牙或具体设备。要确认蓝牙规则是否执行，请看「深度分析 → 规则报告」。

**没有报告？** 用电池供电，合盖进入睡眠至少一分钟，再完整唤醒并刷新。只关显示器、接电开始睡眠或缺少完整睡眠边界时，可能没有报告。已经轮换且从未归档的日志无法补回。

## 耗电日历与电池健康

| 近 30 天耗电日历 | 电池健康、提醒与充电记录 |
| :---: | :---: |
| [![耗电日历用橙色标出值得回看的夜晚，点日期查看报告](docs/screenshots/calendar.png)](docs/screenshots/calendar.png) | [![电池最大容量、循环次数、低电量和充电目标提醒](docs/screenshots/battery.png)](docs/screenshots/battery.png) |

- **哪几晚掉得快？** 点日历日期回看报告。橙色表示掉电达到 5 个百分点或速度偏快，横线表示缺少记录。日历按醒来日期统计，历史记录按合盖日期筛选。
- **关蓝牙有没有改善？** 从首页「排查耗电」一次只改一个条件，跟踪最多七晚。历史记录可分页、备注、对比两次合盖。睡眠周报可比较前后两周，也可按蓝牙或 UU 远程状态比较多晚的每小时掉电和唤醒中位数。
- **电池还健康吗？** 查看最大容量、循环次数、近 30 / 90 / 365 天趋势和最近 30 段充电记录。可查看电池充入功率，并根据可用样本估算剩余使用时间和充电速度。
- **充到 80% 提醒我**　在「电池与提醒」选好目标并打开开关。也支持低电量、合盖掉电提醒和开盖睡眠简报。实际充电由 macOS 控制，眠迹不会自动断充。

多晚对比会排除中途接电、电量回升及不符合夜间时长条件的记录。同一醒来日期只取条件明确的最长一段，缺少标记的夜晚不会被当成对照组。一次对比无法证明因果关系。

## 场景模式与自动化

| 场景模式 | 启用与恢复 |
| :---: | :--- |
| [![睡眠、通勤、办公、远程、省电与自定义六种场景](docs/screenshots/scenes.png)](docs/screenshots/scenes.png) | 先选场景，核对勾选项和持续时间，再点「启用场景」。未选的规则会暂停，到期或点「结束并恢复」后回到原设置。 |
| **睡眠 · 通勤 · 办公 · 远程 · 省电 · 自定义** | 菜单栏也可以切换场景、查看规则结果或临时保持唤醒。 |

| 需要做什么 | 打开哪里 | 生效条件 |
| --- | --- | --- |
| 合盖关蓝牙，开盖恢复 | 自动化规则 → 合盖蓝牙 | 使用电池合盖睡眠时尝试关闭。默认关闭，依赖 macOS 非公开接口，兼容性可能变化 |
| 合盖暂时断网 | 自动化规则 → 合盖 Wi-Fi | 可能中断下载、同步和远程访问。远程场景会暂停这条规则 |
| 下载期间保持唤醒 | 快捷操作 → 限时保持唤醒 | 可提前结束或拔电后结束。需要熄屏时点「关闭显示器」 |
| 某个应用运行时防休眠 | 自动化规则 → 应用防休眠 | 接电时按运行中或仅在前台触发，可暂停一小时 |
| 编译期间防休眠 | 自动化规则 → 编译防休眠 | 接电时每 15 秒检查部分构建进程。短任务可能漏检 |

防休眠用于开盖时避免闲置睡眠，无法保证合盖后继续下载或远程访问。蓝牙和 Wi-Fi 只尝试恢复由眠迹关闭的连接。「规则报告」可查看近 8 天的结果，区分蓝牙「已恢复」和开盖时「已开启」。执行记录只能说明当时的状态。

## 权限与隐私

| 功能 | 需要什么 |
| --- | --- |
| 睡眠报告、基础 CPU 与内存读数 | 无需辅助功能或屏幕录制 |
| 选择具体窗口、分屏、检测应用响应、自动粘贴 | 按需允许辅助功能。自动粘贴还需要可用的目标应用 |
| 窗口缩略图 | 另需屏幕录制。仅在面板打开时读取画面，不保存缩略图 |
| 电量、睡眠简报、性能提醒 | 允许通知，并打开对应提醒 |

更新后若窗口切换或分屏失效，请先核对授权对应的是当前安装版本。手动或自动检查更新时会向 GitHub 查询版本，不上传电池、进程或睡眠记录。

- **分享一次报告**　「复制摘要」只含合盖时长、电量变化和唤醒次数。「深度分析 → 导出诊断」只含版本和汇总次数。
- **保留完整历史**　报告与备注保存在 `~/Library/Application Support/app.nightledger.desktop/History/`。历史页导出的 JSON 可能包含时间、进程名和备注，公开前请检查。
- **核对规则**　本机偏好设置保留最近 8 天内最多 512 条执行记录。开发者可用 `python3 scripts/verify_week.py` 在本机对照日志和归档，无需上传原始数据。

## 从源码运行

需要 macOS 14 或更高版本、Xcode 和 Swift 5.9 或更高版本。在项目根目录执行以下命令。

```sh
./build.sh
open "dist/眠迹.app"
```

构建脚本会生成带图标的应用包并使用本机 ad hoc 签名。运行 `./package.sh` 可在 `dist/downloads/` 生成经过挂载检查的 DMG 和校验文件。

使用完整 Xcode 运行测试。以下命令假设 Xcode 安装在默认位置。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

[核心解析与归档](Sources/LedgerCore/) · [界面与系统适配](Sources/NightLedger/) · [MIT 许可证](LICENSE)

欢迎通过 [GitHub Issues](https://github.com/lxshwyan/NightLedger/issues) 提交复现步骤或虚构日志样例。请勿附上未经处理的个人日志。

[GitHub](https://github.com/lxshwyan/NightLedger) · [Gitee](https://gitee.com/lxsh_wyan/night-ledger) · [下载与版本说明](https://github.com/lxshwyan/NightLedger/releases/tag/v3.2.0)
