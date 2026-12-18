#!/bin/bash
# 本地及 CI 预检 whatsnew/*.txt：模拟 workflow "Set release notes (whatsnew)" 的读取与 500 字符截断逻辑。
# 用法: ./scripts/check-whatsnew.sh
set -euo pipefail

fail=0
shopt -s nullglob
FILES=(whatsnew/*.txt)
if [ ${#FILES[@]} -eq 0 ]; then
  echo "❌ 仓库根目录没有 whatsnew/*.txt"
  exit 1
fi

echo "== 内容预检 =="
for LANG_FILE in "${FILES[@]}"; do
  LANGCODE=$(basename "$LANG_FILE" .txt)
  if ! echo "$LANGCODE" | grep -qE '^[a-z]{2}(-[A-Z]{2})?$'; then
    echo "⚠️  语言码 '$LANGCODE' 不是常见格式（如 zh-CN / en-US）"
  fi
  CONTENT=$(python3 -c 'import sys; sys.stdout.write(open(sys.argv[1], encoding="utf-8").read().replace("\r", ""))' "$LANG_FILE")
  CHARS=$(python3 -c 'import sys; print(len(sys.argv[1]))' "$CONTENT")
  BYTES=$(printf %s "$CONTENT" | wc -c | tr -d ' ')
  if [ "$CHARS" -eq 0 ]; then
    echo "❌ $LANG_FILE 内容为空"
    fail=1
    continue
  fi
  if [ "$CHARS" -gt 500 ]; then
    echo "❌ $LANG_FILE 超过 AGC 500 字符限制（实际 $CHARS 字符）"
    fail=1
    continue
  fi
  CR_LINES=$(grep -c $'\r' "$LANG_FILE" 2>/dev/null || true)
  if [ "${CR_LINES:-0}" -gt 0 ]; then
    echo "⚠️  $LANG_FILE 含 CRLF 行尾 $CR_LINES 行（建议转为 LF）"
  fi
  if command -v jq >/dev/null 2>&1; then
    PAYLOAD=$(jq -n --arg lang "$LANGCODE" --arg nf "$CONTENT" '{lang:$lang,newFeatures:$nf}')
    if ! echo "$PAYLOAD" | jq -e . >/dev/null 2>&1; then
      echo "❌ $LANG_FILE 生成的 JSON 载荷不合法"
      fail=1
      continue
    fi
  else
    python3 -c 'import json,sys; json.dumps({"lang": sys.argv[1], "newFeatures": sys.argv[2]})' "$LANGCODE" "$CONTENT"
  fi
  echo "✅ $LANG_FILE → lang=$LANGCODE (字符: $CHARS, 字节: $BYTES)"
done

if [ "$fail" -ne 0 ]; then
  echo "❌ whatsnew 预检未通过"
  exit 1
fi
echo "✅ whatsnew 预检全部通过"
