# 眠迹 · NightLedger

早上打开 MacBook，昨晚合盖后掉了多少电？眠迹把系统电源日志整理成睡眠报告，让你回看电量、后台唤醒和当时的电源请求。无需账号，报告和备注保存在本机。

## 下载安装

**[下载眠迹 1.6.0 测试版（DMG）](https://github.com/lxshwyan/NightLedger/releases/download/v1.6.0/NightLedger-1.6.0-macOS-arm64.dmg)** · [版本说明与 SHA-256 校验值](https://github.com/lxshwyan/NightLedger/releases/tag/v1.6.0)

适用于 **Apple 芯片（M 系列）、macOS 14 或更高版本**。打开 DMG，把「眠迹」拖到「应用程序」，无需安装 Xcode。本次未提供 Intel 安装包。

此测试版仅使用本机 ad hoc 签名，未经 Apple 公证。macOS 首次打开时可能会拦截；请按自己的安全要求决定是否试用。详见 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

## 你能看到什么

- **睡眠报告**按一次完整合盖展示起止电量、睡眠时长、后台唤醒和电量曲线。
- **合盖活动**列出日志里的应用、进程和电源请求。这些信息能提供排查线索，无法精确分摊每个应用的耗电。
- **历史与对比**支持按日期筛选、分页、给记录加备注、两条记录并排查看，以及按合盖时的蓝牙或 UU 远程状态比较多晚的中位数。没有标记的夜晚不会被当成对照组。
- **电池与自动化**提供电量提醒、电池健康信息、限时保持唤醒和按应用设置的唤醒规则。可选的合盖蓝牙规则会尝试恢复由眠迹关闭的蓝牙。

## 从源码运行

需要装有 Xcode 和 Swift 5.9 或更高版本的 Mac，系统最低为 macOS 14。合盖和电池相关功能面向带内置电池的 MacBook。

在项目目录执行以下命令。

```sh
./build.sh
open "dist/眠迹.app"
```

构建脚本会生成包含图标的应用包，并使用本机 ad hoc 签名。

运行测试时需使用完整 Xcode 的开发工具。如果 Xcode 装在默认位置，可以使用以下命令。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

## 数据和限制

- 仅整理从电池供电开始、有明确合盖与完整唤醒边界且持续至少一分钟的记录。系统已经轮换、且从未被眠迹归档的日志无法补回。
- 应用会将报告和备注写入 `~/Library/Application Support/app.nightledger.desktop/History/`。从历史页导出的 JSON 含时间、进程名称和手写备注，分享前请检查。
- 蓝牙规则默认关闭，依赖 macOS 的非公开蓝牙接口，兼容性会随系统而变化。可以单独使用报告功能。日志中的无线唤醒标记不能区分 Wi-Fi 和蓝牙。
- 一次对比无法证明因果关系。多晚对比排除中途接电、电量回升及不满足夜间时长条件的记录，同一醒来日期只取条件明确的最长一段。

核心解析、归档和比较逻辑在 `Sources/LedgerCore/`，界面与系统适配在 `Sources/NightLedger/`。欢迎用可复现的步骤或**虚构的日志样例**提交问题。

## 许可证

[MIT](LICENSE)
