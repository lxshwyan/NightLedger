# 眠迹 · NightLedger

早上打开 MacBook，昨晚合盖后掉了多少电？眠迹把系统电源日志整理成睡眠报告，让你回看电量、后台唤醒和当时的电源请求。无需账号，报告和备注保存在本机。

**[下载 3.2.0 测试版 · Mac 安装包](https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg)**　[版本说明与校验值](https://github.com/lxshwyan/NightLedger/releases/tag/v3.2.0)　[安装技能 ZIP](https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/install-nightledger.zip)

适用于 **Apple 芯片（M 系列）和 macOS 14 及以上**。无需 Xcode。此测试版使用本地临时签名，未经 Apple 公证。若 macOS 拦截，请先确认来源，再参考 [Apple 说明](https://support.apple.com/zh-cn/102445)。

## 让 AI 帮你安装

复制下方整段到 WorkBuddy 或其他能操作这台 Mac 的 AI 助手。无需预装技能。助手可能需要你确认下载、安装或首次启动。

```text
请在这台 Mac 上安装眠迹 NightLedger 3.2.0 测试版（构建 24）。先确认是 Apple 芯片和 macOS 14 以上（含 14）。已有眠迹就告诉我版本，别覆盖。
请用浏览器下载 https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg
核对 SHA-256 为 6099522222c42049a753ba5f80ec82437d76b19aed2ca75bbe0afe4f059c8e84，不符就停止。只读挂载并检查签名完整性，复制到 ~/Applications/眠迹.app，推出镜像，核对版本并打开。保留系统安全检查，权限由我自己确认。
```

**想重复使用这个技能？** 下载上方的技能 ZIP，在 WorkBuddy 的「技能」中选择「添加技能 → 上传技能」，导入后新建对话并发送「帮我安装眠迹」。导入技能本身不会安装应用。[查看技能与脚本](skills/install-nightledger/SKILL.md) · [WorkBuddy 技能说明](https://www.codebuddy.cn/docs/workbuddy/From-Beginner-to-Expert-Guide/Function-Description/Skills-Market)

## 手动安装或升级

打开 DMG，将「眠迹」拖进「应用程序」。升级前先退出眠迹，替换原位置的应用，保留本机历史和设置。单独安装过的「眠迹 3 预览」使用独立数据目录。更新后若缩略图或分屏不可用，请检查系统设置中的录屏和辅助功能权限是否对应当前安装版本。

## 第一次使用

打开「今日概览」查看上次合盖的电量变化、唤醒次数和近七晚趋势。没有报告时，先用「合盖检查」看看哪些应用在请求保持唤醒。用电池供电，合盖进入睡眠至少一分钟，再开盖查看报告。自动化规则需要眠迹运行，关闭窗口后它会留在菜单栏。

## 你能看到什么

- **睡眠报告**按一次完整合盖展示起止电量、睡眠时长、后台唤醒和电量曲线。
- **合盖活动**列出日志里的应用、进程和电源请求。这些信息能提供排查线索，无法精确分摊每个应用的耗电。
- **历史与对比**支持按日期筛选、分页、给记录加备注、两条记录并排查看，以及按合盖时的蓝牙或 UU 远程状态比较多晚的中位数。没有标记的夜晚不会被当成对照组。
- **电池与自动化**提供电量提醒、电池健康信息、限时保持唤醒和按应用设置的唤醒规则。可选的合盖蓝牙和 Wi-Fi 规则只会尝试恢复由眠迹关闭的连接。蓝牙记录会区分主动恢复和开盖时已开启。
- **任务管理**按应用或进程查看 CPU、内存和运行状态，支持搜索和退出应用。
- **工具箱**提供窗口缩略图切换、分屏还原、自定义快捷键和性能提醒。剪贴板历史默认关闭，可按需开启。

## 从源码运行

需要装有 Xcode 和 Swift 5.9 或更高版本的 Mac，系统最低为 macOS 14。合盖和电池相关功能面向带内置电池的 MacBook。

在项目目录执行以下命令。

```sh
./build.sh
open "dist/眠迹.app"
```

构建脚本会生成包含图标的应用包，并使用本机 ad hoc 签名。执行 `./package.sh` 可在 `dist/downloads/` 生成经过挂载检查的 DMG 和校验文件。

运行测试时需使用完整 Xcode 的开发工具。如果 Xcode 装在默认位置，可以使用以下命令。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

## 数据和限制

- 每天自动检查更新默认关闭。手动检查或启用自动检查后，眠迹向 GitHub 查询公开版本，按需下载安装包，不上传电池、进程或睡眠记录。测试版默认包含测试渠道，可在更新面板关闭。
- 为了核对规则，应用在本机偏好设置中保留执行时间、规则类型和结果。每次写入时只保留最近八天内最多 512 条。开发者可用 `python3 scripts/verify_week.py` 在本机对照系统日志和归档，无须上传原始数据。
- 仅整理从电池供电开始、有明确合盖与完整唤醒边界且持续至少一分钟的记录。系统已经轮换、且从未被眠迹归档的日志无法补回。
- 应用会将报告和备注写入 `~/Library/Application Support/app.nightledger.desktop/History/`。从历史页导出的 JSON 含时间、进程名称和手写备注，分享前请检查。
- 蓝牙规则默认关闭，依赖 macOS 的非公开蓝牙接口，兼容性会随系统而变化。可以单独使用报告功能。日志中的无线唤醒标记不能区分 Wi-Fi 和蓝牙。
- 一次对比无法证明因果关系。多晚对比排除中途接电、电量回升及不满足夜间时长条件的记录，同一醒来日期只取条件明确的最长一段。

核心解析、归档和比较逻辑在 `Sources/LedgerCore/`，界面与系统适配在 `Sources/NightLedger/`。欢迎用可复现的步骤或**虚构的日志样例**提交问题。

## 许可证

[MIT](LICENSE)
