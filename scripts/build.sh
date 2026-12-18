#!/bin/bash
# 命令行构建棱镜密扫（Prism Redact），使用 DevEco Studio 自带 CLI 工具链。
#
# 用法:
#   ./scripts/build.sh debug     构建 Debug HAP（默认，保留 hilog 便于调试验收）
#   ./scripts/build.sh release   构建 Release HAP
#   ./scripts/build.sh app       构建 Release APP + HAP（供签名与上架使用）
#   ./scripts/build.sh clean     清理后重新构建 Debug HAP
set -euo pipefail

MODE="${1:-debug}"
PROJ="$(cd "$(dirname "$0")/.." && pwd)"

export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
export DEVECO_HOME="${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}"
export NODE_HOME="${NODE_HOME:-$DEVECO_HOME/tools/node}"
export PATH="$NODE_HOME/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_HOME/tools/ohpm/bin:$PATH"

cd "$PROJ"
ohpm install --all >/dev/null

case "$MODE" in
  debug)
    hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
    OUT=$(find "$PROJ/entry/build" -name '*-unsigned.hap' -o -name '*-signed.hap' | head -1)
    [ -n "$OUT" ] || { echo "❌ 未找到产物 HAP" >&2; exit 1; }
    echo "✅ Debug HAP: $OUT ($(stat -f%z "$OUT") bytes)"
    ;;
  release)
    hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
    OUT=$(find "$PROJ/entry/build" -name '*-unsigned.hap' -o -name '*-signed.hap' | head -1)
    [ -n "$OUT" ] || { echo "❌ 未找到产物 HAP" >&2; exit 1; }
    echo "✅ Release HAP: $OUT ($(stat -f%z "$OUT") bytes)"
    ;;
  app)
    hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
    hvigorw --mode project -p product=default -p buildMode=release assembleApp --no-daemon
    OUT=$(find "$PROJ/build" -name '*.app' -type f | head -1)
    [ -n "$OUT" ] || { echo "❌ 未找到产物 APP" >&2; exit 1; }
    echo "✅ Release APP: $OUT ($(stat -f%z "$OUT") bytes)"
    ;;
  clean)
    hvigorw clean --no-daemon
    hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
    OUT=$(find "$PROJ/entry/build" -name '*-unsigned.hap' -o -name '*-signed.hap' | head -1)
    [ -n "$OUT" ] || { echo "❌ 未找到产物 HAP" >&2; exit 1; }
    echo "✅ Clean Debug HAP: $OUT ($(stat -f%z "$OUT") bytes)"
    ;;
  *)
    echo "用法: $0 [debug|release|app|clean]" >&2
    exit 2
    ;;
esac
