#!/usr/bin/env bash
# FocusFlow Release 构建脚本（macOS / Linux / Git Bash）
#
# 用法：
#   tool/build_release.sh              # 构建 arm64 Release APK
#   SKIP_PUB_GET=1 tool/build_release.sh
#
# 与 build_release.ps1 行为一致：检查环境 → 构建 → 校验产物 → 输出体积。
set -euo pipefail

TARGET_PLATFORM="${TARGET_PLATFORM:-android-arm64}"
# 体积验收基线：V0.5.0 实测 18.94 MiB（V0.4.0 为 18.30 MiB）。
# 本版新增 SQLite 数据层（sqflite + sqlite3）、统计页、全屏专注页重写与
# 主题/品牌资源，增量约 0.64 MiB，属预期；硬上限按任务书目标设为 20 MiB。
# 体积构成里有 92% 是 Flutter 引擎 + 编译后的 Dart（arm64），继续压缩只能
# 靠分 ABI 或替换引擎裁剪版，本版不做。
BASELINE_MB=18.94
HARD_LIMIT_MB=20.0

step() { printf '\n==> %s\n' "$1"; }
fail() { printf '\n[失败] %s\n' "$1" >&2; exit 1; }

# 1. Flutter 检查
step "检查 Flutter"
if command -v flutter >/dev/null 2>&1; then
  FLUTTER_BIN="$(command -v flutter)"
elif [ -n "${FLUTTER_ROOT:-}" ] && [ -x "$FLUTTER_ROOT/bin/flutter" ]; then
  FLUTTER_BIN="$FLUTTER_ROOT/bin/flutter"
else
  fail "找不到 flutter 命令。请把 Flutter 加入 PATH，或设置 FLUTTER_ROOT。"
fi
echo "    flutter: $FLUTTER_BIN"
"$FLUTTER_BIN" --version | head -1

# 2. 项目根目录
step "检查项目根目录"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
[ -f "$PROJECT_ROOT/pubspec.yaml" ] || fail "没在 $PROJECT_ROOT 找到 pubspec.yaml。"
echo "    项目根目录: $PROJECT_ROOT"
cd "$PROJECT_ROOT"

# 3. 依赖
if [ "${SKIP_PUB_GET:-0}" != "1" ]; then
  step "拉取依赖 (flutter pub get)"
  "$FLUTTER_BIN" pub get
fi

# 4. 构建
step "构建 Release APK（target-platform: $TARGET_PLATFORM）"
APK_PATH="$PROJECT_ROOT/build/app/outputs/flutter-apk/app-release.apk"
START_EPOCH=$(date +%s)
"$FLUTTER_BIN" build apk --release --target-platform "$TARGET_PLATFORM"

# 5. 产物检查
step "检查构建产物"
[ -f "$APK_PATH" ] || fail "构建结束但没有找到 $APK_PATH。"
APK_EPOCH=$(date -r "$APK_PATH" +%s 2>/dev/null || stat -c %Y "$APK_PATH")
if [ "$APK_EPOCH" -lt $((START_EPOCH - 60)) ]; then
  echo "    [提示] 本次为增量构建，Gradle 判定产物无需重新打包，沿用上一次的 APK。"
else
  echo "    [通过] APK 为本次构建新生成。"
fi

SIZE_BYTES=$(wc -c <"$APK_PATH")
SIZE_MB=$(awk -v b="$SIZE_BYTES" 'BEGIN { printf "%.2f", b / 1048576 }')
echo "    APK: $APK_PATH"
echo "    大小: $SIZE_MB MB"

# 6. 体积对比
step "体积对比（基线 $BASELINE_MB MB）"
awk -v size="$SIZE_MB" -v base="$BASELINE_MB" -v limit="$HARD_LIMIT_MB" 'BEGIN {
  delta = size - base;
  pct = (delta / base) * 100;
  if (size > limit) {
    printf "    [警告] 超出 %.1f MB 目标：%.2f MB\n", limit, size;
  } else {
    printf "    [通过] 未超过 %.1f MB 目标。\n", limit;
  }
  if (pct >= 5 || pct <= -5) {
    printf "    [提示] 与基线相差 %.2f MB（%.1f%%），请核对本次改动。\n", delta, pct;
  } else {
    printf "    [提示] 与基线相差 %.2f MB（%.1f%%）。\n", delta, pct;
  }
}'

printf '\n[成功] Release APK 已生成：%s\n' "$APK_PATH"
