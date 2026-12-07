# FocusFlow V1.0.0 · Windows 首个正式版本

FocusFlow 把收集、计划、专注执行和回顾放在同一个桌面应用里。

- 计划与日历、重复和截止规则、四象限、收集箱与全局快记。
- 中文智能录入和手动表单；新建及编辑计划均可选填和修改四象限。
- 专注计时、迷你计时窗、倒数日、计划提醒与近期提醒回查。
- 本地数据、备份与恢复、可选 WebDAV 及受控的本机 MCP。

## Windows 兼容性

- **最低发布要求（安装版 / 便携版相同）：** Windows 10 **22H2（Build 19045）x64**，或 Windows 11 **21H2（Build 22000）及以上 x64**。应用只发布 Intel / AMD x64 构建。
- **实测通过：** Windows 11 25H2 x64（Build 26200.8246），安装、启动、卸载与便携版启动。Windows 10 22H2 及其他 Windows 11 x64 版本为理论兼容，未逐版实测。
- **不支持：** Windows 7 / 8 / 8.1、32 位 x86 Windows、Windows 10 ARM64。Windows 10 22H2 之前不列入支持范围。Windows 11 ARM64 可能通过 x64 模拟运行，未实测、不列入正式支持；无原生 ARM64 版。
- **依赖和权限：** 附带 VC++ 应用本地 DLL，使用系统自带 UCRT 和 SQLite；正常运行无需额外安装运行库或开发工具。安装、便携均不需管理员权限，须使用当前用户可写目录。便携版务必完整解压。

## 下载

- `FocusFlow-1.0.0-Windows-x64-Setup.exe`：安装版。
- `FocusFlow-1.0.0-Windows-x64-Portable.zip`：全量解压，双击 `FocusFlow.exe`。
- `FocusFlow-1.0.0-Source.zip`：完整构建源码与许可证。
- `SHA256SUMS.txt`：下载校验值。

安装版与便携版默认使用独立数据目录，不会接管旧版本数据。应用完全退出后不会继续发送提醒。MCP 恢复未开放；Android 安装包及 Android/Windows 同步验收不在本次发布范围内。Windows 安装包及应用目前未做 Authenticode 签名；系统可能显示“未知发布者”。请从维护者确认的发布位置下载并核对 SHA-256。
