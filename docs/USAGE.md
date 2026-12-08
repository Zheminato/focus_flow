# FocusFlow 使用说明

## 安装与系统要求

**两个发行包的应用程序相同**。建议使用仍接收安全更新的 Windows。请用 `Win + R` → `winver` 查看构建号，并在「设置 → 系统 → 关于」核对系统类型。

| 系统 | V1.0.0 结论 |
|---|---|
| Windows 11 25H2 x64（Build 26200.8246） | **实测通过**：安装版安装、启动与卸载；便携版启动。 |
| Windows 11 x64（21H2 / Build 22000 起的其他版本） | **理论兼容，未逐版实测**。 |
| Windows 10 22H2 x64（Build 19045，建议安装适用的系统更新） | **发布最低基线，理论兼容，未实测**。 |
| Windows 10 x64 1709–21H2（Build 16299–19044） | **不列入发布支持；可能运行，未验证**。安装器放行不代表应用能运行。 |
| Windows 10（Build 16299 之前）；Windows 7 / 8 / 8.1 | **不支持**。 |
| 32 位 x86 Windows；Windows 10 ARM64 | **不支持**：没有 x86 或 ARM64 原生发行包，Windows 10 ARM64 仅模拟 x86，不能运行本次 x64 包。 |
| Windows 11 ARM64 | **理论上可尝试 x64 模拟，未实测，不列入正式支持**；没有原生 ARM64 包。 |

- **安装版**：运行 `FocusFlow-1.0.1-Windows-x64-Setup.exe`。按当前用户安装（`PrivilegesRequired=lowest`），不请求管理员权限。默认放在 `%LOCALAPPDATA%\Programs\FocusFlow Desktop`；自选目录也须允许当前用户写入，不要选受保护的系统目录。开始菜单快捷方式默认创建，桌面快捷方式可选。安装包未签名，系统可能显示「未知发布者」；请核对来源和 SHA-256。
- **便携版**：将 ZIP 完整解压到普通可写文件夹，双击 `FocusFlow.exe`；不需要管理员权限。不要直接从压缩包运行或只复制 EXE；保留同级 DLL、`data` 和 `portable.flag`。
- **运行依赖**：两包均随附 `flutter_windows.dll`、应用资源和应用本地 VC++ DLL（`msvcp140.dll`、`vcruntime140.dll`、`vcruntime140_1.dll`）。UCRT 与 `winsqlite3.dll` 由 Windows 提供。按上述方式正常运行，不用另装 VC++ Redistributable、.NET、Java、Flutter、Android SDK 或 Visual Studio。如果提示文件缺失，先核对系统构建号并重新完整安装或解压，不要从第三方网站下载零散 DLL。

### 维护者核对依据

- 实际构建使用 Flutter **3.50.1**、Dart **3.14.0** 和 MSVC **v143**；发行版 `FocusFlow.exe` 与 `flutter_windows.dll` 的 PE 架构都是 **AMD64 / x64**。[Flutter 部署平台](https://docs.flutter.dev/reference/supported-platforms)
- 入口程序直接导入 `GetDpiForWindow`，至少需 Windows 10 1607；窗口清单使用 Windows 10 1703 新增的 Per-Monitor V2。实物引擎直接导入 `api-ms-win-core-path-l1-1-0.dll` 的 `PathAllocCanonicalize` 等函数，该 API 集始于 **Windows 10 1709（Build 16299）**。因此 **16299 是静态识别到的必要下限，不是保证可运行的最低版本**；公开说明采用 22H2（19045）作为 Windows 10 的支持基线，未把较早版本写成实测可用。[DPI 清单](https://learn.microsoft.com/en-us/windows/win32/sbscs/application-manifests) · [Win32 API 集](https://learn.microsoft.com/en-us/uwp/win32-and-com/win32-apis) · [Windows 构建号](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/inf-manufacturer-section)
- 已定稿的 Inno Setup 脚本仍是 `MinVersion=10.0`、`ArchitecturesAllowed=x64compatible`。前者只检查 Windows 主、次版本，不强制 Build 19045；后者也可能允许 Windows 11 ARM64 进入安装流程，但不是原生支持或实测证明。没有修改安装器或给便携版新增版本检查。[Inno 架构识别](https://jrsoftware.org/inno-setup/documentation/topic_archidentifiers.htm) · [Windows on Arm 模拟](https://learn.microsoft.com/en-us/windows/arm/apps-on-arm-x86-emulation)
- VC++ 采用微软文档描述的应用本地部署；UCRT 和系统 SQLite 不随包替换。[应用本地 DLL](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files) · [UCRT](https://learn.microsoft.com/en-us/cpp/windows/universal-crt-deployment) · [Windows 自带 SQLite](https://learn.microsoft.com/en-us/dotnet/standard/data/sqlite/custom-versions)


1. 在首页或计划页新增计划。智能录入会先解析名称和时间，请核对安排时刻和截止时刻；也可以切换到手动表单。展开更多选项可调整重复规则和四象限分类，分类不是创建计划的必填项。
2. 不确定什么时候做的内容先放进收集箱。需要安排时，从收集箱将它转换为计划，再在日历或四象限页查找。
3. 计时可单独使用，也可从一个计划开始。迷你窗与主窗口共存。通知点击可跳转到相关项目；错过通知可从主窗口的铃铛回查。
4. Windows 系统提醒依赖应用仍在运行、系统允许通知。可在设置中启用托盘后台运行；托盘左键单击恢复，右键菜单可彻底退出。快捷键可在设置中查看或重新设置。

## 数据位置与备份

| 版本 | 数据位置 |
|---|---|
| 安装版 | `%LOCALAPPDATA%\FocusFlow-Desktop` |
| 便携版 | `FocusFlow.exe` 旁边的 `FocusFlow-Data` |

卸载安装版默认保留用户数据。便携文件夹内的 `portable.flag` 是模式标识，勿删除。请不要把两版直接指向同一数据库，也不要复制旧版数据库覆盖新版本。首次启动不会迁移旧软件或测试版的数据。需要转移数据时，先在来源版本中使用应用内备份，并保留原副本；导入前核对覆盖提示。WebDAV 密码由 Windows 凭据管理器按数据目录隔离，不包含在备份内；移动便携目录后如要使用同步，重新输入密码。不要使用旧客户端与新版客户端共写同一个 WebDAV 数据目录。

## MCP

Windows V1.0.1 起，请在「设置 → 本机 MCP」打开开关。默认关闭。开启立即生效，并记在当前安装版或便携版各自的数据目录中；之后用平常的快捷方式就能自动启动本机服务。关掉开关会立即停止监听。关闭窗口到托盘不算退出应用。

只监听 http://127.0.0.1:43541/mcp。应用会复用有效的私有令牌；明确开启时如果还没有令牌，会在数据目录下安全生成 mcp\token，不覆盖已有令牌。可以复制文件路径给可信本机 Agent，不要复制令牌内容到聊天、日志、配置正文或 Git。端口冲突或令牌问题可在设置中查看状态、处理后重试。

旧参数 FocusFlow.exe --enable-r2-mcp 仍可在从未保存 MCP 开关的配置上临时启用已有令牌。只要保存过开关，就以设置为准，即使从旧快捷方式启动也不会把「关闭」改回开启。仍在使用 V1.0.0 的用户可参阅 [旧版启动与 MCP 配置](../tool/mcp/README.md)。

备份导出仍需本机确认；恢复仅可在 GUI 中执行。
