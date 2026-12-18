#!/bin/bash
# 本地使用专属发布证书与 Profile 为 Prism Redact 签名（支持 .app 或 .hap）。
#
# 默认从 .local/signing/ 读取以下文件（已建议列入 .gitignore）：
#   .local/signing/prismredact.p12
#   .local/signing/prismredact.cer
#   .local/signing/prismredact.p7b
# 可通过环境变量覆盖密码与别名：
#   HARMONY_KEYSTORE_PASSWORD / HARMONY_KEY_ALIAS / HARMONY_KEY_PASSWORD
#
# 用法:
#   ./scripts/sign-local.sh [待签名文件路径] [输出文件路径]
set -euo pipefail

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
SIGN_DIR="${SIGN_DIR:-$PROJ/.local/signing}"
SDK_HOME="${DEVECO_SDK_HOME:-/Applications/DevEco-Studio.app/Contents/sdk}"
SIGN_JAR="$SDK_HOME/default/openharmony/toolchains/lib/hap-sign-tool.jar"
COMPATIBLE_VERSION="${COMPATIBLE_VERSION:-20}"

P12="${HARMONY_KEYSTORE_P12_FILE:-$SIGN_DIR/prismredact.p12}"
CER="${HARMONY_CERTIFICATE_CER_FILE:-$SIGN_DIR/prismredact.cer}"
P7B="${HARMONY_PROFILE_P7B_FILE:-$SIGN_DIR/prismredact.p7b}"

IN_FILE="${1:-}"
if [ -z "$IN_FILE" ]; then
  IN_FILE=$(find "$PROJ/build" "$PROJ/entry/build" -type f \( -name '*-unsigned.app' -o -name '*-unsigned.hap' \) 2>/dev/null | head -1 || true)
fi

if [ -z "$IN_FILE" ] || [ ! -f "$IN_FILE" ]; then
  echo "❌ 未找到待签名产物，请先运行 ./scripts/build.sh app 或 ./scripts/build.sh release" >&2
  exit 1
fi

for f in "$SIGN_JAR" "$P12" "$CER" "$P7B"; do
  if [ ! -f "$f" ]; then
    echo "❌ 缺少文件: $f" >&2
    echo "请参考 docs/RELEASE.md 配置 tech.zhongbei.prismredact 专属证书与 Profile。" >&2
    exit 1
  fi
done

KEYSTORE_PASS="${HARMONY_KEYSTORE_PASSWORD:?请设置 HARMONY_KEYSTORE_PASSWORD}"
KEY_ALIAS="${HARMONY_KEY_ALIAS:?请设置 HARMONY_KEY_ALIAS}"
KEY_PASS="${HARMONY_KEY_PASSWORD:-$KEYSTORE_PASS}"

EXT="${IN_FILE##*.}"
BASE_NAME="$(basename "$IN_FILE" ".$EXT")"
OUT_FILE="${2:-$SIGN_DIR/${BASE_NAME%-unsigned}-signed.${EXT}}"
mkdir -p "$(dirname "$OUT_FILE")"

echo "Signing $IN_FILE -> $OUT_FILE"
java -jar "$SIGN_JAR" sign-app \
  -mode localSign \
  -keyAlias "$KEY_ALIAS" \
  -keyPwd "$KEY_PASS" \
  -appCertFile "$CER" \
  -profileFile "$P7B" \
  -inFile "$IN_FILE" \
  -signAlg SHA256withECDSA \
  -keystoreFile "$P12" \
  -keystorePwd "$KEYSTORE_PASS" \
  -outFile "$OUT_FILE" \
  -compatibleVersion "$COMPATIBLE_VERSION" \
  -signCode 1

echo "Verifying $OUT_FILE ..."
java -jar "$SIGN_JAR" verify-app \
  -inFile "$OUT_FILE" \
  -outCertChain "$SIGN_DIR/verify-chain.cer" \
  -outProfile "$SIGN_DIR/verify-profile.p7b"

echo "✅ 签名并验签成功: $OUT_FILE"
