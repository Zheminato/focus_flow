param(
  [Parameter(Mandatory)][string]$OutputDir,
  [Parameter(Mandatory)][string]$CrtDir,
  [Parameter(Mandatory)][string]$InnoCompiler
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$out = [IO.Path]::GetFullPath($OutputDir)
$stage = Join-Path $out 'FocusFlow-1.0.1'
$zip = Join-Path $out 'FocusFlow-1.0.1-Windows-x64-Portable.zip'
$build = Join-Path $root 'build\windows\x64\runner\Release'
$bin = Join-Path $build 'focus_flow.exe'
if ((Get-Item -LiteralPath $bin).VersionInfo.ProductName -ne 'FocusFlow' -or
    (Get-Item -LiteralPath $bin).VersionInfo.OriginalFilename -ne 'FocusFlow.exe') {
  throw 'Build the formal Windows executable first.'
}
foreach ($path in @($stage, $zip, (Join-Path $out 'FocusFlow-1.0.1-Windows-x64-Setup.exe'))) {
  if (Test-Path -LiteralPath $path) { throw "Output already exists: $path" }
}
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item -LiteralPath $bin -Destination (Join-Path $stage 'FocusFlow.exe')
Get-ChildItem -LiteralPath $build -File |
  Where-Object { $_.Extension -eq '.dll' -or $_.Name -eq 'native_assets.json' } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage }
Copy-Item -LiteralPath (Join-Path $build 'data') -Destination $stage -Recurse
foreach ($name in 'vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll') {
  Copy-Item -LiteralPath (Join-Path $CrtDir $name) -Destination $stage
}
foreach ($name in 'LICENSE','THIRD-PARTY-NOTICES.md') {
  Copy-Item -LiteralPath (Join-Path $root $name) -Destination $stage
}
Copy-Item -LiteralPath (Join-Path $root 'docs\USAGE.md') -Destination $stage
$licensePath = Join-Path $stage 'data\flutter_assets\NOTICES.Z'
$inputStream = [IO.File]::OpenRead($licensePath)
try {
  $decompress = [IO.Compression.GZipStream]::new($inputStream, [IO.Compression.CompressionMode]::Decompress)
  try {
    $outputStream = [IO.File]::Create((Join-Path $stage 'THIRD-PARTY-LICENSES.txt'))
    try { $decompress.CopyTo($outputStream) } finally { $outputStream.Dispose() }
  } finally { $decompress.Dispose() }
} finally { $inputStream.Dispose() }
& $InnoCompiler "/DBundle=$stage" "/O$out" (Join-Path $PSScriptRoot 'focusflow.iss')
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed: $LASTEXITCODE" }
New-Item -ItemType File -Path (Join-Path $stage 'portable.flag') | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [IO.Compression.CompressionLevel]::Optimal, $true)
