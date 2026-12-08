## Windows V1.0.1

- **本机 MCP**：在设置中开启一次，之后从原来的快捷方式启动也会按选择启用。默认关闭，保持 Windows 环回地址与令牌验证，不对局域网或互联网开放。
- **检查更新**：在关于页手动检查。仅检查本仓库的 Windows 稳定版；不会把 Android 版本当作 Windows 更新。下载资产后核验 SHA-256，安装版需再次明确确认；便携版请解压到新目录，不覆盖运行中的文件。

### 下载与升级

- `FocusFlow-1.0.1-Windows-x64-Setup.exe`：安装版。退出 FocusFlow 后可用同一路径升级，不会迁移或删除现有日程；建议事先在应用内备份。
- `FocusFlow-1.0.1-Windows-x64-Portable.zip`：免安装版，完整解压后双击运行。便携用户请保留自己的数据目录并在备份后迁移，不要直接混用旧目录中的程序文件。
- `FocusFlow-1.0.1-Source.zip` 与 `SHA256SUMS.txt`：完整源码与发布件校验值。

Windows x64（Intel/AMD）：最低 Windows 10 22H2 或 Windows 11 21H2；不发布 x86、原生 ARM64 构建。安装程序仍未做 Authenticode 签名，Windows 可能显示未知发布者。请仅从官方发行页下载并校验 SHA-256。

[Windows 源码](https://github.com/Zheminato/focus_flow/tree/windows) · [使用指南](https://github.com/Zheminato/focus_flow/blob/windows-v1.0.1/docs/USAGE.md) · [本机 MCP](https://github.com/Zheminato/focus_flow/blob/windows-v1.0.1/tool/mcp/README.md)
