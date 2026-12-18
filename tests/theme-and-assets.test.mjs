import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const APP_ROOT = path.resolve(__dirname, '..');
const ETS_ROOT = path.join(APP_ROOT, 'entry/src/main/ets');
const BASE_COLOR_JSON = path.join(APP_ROOT, 'entry/src/main/resources/base/element/color.json');
const DARK_COLOR_JSON = path.join(APP_ROOT, 'entry/src/main/resources/dark/element/color.json');

const REQUIRED_COLOR_TOKENS = [
  'start_window_background',
  'bg_primary',
  'bg_card',
  'bg_subtle',
  'bg_canvas_stage',
  'ink_primary',
  'ink_secondary',
  'ink_muted',
  'line_subtle',
  'accent_solid',
  'accent_text',
  'accent_soft',
  'vault_teal',
  'vault_teal_text',
  'vault_teal_soft',
  'redact_obsidian',
  'pii_amber',
  'pii_amber_solid',
  'pii_amber_soft',
  'pro_gold_solid',
  'pro_gold_text',
  'pro_gold_soft',
  'danger_solid',
  'danger_text',
  'on_accent',
  'scrim',
  'transparent'
];

function walkFiles(dir, exts) {
  if (!fs.existsSync(dir)) return [];
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkFiles(full, exts));
    } else if (exts.some((ext) => entry.name.endsWith(ext))) {
      out.push(full);
    }
  }
  return out.sort();
}

function stripComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
}

function loadColorJson(filePath) {
  assert.ok(fs.existsSync(filePath), `Missing color resource file: ${filePath}`);
  const raw = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  const map = new Map();
  for (const item of raw.color || []) {
    map.set(item.name, item.value);
  }
  return map;
}

function parseColor(str) {
  const h = str.replace(/^#/, '');
  if (h.length === 6) {
    return {
      r: parseInt(h.slice(0, 2), 16),
      g: parseInt(h.slice(2, 4), 16),
      b: parseInt(h.slice(4, 6), 16),
      a: 1.0
    };
  }
  if (h.length === 8) {
    return {
      a: parseInt(h.slice(0, 2), 16) / 255.0,
      r: parseInt(h.slice(2, 4), 16),
      g: parseInt(h.slice(4, 6), 16),
      b: parseInt(h.slice(6, 8), 16)
    };
  }
  throw new Error(`Unsupported color literal: ${str}`);
}

function compositeOver(fg, bg) {
  return {
    r: fg.r * fg.a + bg.r * (1 - fg.a),
    g: fg.g * fg.a + bg.g * (1 - fg.a),
    b: fg.b * fg.a + bg.b * (1 - fg.a),
    a: 1.0
  };
}

function relativeLuminance({ r, g, b }) {
  const ch = (v) => {
    const s = v / 255.0;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
}

function contrastRatio(fgStr, bgStr, canvasStr = '#FFFFFF') {
  const canvas = parseColor(canvasStr);
  const bg = compositeOver(parseColor(bgStr), canvas);
  const fg = compositeOver(parseColor(fgStr), bg);
  const l1 = relativeLuminance(fg);
  const l2 = relativeLuminance(bg);
  const [hi, lo] = l1 >= l2 ? [l1, l2] : [l2, l1];
  return (hi + 0.05) / (lo + 0.05);
}

function readPngDimensions(filePath) {
  assert.ok(fs.existsSync(filePath), `Missing PNG file: ${path.relative(APP_ROOT, filePath)}`);
  const buf = fs.readFileSync(filePath);
  assert.ok(buf.length >= 24, `PNG too small: ${filePath}`);
  assert.equal(buf.subarray(0, 8).toString('hex'), '89504e470d0a1a0a', `Invalid PNG signature: ${filePath}`);
  assert.equal(buf.subarray(12, 16).toString('ascii'), 'IHDR', `Missing IHDR chunk: ${filePath}`);
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
    bytes: buf
  };
}

const baseColors = loadColorJson(BASE_COLOR_JSON);
const darkColors = loadColorJson(DARK_COLOR_JSON);
const allEtsSourceFiles = walkFiles(ETS_ROOT, ['.ets', '.ts']);

test('1. Zero hardcoded hex, rgb, rgba, or Color.* literals anywhere in entry/src/main/ets (including Theme.ets)', () => {
  const themePath = path.join(ETS_ROOT, 'common/Theme.ets');
  assert.ok(fs.existsSync(themePath), 'Expected entry/src/main/ets/common/Theme.ets to exist');
  const themeSrc = stripComments(fs.readFileSync(themePath, 'utf8'));
  for (const sym of ['class Space', 'class Radius', 'class Type', 'class ModalSpec', 'resolveColor']) {
    assert.ok(themeSrc.includes(sym), `Theme.ets must define ${sym}`);
  }

  const literalRe = /#[0-9a-fA-F]{3,8}\b|rgba?\s*\([^)]+\)|\bColor\.[A-Za-z]+\b/g;
  const violations = [];
  for (const file of allEtsSourceFiles) {
    const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
    lines.forEach((line, idx) => {
      const code = line.replace(/\/\/.*$/, '');
      literalRe.lastIndex = 0;
      let m;
      while ((m = literalRe.exec(code)) !== null) {
        violations.push(`${path.relative(APP_ROOT, file)}:${idx + 1} -> ${m[0]}`);
      }
    });
  }
  assert.deepEqual(violations, [], `Found hardcoded color literals:\n${violations.join('\n')}`);
});

test('2. Declarative UI directories (pages, components, widget) must not call Theme.resolveColor', () => {
  const uiDirs = ['pages', 'components', 'widget'];
  const violations = [];
  for (const sub of uiDirs) {
    const dir = path.join(ETS_ROOT, sub);
    assert.ok(fs.existsSync(dir), `Expected directory entry/src/main/ets/${sub} to exist`);
    const files = walkFiles(dir, ['.ets', '.ts']);
    assert.ok(files.length > 0, `Expected UI files in entry/src/main/ets/${sub}`);
    for (const file of files) {
      const code = stripComments(fs.readFileSync(file, 'utf8'));
      if (code.includes('Theme.resolveColor') || code.includes('resolveColor(')) {
        violations.push(path.relative(APP_ROOT, file));
      }
    }
  }
  assert.deepEqual(violations, [], `Declarative UI files must use $r('app.color.*') instead of resolveColor:\n${violations.join('\n')}`);
});

test('3. base/element/color.json & dark/element/color.json are 100% symmetric and cover SPEC §5.1', () => {
  const baseKeys = [...baseColors.keys()].sort();
  const darkKeys = [...darkColors.keys()].sort();
  assert.deepEqual(baseKeys, darkKeys, 'base and dark color.json keys must match 1:1');

  const missingRequired = REQUIRED_COLOR_TOKENS.filter((k) => !baseColors.has(k));
  assert.deepEqual(missingRequired, [], `Missing required SPEC §5.1 color tokens: ${missingRequired.join(', ')}`);

  const validHex = /^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/;
  for (const key of baseKeys) {
    assert.match(baseColors.get(key), validHex, `Invalid base hex for ${key}`);
    assert.match(darkColors.get(key), validHex, `Invalid dark hex for ${key}`);
  }
});

test('4. Every $r("app.color.*") reference across entry/src/main/ets resolves in both base and dark', () => {
  const refRe = /\$r\(\s*['"]app\.color\.([a-zA-Z0-9_]+)['"]\s*\)/g;
  const unresolved = [];
  for (const file of allEtsSourceFiles) {
    const code = stripComments(fs.readFileSync(file, 'utf8'));
    let m;
    while ((m = refRe.exec(code)) !== null) {
      const token = m[1];
      if (!baseColors.has(token) || !darkColors.has(token)) {
        unresolved.push(`${path.relative(APP_ROOT, file)} -> app.color.${token}`);
      }
    }
  }
  assert.deepEqual(unresolved, [], `Unresolved app.color tokens:\n${unresolved.join('\n')}`);
});

test('5. Light & Dark semantic color pairs meet WCAG 2.2 AA contrast thresholds', () => {
  const pairs = [
    ['ink_primary', 'bg_primary', 4.5, null],
    ['ink_primary', 'bg_card', 4.5, null],
    ['ink_primary', 'bg_subtle', 4.5, null],
    ['ink_secondary', 'bg_primary', 4.5, null],
    ['ink_secondary', 'bg_card', 4.5, null],
    ['ink_muted', 'bg_primary', 4.5, null],
    ['ink_muted', 'bg_card', 4.5, null],
    ['on_accent', 'accent_solid', 4.5, null],
    ['accent_text', 'bg_primary', 4.5, null],
    ['accent_text', 'bg_card', 4.5, null],
    ['accent_text', 'bg_subtle', 4.5, null],
    ['accent_text', 'accent_soft', 4.5, 'bg_card'],
    ['on_accent', 'vault_teal', 4.5, null],
    ['vault_teal_text', 'bg_card', 4.5, null],
    ['vault_teal_text', 'vault_teal_soft', 4.5, 'bg_card'],
    ['on_accent', 'redact_obsidian', 4.5, null],
    ['on_accent', 'pii_amber_solid', 4.5, null],
    ['pii_amber', 'bg_card', 4.5, null],
    ['pii_amber', 'pii_amber_soft', 4.5, 'bg_card'],
    ['on_accent', 'pro_gold_solid', 4.5, null],
    ['pro_gold_text', 'bg_card', 4.5, null],
    ['pro_gold_text', 'pro_gold_soft', 4.5, 'bg_card'],
    ['on_accent', 'danger_solid', 4.5, null],
    ['danger_text', 'bg_card', 4.5, null]
  ];

  const failures = [];
  for (const [themeName, palette, defaultCanvas] of [
    ['Light', baseColors, '#FFFFFF'],
    ['Dark', darkColors, '#000000']
  ]) {
    for (const [fgKey, bgKey, minRatio, canvasKey] of pairs) {
      const fg = palette.get(fgKey);
      const bg = palette.get(bgKey);
      const canvas = canvasKey ? palette.get(canvasKey) : defaultCanvas;
      const ratio = contrastRatio(fg, bg, canvas);
      if (ratio < minRatio) {
        failures.push(`[${themeName}] ${fgKey} on ${bgKey}: ${ratio.toFixed(2)}:1 < ${minRatio}:1`);
      }
    }
  }
  assert.deepEqual(failures, [], `Contrast failures:\n${failures.join('\n')}`);
});

test('6. App Logo assets exist across AppScope, entry, and design/ with matching high-res sources and filled SVGs', () => {
  const storeIcon = readPngDimensions(path.join(APP_ROOT, 'design/app_icon_512.png'));
  assert.equal(storeIcon.width, 512, 'design/app_icon_512.png width must be 512');
  assert.equal(storeIcon.height, 512, 'design/app_icon_512.png height must be 512');

  const appBg = readPngDimensions(path.join(APP_ROOT, 'AppScope/resources/base/media/background.png'));
  const appFg = readPngDimensions(path.join(APP_ROOT, 'AppScope/resources/base/media/foreground.png'));
  const entryBg = readPngDimensions(path.join(APP_ROOT, 'entry/src/main/resources/base/media/background.png'));
  const entryFg = readPngDimensions(path.join(APP_ROOT, 'entry/src/main/resources/base/media/foreground.png'));

  assert.equal(appBg.width, 1024, 'AppScope background.png must be 1024x1024');
  assert.equal(appFg.width, 1024, 'AppScope foreground.png must be 1024x1024');
  assert.ok(appBg.bytes.equals(entryBg.bytes), 'AppScope and entry background.png must be byte-identical');
  assert.ok(appFg.bytes.equals(entryFg.bytes), 'AppScope and entry foreground.png must be byte-identical');

  const startIcon = readPngDimensions(path.join(APP_ROOT, 'entry/src/main/resources/base/media/startIcon.png'));
  assert.ok(startIcon.width >= 256 && startIcon.height >= 256, 'startIcon.png must be >= 256x256');

  const brandIcon = readPngDimensions(path.join(APP_ROOT, 'entry/src/main/resources/base/media/ic_brand_prism.png'));
  assert.ok(brandIcon.width >= 192 && brandIcon.height >= 192, 'ic_brand_prism.png must be >= 192x192');

  for (const svgName of ['ic_chevron_right.svg', 'ic_chevron_left.svg', 'ic_back.svg', 'ic_close.svg']) {
    const svgPath = path.join(APP_ROOT, 'entry/src/main/resources/base/media', svgName);
    assert.ok(fs.existsSync(svgPath), `Missing filled SVG icon: ${svgName}`);
    const svg = fs.readFileSync(svgPath, 'utf8');
    assert.match(svg, /<path\b/, `${svgName} must contain a filled <path>`);
  }
});

test('7. Zero Unicode Emoji or single-glyph text icons and zero chevron_* SymbolGlyph across entry/src/main/ets', () => {
  const widgetFile = path.join(ETS_ROOT, 'widget/pages/PrismRedactCard2x2.ets');
  assert.ok(fs.existsSync(widgetFile), 'Expected PrismRedactCard2x2.ets to exist');

  const emojiRe = /[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]/u;
  const singleGlyphRe = /Text\s*\(\s*['"]([>‹›→←«»×✕✖⌄⌃▲▼◀▶·+＋✓✔✗✘⚙🔒📷📄])['"]\s*\)/g;
  const chevronSymRe = /SymbolGlyph\s*\(\s*\$r\(\s*['"][^'"]*chevron[^'"]*['"]/g;

  const violations = [];
  for (const file of allEtsSourceFiles) {
    const text = fs.readFileSync(file, 'utf8');
    const rel = path.relative(APP_ROOT, file);
    if (emojiRe.test(text)) {
      violations.push(`${rel}: contains Unicode Emoji character`);
    }
    let m;
    while ((m = singleGlyphRe.exec(text)) !== null) {
      violations.push(`${rel}: single-glyph Text icon '${m[1]}'`);
    }
    while ((m = chevronSymRe.exec(text)) !== null) {
      violations.push(`${rel}: forbidden chevron SymbolGlyph`);
    }
  }
  assert.deepEqual(violations, [], `Icon / Emoji violations:\n${violations.join('\n')}`);
});
