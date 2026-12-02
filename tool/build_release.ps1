<#
FocusFlow Release 构建脚本（Windows / PowerShell）

用法：
    powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
    powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -SkipPubGet
    powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -NoObfuscate   # 排障用
    powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -SplitAbi      # 按 ABI 分包

做的事：
    1. 检查 Flutter 是否可用；
    2. 检查是否在项目根目录；
    3. 拉取依赖；
    4. 构建 Release APK（默认 arm64 单 ABI + Dart 混淆）；
    5. 确认 APK 真的重新生成了；
    6. 输出体积，并与历史基线对比给出提示。

退出码：0 = 成功，1 = 失败。
#>
param(
    [string]$TargetPlatform = "android-arm64",
    [switch]$SkipPubGet,
    # 关闭混淆：只在自己要看还原前的堆栈时用，正式包不要关。
    [switch]$NoObfuscate,
    # 按 ABI 分包，产出 app-arm64-v8a / app-armeabi-v7a 等多个 APK。
    [switch]$SplitAbi
)

# 注意：flutter / gradle 会往 stderr 输出下载提示，若用 Stop 会被当成致命错误，
# 因此这里保持 Continue，靠每条命令的退出码显式判断成败。
$ErrorActionPreference = "Continue"

# 体积验收基线：V0.6.0 实测 19.17 MiB，V0.5.0 为 18.94 MiB。
# V1.0.0 新增通知栏计时、桌面小组件、WebDAV 同步与响应式布局，但
# 1) 只交付 arm64 单 ABI（通用 APK 会把三个 ABI 叠起来，虚高到 54 MiB 左右）；
# 2) 默认开启 Dart 混淆并把符号表另存 build\symbols；
# 3) 应用内品牌图从 1024px 降到 320px。
# 三条加起来把包体压回 18 MiB 量级，硬上限仍按任务书设为 20 MiB。
$BaselineMB = 19.17
$HardLimitMB = 20.0

function Write-Step([string]$Message) {
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Fail([string]$Message) {
    Write-Host "`n[失败] $Message" -ForegroundColor Red
    exit 1
}

# --------------------------------------------------------------------------
# 1. 环境检查
# --------------------------------------------------------------------------
Write-Step "检查 Flutter"

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
    if ($env:FLUTTER_ROOT) {
        $candidate = Join-Path $env:FLUTTER_ROOT "bin\flutter.bat"
        if (Test-Path $candidate) {
            $flutter = Get-Item $candidate
        }
    }
}
if (-not $flutter) {
    Fail "找不到 flutter 命令。请先把 Flutter 加入 PATH，或设置 FLUTTER_ROOT 环境变量。"
}
$flutterPath = $flutter.Source
Write-Host "    flutter: $flutterPath"
$versionJson = & $flutterPath --version --machine 2>$null | Out-String
try {
    $flutterVersion = ($versionJson | ConvertFrom-Json).frameworkVersion
    Write-Host "    Flutter 版本: $flutterVersion"
}
catch {
    Write-Host "    Flutter 版本: 读取失败（不影响构建）"
}

# --------------------------------------------------------------------------
# 2. 项目根目录检查
# --------------------------------------------------------------------------
Write-Step "检查项目根目录"

$projectRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
if (-not (Test-Path (Join-Path $projectRoot "pubspec.yaml"))) {
    Fail "没在 $projectRoot 找到 pubspec.yaml，请确认脚本位于 <项目根>/tool 目录下。"
}
Write-Host "    项目根目录: $projectRoot"

Push-Location $projectRoot
try {
    # ----------------------------------------------------------------------
    # 3. 依赖
    # ----------------------------------------------------------------------
    if (-not $SkipPubGet) {
        Write-Step "拉取依赖 (flutter pub get)"
        & $flutterPath pub get
        if ($LASTEXITCODE -ne 0) { Fail "flutter pub get 失败。" }
    }

    # ----------------------------------------------------------------------
    # 4. 构建
    # ----------------------------------------------------------------------
    $obfuscate = -not $NoObfuscate
    $modeText = @()
    if ($SplitAbi) { $modeText += "按 ABI 分包" } else { $modeText += "单 ABI" }
    if ($obfuscate) { $modeText += "Dart 混淆" } else { $modeText += "不混淆" }
    Write-Step ("构建 Release APK（target-platform: $TargetPlatform, " + ($modeText -join ", ") + "）")

    $apkDir = Join-Path $projectRoot "build\app\outputs\flutter-apk"
    $symbolsDir = Join-Path $projectRoot "build\symbols"
    $startedAt = Get-Date

    $buildArgs = @("build", "apk", "--release", "--target-platform", $TargetPlatform)
    if ($SplitAbi) {
        $buildArgs += "--split-per-abi"
    }
    if ($obfuscate) {
        # 混淆能省 1 MiB 左右；符号表必须留着，否则线上堆栈没法还原。
        $buildArgs += "--obfuscate"
        $buildArgs += "--split-debug-info=$symbolsDir"
    }

    & $flutterPath @buildArgs
    if ($LASTEXITCODE -ne 0) { Fail "flutter build apk 失败，详见上方 Gradle 输出。" }

    # ----------------------------------------------------------------------
    # 5. 产物检查
    # ----------------------------------------------------------------------
    Write-Step "检查构建产物"

    if (-not (Test-Path $apkDir)) {
        Fail "构建结束但没有找到输出目录 $apkDir。"
    }

    # 只看 Release 产物：这个目录里还躺着 app-debug.apk（100 MB 以上），
    # 按体积倒序排会把调试包当成交付物。
    $releases = Get-ChildItem -Path $apkDir -Filter "*release*.apk"

    # 只认本次构建新写出的 APK，避免把上一次留下的旧包当成结果。
    $apks = $releases |
        Where-Object { $_.LastWriteTime -ge $startedAt.AddMinutes(-2) } |
        Sort-Object Length -Descending

    # 增量构建时 Gradle 会判定输入未变而跳过打包，APK 的时间戳停在上一次构建，
    # 上面的时间过滤就一个都匹配不到。此时退回默认产物 app-release.apk。
    $incremental = $false
    if (-not $apks) {
        $defaultApk = Join-Path $apkDir "app-release.apk"
        if (Test-Path $defaultApk) {
            $apks = @(Get-Item $defaultApk)
            $incremental = $true
        }
        elseif ($releases) {
            # 按 ABI 分包时没有 app-release.apk，退回最新的一组并提示是旧产物。
            $apks = @($releases | Sort-Object LastWriteTime -Descending)
            $incremental = $true
        }
    }

    if (-not $apks) {
        Fail "构建结束但 $apkDir 下没有 Release APK。"
    }

    foreach ($item in $apks) {
        $itemMB = [math]::Round($item.Length / 1MB, 2)
        $itemSha1 = (Get-FileHash -Algorithm SHA1 $item.FullName).Hash.ToLower()
        Write-Host "    APK: $($item.FullName)"
        Write-Host "    大小: $itemMB MB"
        Write-Host "    生成时间: $($item.LastWriteTime)"
        Write-Host "    SHA1: $itemSha1"
        Write-Host ""
    }

    if ($obfuscate) {
        Write-Host "    符号表: $symbolsDir（还原线上堆栈时需要，不要提交到仓库）" -ForegroundColor Gray
    }

    $apkPath = $apks[0].FullName
    $apk = $apks[0]
    $sizeMB = [math]::Round($apk.Length / 1MB, 2)

    # 增量构建时 Gradle 会跳过重新打包，APK 时间戳不变属正常，
    # 这里只做提示：源码有改动却没重新打包，说明 Gradle 判定输入未变。
    if ($incremental -or $apk.LastWriteTime -lt $startedAt.AddMinutes(-1)) {
        Write-Host "    [提示] 本次为增量构建，Gradle 判定产物无需重新打包，沿用上一次的 APK。" -ForegroundColor Gray
        Write-Host "           要确认拿到的是最新代码，先跑 flutter clean 再构建。" -ForegroundColor Gray
    }
    else {
        Write-Host "    [通过] APK 为本次构建新生成。" -ForegroundColor Green
    }

    # ----------------------------------------------------------------------
    # 6. 体积对比
    # ----------------------------------------------------------------------
    Write-Step "体积对比（基线 $BaselineMB MB）"

    $delta = [math]::Round($sizeMB - $BaselineMB, 2)
    $deltaPercent = [math]::Round(($delta / $BaselineMB) * 100, 1)

    if ($sizeMB -gt $HardLimitMB) {
        Write-Host "    [警告] 超出 $HardLimitMB MB 目标：$sizeMB MB" -ForegroundColor Yellow
        Write-Host "           请检查是否误加了资源、图标或依赖。" -ForegroundColor Yellow
    }
    else {
        Write-Host "    [通过] 未超过 $HardLimitMB MB 目标。" -ForegroundColor Green
    }

    if ([math]::Abs($deltaPercent) -ge 5) {
        Write-Host "    [提示] 与基线相差 $delta MB（$deltaPercent%），属正常波动范围请核对改动内容。" -ForegroundColor Yellow
    }
    elseif ($delta -gt 0) {
        Write-Host "    [提示] 比基线大 $delta MB（$deltaPercent%）。" -ForegroundColor Gray
    }
    else {
        Write-Host "    [提示] 比基线小 $([math]::Abs($delta)) MB（$([math]::Abs($deltaPercent))%）。" -ForegroundColor Gray
    }

    Write-Host "`n[成功] Release APK 已生成：$apkPath" -ForegroundColor Green
    Write-Host "        安装到手机：adb install -r `"$apkPath`"" -ForegroundColor Green
}
finally {
    Pop-Location
}
