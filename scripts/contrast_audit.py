#!/usr/bin/env python3
"""
WCAG contrast auditor for Prism Redact UI tokens.

Reads a JSON config of semantic pairs, resolves HarmonyOS-style color resources,
composites alpha, evaluates gradients at every stop, and scans for hardcoded colors
(#hex, rgb/rgba, Color.*) when --fail-on-hardcoded is passed.

Exit codes:
  0  all audited pairs pass
  1  one or more contrast violations
  2  invalid config / unresolved token
  3  hardcoded colors found with --fail-on-hardcoded
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import re
import sys
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable


NAMED = {
    "white": "#FFFFFF",
    "black": "#000000",
    "transparent": "#00000000",
}

HEX_RE = re.compile(r"^#?([0-9a-fA-F]{3,8})$")


def parse_color(value: str, alpha_format: str = "argb") -> tuple[int, int, int, int]:
    """Return (r, g, b, a) with channels 0-255."""
    if value is None:
        raise ValueError("empty color")
    raw = str(value).strip()
    low = raw.lower()
    if low in NAMED:
        raw = NAMED[low]
    if raw.startswith("0x") or raw.startswith("0X"):
        raw = "#" + raw[2:]
    m = HEX_RE.match(raw)
    if not m:
        raise ValueError(f"not a hex color: {value!r}")
    h = m.group(1)
    if len(h) == 3:
        r, g, b = (int(c * 2, 16) for c in h)
        return r, g, b, 255
    if len(h) == 4:
        r, g, b, a = (int(c * 2, 16) for c in h)
        return r, g, b, a
    if len(h) == 6:
        return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255
    if len(h) == 8:
        if alpha_format == "rgba":
            return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), int(h[6:8], 16)
        return int(h[2:4], 16), int(h[4:6], 16), int(h[6:8], 16), int(h[0:2], 16)
    raise ValueError(f"unsupported hex length: {value!r}")


def composite(fg: tuple[int, int, int, int], bg: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
    a = fg[3] / 255.0
    b = bg[3] / 255.0
    out_a = a + b * (1 - a)
    if out_a <= 0:
        return (0, 0, 0, 0)
    out = []
    for i in range(3):
        out.append(round((fg[i] * a + bg[i] * b * (1 - a)) / out_a))
    return (out[0], out[1], out[2], round(out_a * 255))


def flatten(color: tuple[int, int, int, int], canvas: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
    if color[3] == 255:
        return color
    return composite(color, canvas)


def relative_luminance(rgb: tuple[int, int, int, int]) -> float:
    def channel(c: int) -> float:
        v = c / 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4

    return 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2])


def contrast_ratio(a: tuple[int, int, int, int], b: tuple[int, int, int, int]) -> float:
    la = relative_luminance(a)
    lb = relative_luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


ROLE_DEFAULTS = {
    "body": 4.5,
    "large": 3.0,
    "title": 3.0,
    "icon": 3.0,
    "ui": 3.0,
    "control": 4.5,
    "disabled": 0.0,
}


def load_color_json(path: Path) -> dict[str, str]:
    data = json.loads(path.read_text(encoding="utf-8"))
    out: dict[str, str] = {}
    if isinstance(data, dict) and isinstance(data.get("color"), list):
        for item in data["color"]:
            if isinstance(item, dict) and "name" in item and "value" in item:
                out[str(item["name"])] = str(item["value"])
    elif isinstance(data, dict):
        for k, v in data.items():
            if isinstance(v, str):
                out[str(k)] = v
    return out


def discover_tokens(project: Path) -> tuple[dict[str, str], dict[str, str], list[Path]]:
    base: dict[str, str] = {}
    dark: dict[str, str] = {}
    used: list[Path] = []
    candidates = sorted(project.glob("**/resources/base/element/color.json"))
    for p in candidates:
        if "node_modules" in p.parts or "/build/" in str(p) or ".test" in p.parts:
            continue
        base.update(load_color_json(p))
        used.append(p)
    for qualifier in ("dark", "night"):
        for p in sorted(project.glob(f"**/resources/{qualifier}/element/color.json")):
            if "node_modules" in p.parts or "/build/" in str(p) or ".test" in p.parts:
                continue
            dark.update(load_color_json(p))
            used.append(p)
    return base, dark, used


class Palette:
    def __init__(self, base: dict[str, str], dark: dict[str, str], alpha_format: str, canvas: dict[str, str]):
        self.base = base
        self.dark = dark
        self.alpha_format = alpha_format
        self.canvas = canvas

    def resolve(self, value: str, theme: str) -> str:
        if value is None:
            raise ValueError("missing color")
        raw = str(value).strip()
        if raw.startswith("#") or raw.lower() in NAMED or raw.startswith("0x"):
            return raw
        table = self.dark if theme == "dark" and self.dark else self.base
        if raw in table:
            return table[raw]
        if raw in self.base:
            return self.base[raw]
        raise KeyError(f"token not found in {theme}: {raw}")

    def canvas_for(self, theme: str) -> tuple[int, int, int, int]:
        return parse_color(self.canvas.get(theme, "#FFFFFF"), self.alpha_format)


@dataclass
class Result:
    name: str
    role: str
    theme: str
    fg: str
    bg: str
    ratio: float
    minimum: float
    passed: bool
    note: str = ""


def threshold_for(pair: dict, defaults: dict[str, float]) -> tuple[float, list[str]]:
    warnings: list[str] = []
    role = str(pair.get("role", "body"))
    minimum = float(pair.get("min", defaults.get(role, ROLE_DEFAULTS.get(role, 4.5))))
    if minimum < 1.0:
        raise ValueError(f"{pair.get('name', '?')}: minimum must be >= 1.0, got {minimum}")
    if role == "control" and minimum < 4.5:
        warnings.append(f"control label threshold {minimum}:1 is below WCAG 1.4.3's 4.5:1")
    if role in ("icon", "ui") and minimum < 3.0:
        warnings.append(f"{role} threshold {minimum}:1 is below WCAG 1.4.11's 3:1")
    if role == "body" and minimum < 4.5:
        warnings.append(f"body threshold {minimum}:1 is below WCAG 1.4.3's 4.5:1")
    return minimum, warnings


def audit_pair(pair: dict, palette: Palette, defaults: dict[str, float]) -> tuple[Result, list[str]]:
    name = str(pair.get("name") or "unnamed")
    role = str(pair.get("role", "body"))
    theme = str(pair.get("theme", "light"))
    fg_raw = palette.resolve(str(pair["fg"]), theme)
    bg_raw = pair["bg"]
    canvas_name = pair.get("canvas")
    canvas = (
        parse_color(palette.resolve(str(canvas_name), theme), palette.alpha_format)
        if canvas_name
        else palette.canvas_for(theme)
    )
    minimum, warnings = threshold_for(pair, defaults)
    bg_values = bg_raw if isinstance(bg_raw, list) else [bg_raw]
    worst = None
    for idx, value in enumerate(bg_values):
        bg_resolved = palette.resolve(str(value), theme)
        bg = flatten(parse_color(bg_resolved, palette.alpha_format), canvas)
        fg_over_bg = composite(parse_color(fg_raw, palette.alpha_format), bg)
        ratio = contrast_ratio(fg_over_bg, bg)
        if worst is None or ratio < worst[0]:
            worst = (ratio, bg_resolved, idx)
    assert worst is not None
    ratio, bg_used, idx = worst
    passed = ratio + 1e-9 >= minimum
    note = ""
    if len(bg_values) > 1:
        note = f"worst of {len(bg_values)} gradient stops (stop {idx})"
    if parse_color(fg_raw, palette.alpha_format)[3] < 255:
        note = (note + "; " if note else "") + "foreground alpha composited"
    if parse_color(bg_used, palette.alpha_format)[3] < 255:
        note = (note + "; " if note else "") + "background alpha composited over canvas"
    return Result(name, role, theme, fg_raw, bg_used, ratio, minimum, passed, note), warnings


def find_hardcoded(project: Path, exts: Iterable[str], excludes: Iterable[str] = ()) -> list[dict]:
    exts = tuple(exts)
    hits: list[dict] = []
    skip_parts = {"node_modules", ".git", "build", "dist", ".hvigor", "oh_modules", ".test"}
    color_literal = re.compile(
        r"#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b"
        r"|rgba?\s*\([^)]+\)"
        r"|\bColor\.[A-Za-z]+\b"
    )
    for path in sorted(project.rglob("*")):
        if not path.is_file() or path.suffix not in exts:
            continue
        if any(part in skip_parts for part in path.parts):
            continue
        rel = str(path.relative_to(project))
        if any(fnmatch.fnmatch(rel, pat) for pat in excludes):
            continue
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for lineno, line in enumerate(lines, 1):
            code = re.sub(r"//.*$", "", line)
            for m in color_literal.finditer(code):
                hits.append({
                    "file": rel,
                    "line": lineno,
                    "color": m.group(0),
                    "snippet": line.strip()[:160],
                })
    return hits


def find_filled_controls(project: Path, excludes: Iterable[str] = ()) -> list[dict]:
    hits: list[dict] = []
    white = re.compile(r"fontColor\([^\n]*(?:on_accent|Color\.White|#FFFFFF|#FFF\b)")
    token = re.compile(r"\$r\('app\.color\.([A-Za-z0-9_]+)'\)")
    literal = re.compile(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b")
    skip_parts = {"node_modules", ".git", "build", "dist", ".hvigor", "oh_modules", ".test"}
    for path in sorted(project.rglob("*.ets")):
        if any(part in skip_parts for part in path.parts):
            continue
        rel = str(path.relative_to(project))
        if any(fnmatch.fnmatch(rel, pat) for pat in excludes):
            continue
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for i, line in enumerate(lines):
            if not white.search(line):
                continue
            for j in range(max(0, i - 12), min(len(lines), i + 4)):
                bgline = lines[j]
                if "backgroundColor(" not in bgline and "linearGradient(" not in bgline:
                    continue
                names = token.findall(bgline)
                if names:
                    for name in names:
                        hits.append({
                            "file": rel, "line": i + 1,
                            "fg": "on_accent", "bg": name,
                            "snippet": line.strip()[:140],
                        })
                else:
                    for lit in literal.findall(bgline):
                        hits.append({
                            "file": rel, "line": i + 1,
                            "fg": "on_accent", "bg": lit,
                            "snippet": line.strip()[:140],
                        })
                break
    seen = set()
    out = []
    for h in hits:
        key = (h["file"], h["line"], h["fg"], h["bg"])
        if key in seen:
            continue
        seen.add(key)
        out.append(h)
    return out


def render_markdown(results: list[Result], warnings: list[str], hardcoded: list[dict], filled: list[dict], project: Path) -> str:
    failures = [r for r in results if not r.passed]
    lines = [
        "# Contrast audit",
        "",
        f"- Project: `{project}`",
        f"- Generated: {datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')}",
        f"- Pairs: {len(results)} · passed: {len(results) - len(failures)} · failed: {len(failures)}",
        "",
        "## Results",
        "",
        "| Pair | Role | Theme | Ratio | Min | Result | Note |",
        "| --- | --- | --- | ---: | ---: | --- | --- |",
    ]
    for r in results:
        lines.append(
            f"| {r.name} | {r.role} | {r.theme} | {r.ratio:.2f}:1 | {r.minimum:.1f}:1 | "
            f"{'PASS' if r.passed else 'FAIL'} | {r.note} |"
        )
    if warnings:
        lines += ["", "## Warnings", ""] + [f"- {w}" for w in warnings]
    if filled:
        lines += ["", "## Filled controls", "", "| File:line | Background | Snippet |", "| --- | --- | --- |"]
        for h in filled[:60]:
            snippet = h["snippet"].replace("|", "\\|")
            lines.append(f"| `{h['file']}:{h['line']}` | `{h['bg']}` | `{snippet}` |")
    if hardcoded:
        lines += ["", "## Hardcoded colors", "", "| File:line | Color | Snippet |", "| --- | --- | --- |"]
        for h in hardcoded[:80]:
            snippet = h["snippet"].replace("|", "\\|")
            lines.append(f"| `{h['file']}:{h['line']}` | `{h['color']}` | `{snippet}` |")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Audit UI color pairs against WCAG contrast thresholds.")
    ap.add_argument("project", nargs="?", default=".", help="app project root")
    ap.add_argument("--config", required=True, help="JSON config with semantic fg/bg pairs")
    ap.add_argument("--out", default="audit", help="directory for contrast-report.md/.json")
    ap.add_argument("--fail-on-hardcoded", action="store_true", help="exit 3 if literal colors are found")
    ap.add_argument("--no-scan", action="store_true", help="skip hardcoded color scan")
    ap.add_argument("--exclude", default="", help="comma-separated globs to skip in source scans")
    ap.add_argument("--extensions", default=".ets,.ts,.tsx,.jsx,.css,.html,.xml",
                    help="comma-separated source extensions to scan")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args(argv)

    project = Path(args.project).resolve()
    if not project.exists():
        print(f"error: project not found: {project}", file=sys.stderr)
        return 2

    base, dark, token_files = discover_tokens(project)
    if not token_files:
        print("error: no resources/*/element/color.json found", file=sys.stderr)
        return 2

    cfg_path = Path(args.config).resolve()
    try:
        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"error: cannot read config {cfg_path}: {exc}", file=sys.stderr)
        return 2

    alpha_format = str(cfg.get("alpha_format", "argb")).lower()
    defaults = dict(ROLE_DEFAULTS)
    defaults.update({str(k): float(v) for k, v in (cfg.get("defaults") or {}).items()})
    palette = Palette(base, dark, alpha_format, cfg.get("canvas") or {"light": "#FFFFFF", "dark": "#000000"})

    results: list[Result] = []
    warnings: list[str] = []
    for pair in cfg.get("pairs") or []:
        if not isinstance(pair, dict) or "fg" not in pair or "bg" not in pair:
            continue
        try:
            result, pair_warnings = audit_pair(pair, palette, defaults)
        except (KeyError, ValueError) as exc:
            print(f"error: {pair.get('name', '?')}: {exc}", file=sys.stderr)
            return 2
        results.append(result)
        warnings.extend(pair_warnings)

    if not results:
        print("error: config has no usable pairs", file=sys.stderr)
        return 2

    raw_excludes = cfg.get("scan_exclude", []) or []
    excludes = [str(e).strip() for e in raw_excludes if str(e).strip()]
    excludes += [e.strip() for e in args.exclude.split(",") if e.strip()]
    hardcoded: list[dict] = []
    filled: list[dict] = []
    if not args.no_scan:
        exts = [e.strip() for e in args.extensions.split(",") if e.strip()]
        hardcoded = find_hardcoded(project, exts, excludes)
        filled = find_filled_controls(project, excludes)

    failures = [r for r in results if not r.passed]
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "contrast-report.md").write_text(
        render_markdown(results, warnings, hardcoded, filled, project), encoding="utf-8")
    (out_dir / "contrast-report.json").write_text(json.dumps({
        "project": str(project),
        "generated": datetime.now(timezone.utc).isoformat(),
        "results": [r.__dict__ for r in results],
        "warnings": warnings,
        "hardcoded": hardcoded,
        "filled_controls": filled,
    }, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if not args.quiet:
        print(f"{'PAIR':46} {'ROLE':8} {'RATIO':>8}  MIN   RESULT")
        for r in results:
            print(f"{r.name[:46]:46} {r.role:8} {r.ratio:7.2f}:1  {r.minimum:3.1f}  "
                  f"{'PASS' if r.passed else 'FAIL'}")
        print(f"\n{len(results) - len(failures)}/{len(results)} pass; report: {out_dir / 'contrast-report.md'}")
        if hardcoded:
            print(f"{len(hardcoded)} hardcoded color(s) found"
                  + (" (failing because --fail-on-hardcoded)" if args.fail_on_hardcoded else ""))

    if failures:
        return 1
    if hardcoded and args.fail_on_hardcoded:
        return 3
    return 0


if __name__ == "__main__":
    sys.exit(main())
