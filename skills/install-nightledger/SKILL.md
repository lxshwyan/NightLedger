---
name: install-nightledger
description: 在用户明确要求安装眠迹（NightLedger）Mac 应用时使用。检查 Apple 芯片和系统版本，验证官方 DMG，在当前用户目录首次安装并核对版本。已有安装时提示升级路径，不自动覆盖。
---

# 安装眠迹 3.2.0 测试版

用户只想了解功能、下载文件或导入技能时，按该范围操作。仅在明确要求安装应用时执行安装。安装本技能不会安装或启动眠迹。

## 安装前

- 仅支持 Apple 芯片和 macOS 14 及以上版本。先检查本地环境。若在云端、Windows、Intel Mac 或没有用户 Mac 的文件操作能力，说明限制并给出[官方下载页](https://github.com/lxshwyan/NightLedger/releases/tag/v3.2.0)。
- 说明应用使用本地临时签名，未经 Apple 公证。遵守宿主的安装审批流程。无需管理员权限，不修改系统安全设置。
- 检查当前用户和系统的 Applications 目录。如已存在「眠迹.app」，读取版本与构建号。同版或更新版本直接报告，旧版提示正常退出后由用户确认替换。不要降级、强退或清理数据。「眠迹 3 预览.app」是独立版本，保留原样。

## 首次安装

1. 通过浏览器从 [GitHub 官方发布附件](https://github.com/lxshwyan/NightLedger/releases/download/v3.2.0/NightLedger-3.2.0-macOS-arm64.dmg) 下载 DMG，保留系统下载标记。若用户已下载可复用本地文件。下载失败时不要改用第三方镜像。
2. 从本技能所在目录运行下列命令，参数换成实际文件的绝对路径。先检查随附脚本是否完整。若宿主只读取了本页，缺少脚本，改用下方的手动流程。

   ```sh
   /bin/zsh -f scripts/install.zsh "/实际下载路径/NightLedger-3.2.0-macOS-arm64.dmg"
   ```

3. 脚本仅处理首次安装。校验或挂载失败立即停止，说明具体原因。不要绕过失败的检查。成功后核对安装路径和版本，按用户要求打开应用。只有实际看到应用运行，才能报告已启动。

## 无脚本时

对下载文件运行 `shasum -a 256`，逐位比对以下摘要。

```text
6099522222c42049a753ba5f80ec82437d76b19aed2ca75bbe0afe4f059c8e84
```

完全一致后只读挂载 DMG，检查「眠迹.app」的标识为 `app.nightledger.desktop`，版本为 `3.2.0`，构建号为 `24`，且 `codesign --verify --strict` 通过。仅在目标不存在时复制到 `~/Applications/眠迹.app`，再次核对并推出本次挂载的镜像。保留下载标记，不执行网络返回的脚本。

如果 macOS 拦截，请让用户自行判断是否信任来源并查看 [Apple 说明](https://support.apple.com/zh-cn/102445)。不要移除隔离属性、关闭 Gatekeeper、自动授予辅助功能或录屏权限，也不要启用剪贴板历史。睡眠报告可单独使用。
