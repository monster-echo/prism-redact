#!/usr/bin/env python3
"""扫描 ArkTS 源码里的图标尺寸，按 12vp 推荐 / 8vp 强制下限分级，并禁止 chevron_* SymbolGlyph 与单字符图标。

支持识别：
- Image(...) 的 .width/.height
- SymbolGlyph($r(...))、SymbolGlyph(SysIcons.*)、SymbolGlyph(expr) 的 .fontSize(<num> | Type.*)
- SysIcons.CHEVRON_* 与 $r('sys.symbol.chevron_*') 混用校验

退出码：发现 <8vp、chevron_* SymbolGlyph 或单字符图标时为 1；仅 8-12vp 警告时为 0。
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else "entry/src/main/ets")
MIN_RECOMMENDED = 12.0
MIN_REQUIRED = 8.0

TYPE_SCALE = {
    "Type.micro": 12.0,
    "Type.caption": 13.0,
    "Type.body": 14.0,
    "Type.subtitle": 16.0,
    "Type.title": 20.0,
    "Type.display": 28.0,
}

# Attempt to refresh Type scale dynamically from Theme.ets if present
theme_path = ROOT / "common" / "Theme.ets"
if theme_path.exists():
    theme_text = theme_path.read_text(encoding="utf-8", errors="replace")
    type_block = re.search(r"class\s+Type\s*\{([^}]+)\}", theme_text)
    if type_block:
        for k, v in re.findall(r"static\s+readonly\s+(\w+)\s*:\s*number\s*=\s*([0-9]+(?:\.[0-9]+)?)", type_block.group(1)):
            TYPE_SCALE[f"Type.{k}"] = float(v)

IMG_RE = re.compile(r"Image\s*\(([^()]|\([^()]*\))*\)")
SIZE_RE = re.compile(r"\.(width|height)\s*\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)")
SYMBOL_CALL_RE = re.compile(r"SymbolGlyph\s*\(([^()\n]*(?:\([^()\n]*\)[^()\n]*)*)\)")
FONT_RE = re.compile(r"\.fontSize\s*\(\s*(Type\.[a-zA-Z_]+|[0-9]+(?:\.[0-9]+)?)\s*\)")
GLYPH_RE = re.compile(r"Text\s*\(\s*['\"]([>‹›→←«»×✕✖⌄⌃▲▼◀▶·+＋✓✔✕✗✘⚙🔒📷📄])['\"]\s*\)")

images = []
symbols = []
glyphs = []

for p in sorted(ROOT.rglob("*.ets")):
    text = p.read_text(encoding="utf-8", errors="replace")
    lines = text.splitlines()

    for m in IMG_RE.finditer(text):
        tail = text[m.end():m.end() + 600]
        chain = tail.split("Image(")[0]
        sizes = SIZE_RE.findall(chain)
        if not sizes:
            continue
        ln = text[:m.start()].count("\n") + 1
        w = next((float(v) for k, v in sizes if k == "width"), None)
        h = next((float(v) for k, v in sizes if k == "height"), None)
        images.append((str(p), ln, w, h, lines[ln - 1].strip()))

    for i, line in enumerate(lines):
        sm = SYMBOL_CALL_RE.search(line)
        if sm:
            arg = sm.group(1).strip()
            block = "\n".join(lines[i:i + 8])
            # Stop at next component constructor to avoid borrowing fontSize from sibling Text
            tail_after = block[sm.end() - sm.start():]
            for sep in ("Text(", "Image(", "Button(", "SymbolGlyph("):
                if sep in tail_after:
                    tail_after = tail_after.split(sep)[0]
            fm = FONT_RE.search(tail_after)
            size = None
            if fm:
                raw_sz = fm.group(1)
                if raw_sz in TYPE_SCALE:
                    size = TYPE_SCALE[raw_sz]
                else:
                    try:
                        size = float(raw_sz)
                    except ValueError:
                        size = None
            symbols.append((str(p), i + 1, arg, size, line.strip()))
        for g in GLYPH_RE.finditer(line):
            glyphs.append((str(p), i + 1, g.group(1), line.strip()))


def side(v):
    return v if v is not None else float("inf")


img_bad = [r for r in images if min(side(r[2]), side(r[3])) < MIN_RECOMMENDED]
sym_bad = [r for r in symbols if r[3] is not None and r[3] < MIN_RECOMMENDED]
chevron_syms = [r for r in symbols if "chevron" in r[2].lower()]

hard = (
    [r for r in images if min(side(r[2]), side(r[3])) < MIN_REQUIRED]
    + [r for r in symbols if r[3] is not None and r[3] < MIN_REQUIRED]
    + chevron_syms
    + glyphs
)

print("== 图标最小尺寸：>=12vp 推荐 / >=8vp 必须 ==")
for label, group in (("Image <12vp", img_bad), ("SymbolGlyph fontSize <12vp", sym_bad)):
    print(f"\n-- {label}: {len(group)} 处")
    for f, ln, *rest in group:
        print(f"  {f}:{ln}  {rest}")

print(f"\n-- chevron_* SymbolGlyph: {len(chevron_syms)} 处（应为 0，改用 16vp 的 ic_chevron_*）")
for f, ln, name, size, src in chevron_syms:
    print(f"  {f}:{ln}  {name}  fontSize={size}")

print(f"\n== 用字符当图标: {len(glyphs)} 处 ==")
for f, ln, g, src in glyphs:
    print(f"  {f}:{ln}  '{g}'   {src[:80]}")

print(
    f"\n统计：Image 带固定尺寸 {len(images)} 处；SymbolGlyph {len(symbols)} 处；"
    f"违反强制线 {len(hard)} 处。"
)
if hard:
    print("结论：FAIL（存在 <8vp 图标、chevron 字形图标或字符图标）")
    sys.exit(1)
print("结论：PASS" if not img_bad and not sym_bad else "结论：PASS（仅推荐值未满足）")
