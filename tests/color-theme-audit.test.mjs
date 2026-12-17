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
const COLORS_TS = path.join(ETS_ROOT, 'common/Colors.ts');

function walkFiles(dir, exts) {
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

function loadColorJson(filePath) {
  const raw = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  const map = new Map();
  for (const item of raw.color || []) {
    map.set(item.name, item.value);
  }
  return map;
}

function loadColorsTs() {
  const text = fs.readFileSync(COLORS_TS, 'utf8');
  const map = new Map();
  const re = /static readonly (\w+)\s*:\s*string\s*=\s*'([^']+)'/g;
  let m;
  while ((m = re.exec(text)) !== null) {
    map.set(m[1], m[2]);
  }
  return map;
}

function parseColor(str) {
  if (str.startsWith('rgba(')) {
    const parts = str.slice(5, -1).split(',').map((s) => Number(s.trim()));
    return { r: parts[0], g: parts[1], b: parts[2], a: parts[3] };
  }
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
    // ArkTS / HarmonyOS color format is #AARRGGBB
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

const baseColors = loadColorJson(BASE_COLOR_JSON);
const darkColors = loadColorJson(DARK_COLOR_JSON);
const colorsTs = loadColorsTs();
const allSourceFiles = walkFiles(ETS_ROOT, ['.ets', '.ts']);

test('1. Zero hardcoded hex / rgb / rgba / Color.* literals outside Colors.ts', () => {
  const violations = [];
  const literalRe = /#[0-9a-fA-F]{3,8}\b|rgba?\([^)]+\)|\bColor\.[A-Za-z]+/g;
  for (const file of allSourceFiles) {
    if (file === COLORS_TS) continue;
    const lines = fs.readFileSync(file, 'utf8').split('\n');
    lines.forEach((line, idx) => {
      // Ignore single-line comments
      const code = line.replace(/\/\/.*$/, '');
      let m;
      while ((m = literalRe.exec(code)) !== null) {
        violations.push(`${path.relative(APP_ROOT, file)}:${idx + 1} -> ${m[0]}`);
      }
    });
  }
  assert.deepEqual(
    violations,
    [],
    `Found hardcoded colors outside Colors.ts:\n${violations.join('\n')}`
  );
});

test('2. base/element/color.json and dark/element/color.json have 100% symmetric valid tokens', () => {
  const baseKeys = [...baseColors.keys()].sort();
  const darkKeys = [...darkColors.keys()].sort();
  assert.deepEqual(baseKeys, darkKeys, 'base and dark color.json token names must match 1:1');

  const validHex = /^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/;
  for (const key of baseKeys) {
    assert.match(baseColors.get(key), validHex, `Invalid base hex for ${key}`);
    assert.match(darkColors.get(key), validHex, `Invalid dark hex for ${key}`);
  }
});

test('3. Every $r("app.color.*") reference across the app exists in both base & dark color.json', () => {
  const missing = [];
  const refRe = /\$r\(['"]app\.color\.([a-zA-Z0-9_]+)['"]\)/g;
  for (const file of allSourceFiles) {
    const raw = fs.readFileSync(file, 'utf8');
    const code = raw.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
    let m;
    while ((m = refRe.exec(code)) !== null) {
      const token = m[1];
      if (!baseColors.has(token) || !darkColors.has(token)) {
        missing.push(`${path.relative(APP_ROOT, file)} -> app.color.${token}`);
      }
    }
  }
  assert.deepEqual(missing, [], `Undefined theme tokens:\n${missing.join('\n')}`);
});

test('4. Adaptive Light/Dark pages use $r("app.color.*") instead of hardcoded Colors.* tokens', () => {
  // Forbidden dark/brand hardcoded tokens on adaptive Light/Dark pages
  const forbiddenOnAdaptive = new Set([
    'studioBg', 'studioPanel', 'studioCard', 'studioElevated', 'studioLine',
    'studioInk', 'studioSub', 'studioMuted',
    'modalGlass', 'modalCard', 'modalCardActive', 'modalBorder', 'modalDivider',
    'accent', 'accentSoftBg', 'prismBlue', 'prismBlueStrong', 'prismBlueLight',
    'proGoldSolid', 'proGoldSoftBg', 'customLutChip', 'tallyLiveDot', 'tallyRec'
  ]);

  const checkAdaptiveSlice = (relPath, text) => {
    const hits = [];
    const lines = text.split('\n');
    const re = /\bColors\.(\w+)/g;
    lines.forEach((line, idx) => {
      let m;
      while ((m = re.exec(line)) !== null) {
        if (forbiddenOnAdaptive.has(m[1])) {
          hits.push(`${relPath}:${idx + 1} -> Colors.${m[1]}`);
        }
      }
    });
    return hits;
  };

  const violations = [];
  // SettingsPages.ets and NativeRows.ets are 100% adaptive
  for (const rel of [
    'entry/src/main/ets/pages/SettingsPages.ets',
    'entry/src/main/ets/components/NativeRows.ets'
  ]) {
    violations.push(...checkAdaptiveSlice(rel, fs.readFileSync(path.join(APP_ROOT, rel), 'utf8')));
  }

  // ObsManualPage (second struct in ObsPages.ets) is adaptive; ObsScanPage is fixed black camera viewfinder
  const obsText = fs.readFileSync(path.join(APP_ROOT, 'entry/src/main/ets/pages/ObsPages.ets'), 'utf8');
  const manualIdx = obsText.indexOf('export struct ObsManualPage');
  assert.ok(manualIdx > 0, 'ObsManualPage must exist in ObsPages.ets');
  violations.push(...checkAdaptiveSlice('ObsPages.ets (ObsManualPage)', obsText.slice(manualIdx)));

  // ProPage.ets is adaptive except its intentionally fixed-dark heroCard() banner
  const proText = fs.readFileSync(path.join(APP_ROOT, 'entry/src/main/ets/pages/ProPage.ets'), 'utf8');
  const heroStart = proText.indexOf('private heroCard()');
  const benefitStart = proText.indexOf('private benefitCard()');
  assert.ok(heroStart > 0 && benefitStart > heroStart);
  const proAdaptiveOnly = proText.slice(0, heroStart) + proText.slice(benefitStart);
  violations.push(...checkAdaptiveSlice('ProPage.ets (adaptive sections)', proAdaptiveOnly));

  assert.deepEqual(
    violations,
    [],
    `Adaptive Light/Dark pages contain hardcoded Colors.* instead of $r('app.color.*'):\n${violations.join('\n')}`
  );
});

test('5. All Light & Dark theme token foreground/background pairs meet Huawei UX (>=3.0) & WCAG AA (>=4.5)', () => {
  const semanticPairs = [
    // [fgToken, bgToken, minRatio, label]
    ['text_primary', 'bg_primary', 4.5, 'primary text on page bg'],
    ['text_primary', 'bg_secondary', 4.5, 'primary text on card bg'],
    ['text_primary', 'bg_elevated', 4.5, 'primary text on elevated bg'],
    ['text_secondary', 'bg_primary', 4.5, 'secondary text on page bg'],
    ['text_secondary', 'bg_secondary', 4.5, 'secondary text on card bg'],
    ['text_muted', 'bg_primary', 4.5, 'muted text on page bg'],
    ['text_muted', 'bg_secondary', 4.5, 'muted text on card bg'],
    ['accent_blue', 'bg_primary', 4.5, 'accent link on page bg'],
    ['accent_blue', 'bg_secondary', 4.5, 'accent link on card bg'],
    ['pro_gold_text', 'bg_primary', 4.5, 'pro gold text on page bg'],
    ['pro_gold_text', 'bg_secondary', 4.5, 'pro gold text on card bg'],
    ['pro_gold_text', 'pro_gold_soft_bg', 4.5, 'pro gold badge on soft gold bg'],
    ['tally_live', 'bg_primary', 3.0, 'tally live icon on page bg'],
    ['tally_live', 'bg_secondary', 3.0, 'tally live icon on card bg'],
    ['danger', 'bg_primary', 4.5, 'danger text on page bg'],
    ['danger', 'bg_secondary', 4.5, 'danger text on card bg'],
    ['#FFFFFF', 'accent_solid', 4.5, 'white on accent_solid button'],
    ['#FFFFFF', 'pro_gold_solid', 4.5, 'white on pro_gold_solid button'],
    ['#FFFFFF', 'danger_solid', 4.5, 'white on danger_solid button'],
    ['#FFFFFF', 'bg_studio_elevated', 4.5, 'white on bg_studio_elevated pill'],
    ['studio_ink', 'bg_studio', 4.5, 'studio_ink on bg_studio'],
    ['studio_ink', 'bg_studio_card', 4.5, 'studio_ink on bg_studio_card'],
    ['studio_sub', 'bg_studio', 4.5, 'studio_sub on bg_studio'],
    ['studio_sub', 'bg_studio_elevated', 4.5, 'studio_sub on bg_studio_elevated']
  ];

  const failures = [];
  for (const [themeName, palette, canvas] of [
    ['Light', baseColors, '#FFFFFF'],
    ['Dark', darkColors, '#000000']
  ]) {
    for (const [fgKey, bgKey, minRatio, label] of semanticPairs) {
      const fg = fgKey.startsWith('#') ? fgKey : palette.get(fgKey);
      const bg = bgKey.startsWith('#') ? bgKey : palette.get(bgKey);
      const baseBg = bgKey === 'pro_gold_soft_bg' ? palette.get('bg_secondary') : canvas;
      const ratio = contrastRatio(fg, bg, baseBg);
      if (ratio < minRatio) {
        failures.push(`[${themeName}] ${label} (${fgKey} on ${bgKey}): ${ratio.toFixed(2)}:1 < ${minRatio}:1`);
      }
    }
  }
  assert.deepEqual(failures, [], `Theme contrast failures:\n${failures.join('\n')}`);
});

test('6. Every Colors.* foreground used in .fontColor()/.placeholderColor() passes WCAG AA (>=4.5) on dark studio surfaces', () => {
  const usedFg = new Set();
  const re = /\.(?:fontColor|placeholderColor)\(([^)]+)\)/g;
  const colRe = /\bColors\.(\w+)/g;
  for (const file of allSourceFiles) {
    if (!file.endsWith('.ets')) continue;
    const text = fs.readFileSync(file, 'utf8');
    let m;
    while ((m = re.exec(text)) !== null) {
      let cm;
      while ((cm = colRe.exec(m[1])) !== null) {
        usedFg.add(cm[1]);
      }
    }
  }

  const darkSurfaces = [
    ['modalGlass', colorsTs.get('modalGlass'), '#000000'],
    ['modalCard over modalGlass', colorsTs.get('modalCard'), '#0D0F16'],
    ['studioElevated', colorsTs.get('studioElevated'), '#0B0C10'],
    ['studioPanel', colorsTs.get('studioPanel'), '#0B0C10'],
    ['scrimDark', colorsTs.get('scrimDark'), '#000000']
  ];

  const failures = [];
  for (const name of [...usedFg].sort()) {
    const val = colorsTs.get(name);
    assert.ok(val, `Colors.${name} must exist in Colors.ts`);
    if (name === 'black') {
      // Colors.black is only used on Colors.white / Colors.accent active pills
      assert.ok(contrastRatio(val, colorsTs.get('white'), '#0B0C10') >= 15.0);
      assert.ok(contrastRatio(val, colorsTs.get('accent'), '#0B0C10') >= 4.5);
      continue;
    }
    for (const [surfName, surfVal, baseCanvas] of darkSurfaces) {
      const ratio = contrastRatio(val, surfVal, baseCanvas);
      if (ratio < 4.5) {
        failures.push(`Colors.${name} (${val}) on ${surfName}: ${ratio.toFixed(2)}:1 < 4.5:1`);
      }
    }
  }
  assert.deepEqual(failures, [], `Dark studio foreground contrast failures:\n${failures.join('\n')}`);
});

test('7. Status bar foreground/background contrast >= 3.0 across all routes and themes', () => {
  // Dark routes: Index, ObsScanPage -> white (#FFFFFF) on #0B0C10 / #000000
  assert.ok(contrastRatio('#FFFFFF', colorsTs.get('studioBg'), '#000000') >= 15.0);
  assert.ok(contrastRatio('#FFFFFF', colorsTs.get('black'), '#000000') >= 20.0);
  // Adaptive routes in Light mode -> studioBg (#0B0C10) on bg_primary (#F1F3F6)
  assert.ok(contrastRatio(colorsTs.get('studioBg'), baseColors.get('bg_primary'), '#FFFFFF') >= 15.0);
  // Adaptive routes in Dark mode -> white (#FFFFFF) on dark bg_primary (#0B0C10)
  assert.ok(contrastRatio('#FFFFFF', darkColors.get('bg_primary'), '#000000') >= 15.0);
});

test('8. Global Huawei UX minimum font size (>= 8fp) across entire app', () => {
  const violations = [];
  const fontRe = /\.fontSize\(\s*(\d+(?:\.\d+)?)\s*\)/g;
  for (const file of allSourceFiles) {
    if (!file.endsWith('.ets')) continue;
    const lines = fs.readFileSync(file, 'utf8').split('\n');
    lines.forEach((line, idx) => {
      let m;
      while ((m = fontRe.exec(line)) !== null) {
        if (Number(m[1]) < 8) {
          violations.push(`${path.relative(APP_ROOT, file)}:${idx + 1} -> fontSize(${m[1]}) < 8fp`);
        }
      }
    });
  }
  assert.deepEqual(violations, [], `Font size < 8fp violations:\n${violations.join('\n')}`);
});
