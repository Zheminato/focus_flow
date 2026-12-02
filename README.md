# FocusFlow

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**专注不了一点**

FocusFlow 是一款基于 Flutter 开发的个人时间管理与专注计时应用，支持任务管理、计划安排、四象限、番茄钟、专注统计和 WebDAV 多设备同步。

当前正式版本：**Android V1.0.0（1.0.0+8）**。

A Flutter-based personal focus and time management app.

---

## 软件截图

| 首页 | 计时 |
| --- | --- |
| <img src="docs/screenshots/android/home/01-home.png" width="260" /> | <img src="docs/screenshots/android/timer/01-timer-list.png" width="260" /> |

| 全屏专注 | 计划月历 |
| --- | --- |
| <img src="docs/screenshots/android/timer/02-timer-focus.png" width="260" /> | <img src="docs/screenshots/android/plans/01-plans-calendar.png" width="260" /> |

| 四象限 | 收集箱 |
| --- | --- |
| <img src="docs/screenshots/android/quadrants/01-quadrants.png" width="260" /> | <img src="docs/screenshots/android/inbox/01-inbox.png" width="260" /> |

| 统计 | 设置 |
| --- | --- |
| <img src="docs/screenshots/android/statistics/01-statistics.png" width="260" /> | <img src="docs/screenshots/android/settings/01-settings.png" width="260" /> |

| WebDAV 同步 |
| --- |
| <img src="docs/screenshots/android/webdav/01-webdav-config.png" width="260" /> |

> 截图取自 Android 真机（1080×2340）首次安装后的原始状态，未做界面修改或数据填充；不包含桌面、状态栏个人信息与其他应用。

---

## 功能

### 首页

- 今日专注时长与今日目标进度。
- 今日计划概览，未完成的计划按时间排在前面。
- 连续专注天数与今日完成情况。

### 计时

- 三种计时模式：正计时、倒计时、番茄钟。
- 计时集：多个计时项按顺序串起来，一次开始连着往下跑，同一项可以重复出现。
- 每个计时项可以有自己的模式与时长；计时开始后配置快照冻结，运行中改配置不影响本次。
- 通知栏计时：进度、暂停、结束都可以在通知栏完成。
- Android 桌面小组件：2×2 当前计时、4×2 今日概览、4×2 今日计划。

### 计划

- 月历管理，按天分组查看计划。
- 计划创建、编辑、完成，可设时间、备注与所属象限。

### 四象限

- 按「重要 / 紧急」四象限管理任务，先分清轻重缓急。

### 收集箱

- 随手记录想法与待整理事项，之后再整理成计划或计时项。

### 统计

- 累计专注次数与时长、今日专注。
- 今日专注分布（按任务）。
- 专注趋势：日 / 周 / 月。
- 月度时段分布与专注历史记录。

### 数据管理

- SQLite 本地存储，默认不上传任何数据。
- JSON 备份导入导出（整体替换，导入前校验格式与引用完整性）。
- WebDAV 远程备份与多设备同步，支持同步冲突处理。
- WebDAV 密码保存在 Android 安全存储（Keystore 加密），不写入备份文件。

### 个性化

- 两套文案风格：**简约理性**（Minimal）与 **摆烂文学**（Lazy），切换会同时更改桌面图标与名称。
- 六套预设配色（青瓷 / 薄荷 / 天青 / 暖杏 / 藤紫 / 石墨）与自定义主题色。
- 浅色 / 深色 / 跟随系统。

---

## 技术栈

- **Flutter / Dart**（Flutter 3.50.1，Dart SDK ^3.14.0），Material 3。
- **sqflite**：业务数据本地存储，带数据库版本迁移。
- **shared_preferences**：外观偏好等轻量配置。
- **crypto**：WebDAV Digest 认证摘要与哈希。
- **file_picker**：备份文件的导入导出。
- **Android 原生（Kotlin）**：前台计时服务与通知栏、桌面小组件（`RemoteViews`）、Keystore 加密存储。
- **Repository 数据层**：页面只依赖仓储接口，SQLite 与内存镜像分离。
- **自动化测试**：Flutter 单元 / Widget 测试，以及 Android instrumentation 测试（小组件布局与状态解析）。

外部依赖只有上面这些，没有引入状态管理框架、路由框架或图表库，界面与绘制均为项目内实现。

---

## 开发环境

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

Release 构建（单 ABI + 混淆 + 体积校验）：

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
```

产物路径：`build/app/outputs/flutter-apk/app-release.apk`（arm64-v8a）。

签名配置不随仓库分发：把 `android/key.properties.example` 复制为 `android/key.properties` 并填入自己的 keystore 信息即可。

---

## 本地数据与隐私

- 数据默认只存放在本机，不要求注册 FocusFlow 账号。
- 只有在你主动配置 WebDAV 并触发同步后，数据才会发送到你自己填写的服务器。
- 仓库中不包含任何个人数据、数据库文件、备份文件或签名密钥。
- 卸载应用或清除应用数据会导致本地数据丢失，建议定期导出备份。

---

## 已知问题

以下限制来自 V1.0.0 真机测试的实际结论，未做粉饰：

- 桌面小组件的多实例场景与按钮完整交互尚未全部验证。
- WebDAV 的部分失败路径、并发冲突与删除冲突尚未全部实际验证。
- 锁屏、重启手机后的计时恢复需要进一步验证。
- 部分 Android 厂商的省电策略对后台计时与通知的影响尚未充分验证。
- 少数平板尺寸与特殊主题组合仍需后续测试。

详细结论见 [V1.0.0 开发报告](docs/开发报告-V1.0.0.md)。

---

## 版本与文档

| 版本 | 说明 |
| --- | --- |
| V1.0.0 | 通知栏计时、桌面小组件、WebDAV 同步、响应式布局 |
| V0.6.0 | 统计增强与数据管理 |
| V0.5.0 | 数据层重写、主题与品牌 |
| V0.4.0 | 任务管理与连续执行 |

开发报告：

- [V0.5.0](docs/开发报告-V0.5.0.md)
- [V0.6.0](docs/开发报告-V0.6.0.md)
- [V1.0.0](docs/开发报告-V1.0.0.md)

---

## 许可

本仓库采用 [MIT License](LICENSE) 开源，完整条款见该文件。
