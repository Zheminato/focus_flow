# Windows x64 构建指南

已验证工具链：Flutter 3.50.1（Dart 3.14.0）、Visual Studio 2022 Build Tools（桌面 C++、MSVC v143 和 Windows SDK）、PowerShell、Inno Setup 6.7.4。Windows 正式发行用系统 SQLite；Android 工程源码保留，但不是本发行构建目标。

打开 PowerShell，在源码根目录执行：

```powershell
flutter pub get --enforce-lockfile
$env:FOCUSFLOW_BUILD_WINDOWS_RELEASE = '1'
Remove-Item Env:FOCUSFLOW_BUILD_R2_NATIVE_PREVIEW -ErrorAction SilentlyContinue
flutter build windows --release --no-pub --dart-define=FOCUSFLOW_WINDOWS_RELEASE=true --build-name=1.0.1 --build-number=2
```

两个正式构建开关分别控制 Win32 编译和 Dart 功能入口，必须同时设置。产物位于 `build/windows/x64/runner/Release/`；原始 `focus_flow.exe` 在打包时改名为 `FocusFlow.exe`。也可以执行 `flutter test` 运行默认自动化测试，不必启用任何生产运行环境变量。

## 打包

使用同一运行时目录生成安装版与便携版：

```powershell
./tool/windows/release/package.ps1 -OutputDir <新的输出目录> -CrtDir <VC143-CRT-x64目录> -InnoCompiler <ISCC.exe路径>
```

`CrtDir` 指向 Visual Studio 的 `VC/Redist/MSVC/<版本>/x64/Microsoft.VC143.CRT`。只添加允许分发的命名运行库。脚本不会签名、上传或安装应用；需要发布签名时由维护者在自己受信任的环境中执行。

源码包包含 Windows 构建所需的源码、资源和锁定文件，不附开发环境、用户数据、密钥或测试运行产物。
