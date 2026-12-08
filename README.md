# FocusFlow V1.0.1

FocusFlow 是面向个人的 Windows 桌面时间管理应用。用收集箱记下临时想法，把要做的事排进日历，再用专注计时执行和回顾。

![FocusFlow 首页](docs/screenshots/windows/01-home.png)
![FocusFlow 周视图](docs/screenshots/windows/02-week.png)

实拍图来自 Windows R2 验收构建，使用合成演示数据；标题栏标识与正式版有差异。

## 下载与启动

- **安装版**：运行 `FocusFlow-1.0.1-Windows-x64-Setup.exe`，可选择安装位置。安装后从开始菜单运行；桌面快捷方式可选。
- **便携版**：将 `FocusFlow-1.0.1-Windows-x64-Portable.zip` 完整解压到可写目录，双击 `FocusFlow.exe`。保留旁边的 DLL、`data` 目录和 `portable.flag`。

## Windows 系统要求

安装版与便携版使用同一套 **x64（Intel/AMD）** 程序，系统要求相同。发布说明采用的最低版本是 **Windows 10 22H2（Build 19045）**；Windows 11 的最低列入版本是 **21H2（Build 22000）**。这两条是静态核对后采用的发布基线，不是逐版本实测结论。

- **已实测**：Windows 11 25H2 x64（Build 26200.8246），安装版安装、启动与卸载及便携版启动。
- **理论兼容，未实测**：Windows 10 22H2 x64；其他 Windows 11 x64 版本。Windows 11 ARM64 可能通过系统 x64 模拟运行，但本版不把它列为正式支持平台；没有原生 ARM64 包。
- **不支持**：Windows 7 / 8 / 8.1、32 位 x86 Windows 和 Windows 10 ARM64。Windows 10 22H2 之前的版本不列入支持范围；不代表所有较早构建必然无法启动。
- **依赖与权限**：随包附有应用本地 Visual C++ DLL；使用 Windows 自带 UCRT 和 SQLite。正常运行无需另外安装 VC++ Redistributable、.NET、Java、Flutter 或 Visual Studio。安装和便携运行均无需管理员权限，请使用当前用户有写权限的目录。

使用 `Win + R` → `winver` 查看版本和构建号；在「设置 → 系统 → 关于」查看系统类型。建议使用仍接收安全更新的系统。具体依据及安装说明见 [使用说明](docs/USAGE.md#安装与系统要求)。

## 功能

- **任务和计划**：今日待办、日历时间块与多种视图、重复计划、独立截止时间、四象限分类。
- **收集与快记**：收集箱笔记可转为计划；支持全局快记、中文智能录入与手动表单。保存前可以核对识别结果。
- **计时与统计**：正计时、倒计时、番茄钟、计时集、计划关联、专注统计及可贴边的迷你计时窗。
- **提醒与倒数日**：计划提醒、稍后提醒、近期提醒回查；倒数日和纪念日。
- **数据与扩展**：本地 SQLite、应用内备份导入导出、可选 WebDAV 配置，以及须显式启用的本机 MCP。

## MCP：连接本机 Agent

Windows 版可通过受控的本机 MCP 接口查询和管理 FocusFlow。默认关闭；无需对外开放端口。安装版、便携版、stdio 桥接和本机 HTTP 的配置示例见 [MCP 接入指南](tool/mcp/README.md)。使用 Agent 管理日程时，可安装 [FocusFlow Skill](tool/mcp/skills/focusflow/SKILL.md)，并参考 [客户端配置示例](tool/mcp/examples/)。

[使用说明](docs/USAGE.md) · [Windows 构建指南](docs/BUILD.md) · [V1.0.1 版本说明](docs/RELEASE-v1.0.1.md) · [下载正式版](https://github.com/Zheminato/focus_flow/releases/tag/windows-v1.0.1) · [第三方许可](THIRD-PARTY-NOTICES.md)

原项目：[Zheminato/focus_flow](https://github.com/Zheminato/focus_flow)。代码采用 [MIT License](LICENSE)，保留原作者版权声明。
