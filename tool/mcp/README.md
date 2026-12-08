# FocusFlow for Windows：接入本地 MCP

适用于 FocusFlow Windows V1.0.0 及之后的版本。安装版或便携版均可使用；不要同时启动两份开启 MCP 的 FocusFlow，因为它们共用同一个监听端口。本指南只配置既有功能，不需要重编译 FocusFlow。

## 1. 启动本机服务

### Windows V1.0.1 及以上

打开「设置 → 本机 MCP」并启用。同一配置下此后从常用快捷方式启动即可，不需要添加启动参数。已有有效令牌会保留，首次开启缺少令牌时会自动创建。设置只复制文件路径，不显示令牌值。关闭开关后立即停止监听；保存过关闭状态后，旧快捷方式也不能重新启用。首先看应用中显示的真实运行状态，再使用下方配置连接。

### Windows V1.0.0 或手动管理已有令牌

1. 找到要使用的数据目录：正式安装版通常是 `%LOCALAPPDATA%\FocusFlow-Desktop`；便携版是 EXE 旁的 `FocusFlow-Data`。不要把预览版目录当正式数据目录。
2. 在数据目录中创建 `mcp\token`。文件必须恰好 64 个小写十六进制字符（32 字节密码学随机数据），无 BOM、无换行。目录和文件的所有者必须是当前 Windows 用户，允许访问的主体只能是当前用户、SYSTEM 和 Administrators；不得使用符号链接或重解析点。
3. 从托盘菜单正常退出正在运行的 FocusFlow，确认已经退出，再运行 `FocusFlow.exe --enable-r2-mcp`。可以把参数加到自己创建的快捷方式上。不要为切换开关直接结束进程。
4. 服务仅在 `http://127.0.0.1:43541/mcp` 监听；关闭应用会停止 MCP，单纯关闭主窗口不一定退出托盘。不要开防火墙入站、转发端口、搭反向代理或把服务公开到网络。

若还没有令牌，下面是 **首次创建** 的 PowerShell 示例（安装版；便携版请把 `$profile` 改成自己的数据目录）。脚本不显示密钥，不覆盖现有文件；要求目标 `mcp` 不存在，已有目录请检查权限而不是重复执行。

```powershell
$profile = Join-Path $env:LOCALAPPDATA 'FocusFlow-Desktop'
$dir = Join-Path $profile 'mcp'
if (!(Test-Path -LiteralPath $profile -PathType Container)) { throw '先打开 FocusFlow 一次' }
if (Test-Path -LiteralPath $dir) { throw 'mcp 目录已存在，未改动' }
$null = New-Item -ItemType Directory -Path $dir -ErrorAction Stop
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
& icacls $dir /inheritance:r /grant:r "*$($sid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw '目录权限设置失败，未生成令牌' }
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try {
  $rng.GetBytes($bytes)
  $hex = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
  [IO.File]::WriteAllText((Join-Path $dir 'token'), $hex, [Text.Encoding]::ASCII)
} finally {
  $rng.Dispose()
  [Array]::Clear($bytes, 0, $bytes.Length)
  Remove-Variable hex -ErrorAction SilentlyContinue
}
```

令牌等同于操作当前 FocusFlow 数据的权限，不是只读令牌。只交给你信任的本机客户端。不要放在公开仓库、聊天、命令行参数或日志中。

## 2. 选择连接方式

### 推荐：stdio 桥接

准备本仓库的 `windows` 源码和 Flutter SDK，在源码根目录执行一次 `flutter pub get`。客户端启动 [stdio 桥](focusflow_stdio.dart)，桥从环境变量 `FOCUSFLOW_MCP_TOKEN_FILE` 读取令牌文件路径；令牌内容不会写入客户端配置。这里需要的是 SDK 命令而非重新构建软件。下面以 Windows 的 Flutter SDK `dart.bat` 路径为例；如果客户端不能直接启动批处理文件，可换成 SDK 内的 `bin\cache\dart-sdk\bin\dart.exe`。

支持 `mcpServers` 与 `cwd` 的本机客户端，可参考（替换三个示例路径，合并到现有配置）：

```json
{
  "mcpServers": {
    "focusflow": {
      "type": "stdio",
      "command": "C:/tools/flutter/bin/cache/dart-sdk/bin/dart.exe",
      "args": ["run", "tool/mcp/focusflow_stdio.dart"],
      "cwd": "C:/projects/focus_flow",
      "env": {
        "FOCUSFLOW_MCP_TOKEN_FILE": "C:/path/to/focusflow-data/mcp/token"
      }
    }
  }
}
```

Codex 本机配置采用 TOML，例如：

```toml
[mcp_servers.focusflow]
command = "C:/tools/flutter/bin/cache/dart-sdk/bin/dart.exe"
args = ["run", "tool/mcp/focusflow_stdio.dart"]
cwd = "C:/projects/focus_flow"

[mcp_servers.focusflow.env]
FOCUSFLOW_MCP_TOKEN_FILE = "C:/path/to/focusflow-data/mcp/token"
```

如果客户端不支持 `cwd`，可用本地启动脚本先切换到源码根目录再运行桥，且脚本不要输出令牌或调试消息到 stdout。不同客户端的配置位置和刷新方式以其自身文档为准。云端 Agent 的 `127.0.0.1` 指向云端环境，不会连到你的电脑；请使用在同一台 Windows 机器执行的 Agent 或已授权的本机任务执行途径，不要公开这个端口。

### 直接连接本机 HTTP

支持自定义 HTTP 请求和 Bearer 认证的客户端可直接向 `http://127.0.0.1:43541/mcp` 发 JSON-RPC POST。设置 `Content-Type: application/json` 和 `Authorization: Bearer <本机令牌>`，禁用代理且不要发送 `Origin`。服务不接受把令牌放在 URL，也不是面向浏览器的入口。初次接入建议依次调用 `initialize`、发 `notifications/initialized`、调用 `tools/list`；独立 GET/SSE 监听不可用，如客户端兼容性有问题，改用 stdio。

## 3. 从工具发现到实际使用

- **只读验证：** 用 `ping`、`tools/list`，或对一段已知不存在的合成字符串调用 `search_focusflow`。无需建测试任务；勿把真实任务、令牌或完整响应记录到公共日志。
- **管理计划（日历数据）：** 用 `list_calendar_entries` / `get_calendar_entry` 找到目标，再使用 `create_calendar_entries`、`update_calendar_entry` 或 `set_calendar_status`。创建前先确认时间与时区；修改或完成前核对任务 ID、日期及重复计划实例，写完按 ID 回读。
- **普通任务与收集箱：** `list_tasks` / `create_task` 面向普通任务，不会自动创建日历安排或提醒；`list_notes` / `create_note` 用于收集箱。需要中文智能录入时先用 `preview_plan_intake`，检查安排、截止和重复字段，再在用户确认后调用 `commit_plan_intake`。
- **其他能力：** 还有计时、统计、倒数日、提醒和备份导出等，具体工具名、字段与能力以当前运行版本的 `tools/list` 返回为准。备份导出仍需本机确认；恢复只在 GUI 里执行。不要把已发现工具视作已经获得写入授权。
- **多 Agent 协作建议：** 先查询再写入，先明确目标再提交；同一条计划同一时间只交给一个 Agent 写入。发生超时先按 ID 或标题确认结果，避免重复创建。

## 4. 安装 Agent Skill

[MCP](#2-选择连接方式) 提供工具；[FocusFlow Skill](skills/focusflow/SKILL.md) 提供授权、查重、重复规则、状态和回读的操作规范。两者需分别配置。

- **Codex 本机：** 合并 [TOML 示例](examples/codex.config.toml)到用户的 Codex 配置，不覆盖已有服务器。将 `skills/focusflow` 复制到客户端支持的用户级 Skill 目录（当前 Codex 文档为 `~/.agents/skills`；按所用版本确认）。开启新会话，确认 `focusflow` Skill 与 MCP 工具均可发现。参阅 [Codex MCP](https://developers.openai.com/codex/mcp)及[技能目录](https://learn.chatgpt.com/docs/build-skills)。
- **WorkBuddy 桌面：** 在本机连接器设置中合并 [JSON 示例](examples/workbuddy.mcp.json)。将 `skills/focusflow` 通过「专家·技能·连接器」的本地技能导入安装；也可使用该版本支持的用户级 Skill 目录。不同 WorkBuddy 产品与版本的配置不一定共用。刷新或新开会话并核对工具发现后才算连通。
- 示例中的三条路径必须换成本机值。令牌只有在本机受保护的文件中保存，不能把文件内容写入示例、聊天或公共仓库。Skill 不代表写权限，不要测试创建正式任务。
