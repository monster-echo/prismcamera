import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PROJECT_ROOT = path.resolve(__dirname, '..');
const WORKSPACE_ROOT = path.resolve(PROJECT_ROOT, '..');

const ENTRY_SRC_DIR = path.join(PROJECT_ROOT, 'entry/src');
const ETS_DIR = path.join(PROJECT_ROOT, 'entry/src/main/ets');

const PATHS = {
  camStore: path.join(ETS_DIR, 'services/CamStore.ets'),
  indexPage: path.join(ETS_DIR, 'pages/Index.ets'),
  obsPages: path.join(ETS_DIR, 'pages/ObsPages.ets'),
  proPage: path.join(ETS_DIR, 'pages/ProPage.ets'),
  settingsPages: path.join(ETS_DIR, 'pages/SettingsPages.ets'),
  studioModals: path.join(ETS_DIR, 'components/StudioModals.ets'),
  privacyMd: path.join(PROJECT_ROOT, 'entry/src/main/resources/rawfile/legal/privacy.md'),
  termsMd: path.join(PROJECT_ROOT, 'entry/src/main/resources/rawfile/legal/terms.md'),
  remediationDoc: path.join(WORKSPACE_ROOT, 'docs/prism-cam-appgallery-remediation-2026-12-17.md'),
};

function readText(filePath) {
  assert.ok(fs.existsSync(filePath), `Expected file to exist: ${filePath}`);
  return fs.readFileSync(filePath, 'utf8');
}

function walkFiles(dir, predicate) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkFiles(full, predicate));
    } else if (entry.isFile() && predicate(full)) {
      out.push(full);
    }
  }
  return out.sort();
}

/**
 * Extracts the brace-delimited body of a method/getter/struct starting at a header regex.
 */
function extractBlock(source, headerRegex, label) {
  const match = headerRegex.exec(source);
  assert.ok(match, `Could not find ${label}`);
  const openBrace = source.indexOf('{', match.index + match[0].length - 1);
  assert.ok(openBrace !== -1, `Could not find opening brace for ${label}`);

  let depth = 0;
  let inSingle = false;
  let inDouble = false;
  let inTemplate = false;
  let inLineComment = false;
  let inBlockComment = false;

  for (let i = openBrace; i < source.length; i++) {
    const ch = source[i];
    const next = source[i + 1] ?? '';

    if (inLineComment) {
      if (ch === '\n') inLineComment = false;
      continue;
    }
    if (inBlockComment) {
      if (ch === '*' && next === '/') {
        inBlockComment = false;
        i++;
      }
      continue;
    }
    if (inSingle) {
      if (ch === '\\') { i++; continue; }
      if (ch === '\'') inSingle = false;
      continue;
    }
    if (inDouble) {
      if (ch === '\\') { i++; continue; }
      if (ch === '"') inDouble = false;
      continue;
    }
    if (inTemplate) {
      if (ch === '\\') { i++; continue; }
      if (ch === '`') inTemplate = false;
      continue;
    }

    if (ch === '/' && next === '/') {
      inLineComment = true;
      i++;
      continue;
    }
    if (ch === '/' && next === '*') {
      inBlockComment = true;
      i++;
      continue;
    }
    if (ch === '\'') { inSingle = true; continue; }
    if (ch === '"') { inDouble = true; continue; }
    if (ch === '`') { inTemplate = true; continue; }

    if (ch === '{') {
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) {
        return source.slice(match.index, i + 1);
      }
    }
  }
  assert.fail(`Unbalanced braces while extracting ${label}`);
}

function stripComments(source) {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .replace(/^\s*\/\/.*$/gm, '');
}

describe('Prism Camera AppGallery Compliance Regression Suite', () => {
  describe('Global Text & Typography Rules', () => {
    it('contains zero passive-consent phrasing in entry/src/', () => {
      const forbidden = ['使用即代表同意', '继续使用即表示同意', '视为你已阅读并同意'];
      const files = walkFiles(ENTRY_SRC_DIR, (f) => /\.(ets|ts|md|json|json5)$/.test(f));
      assert.ok(files.length > 0, 'Expected source files under entry/src/');

      const hits = [];
      for (const file of files) {
        const content = fs.readFileSync(file, 'utf8');
        for (const phrase of forbidden) {
          if (content.includes(phrase)) {
            hits.push(`${path.relative(PROJECT_ROOT, file)}: "${phrase}"`);
          }
        }
      }
      assert.deepEqual(hits, [], `Found forbidden passive-consent phrasing:\n${hits.join('\n')}`);
    });

    it('has zero .fontSize(<8) occurrences across all .ets files', () => {
      const etsFiles = walkFiles(ETS_DIR, (f) => f.endsWith('.ets'));
      assert.ok(etsFiles.length > 0, 'Expected .ets files under entry/src/main/ets/');

      const violations = [];
      const fontSizeRe = /\.fontSize\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)/g;
      for (const file of etsFiles) {
        const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
        lines.forEach((line, idx) => {
          fontSizeRe.lastIndex = 0;
          let m;
          while ((m = fontSizeRe.exec(line)) !== null) {
            const val = Number.parseFloat(m[1]);
            if (val < 8) {
              violations.push(`${path.relative(PROJECT_ROOT, file)}:${idx + 1} -> .fontSize(${m[1]})`);
            }
          }
        });
      }
      assert.deepEqual(violations, [], `Found font sizes below 8fp:\n${violations.join('\n')}`);
    });
  });

  describe('CamStore Privacy Consent Gate & Lifecycle', () => {
    const camStoreRaw = readText(PATHS.camStore);
    const camStore = stripComments(camStoreRaw);

    it('initializes privacyAccepted = false and privacyChecked = false', () => {
      assert.match(camStore, /@Trace\s+privacyAccepted:\s*boolean\s*=\s*false\s*;/);
      assert.match(camStore, /@Trace\s+privacyChecked:\s*boolean\s*=\s*false\s*;/);
    });

    it('reads privacyAccepted first in init(), sets privacyChecked in finally, and gates permissions/LAN/IAP/telemetry', () => {
      const initBody = extractBlock(camStore, /async\s+init\s*\([^)]*\)[^{]*\{/, 'CamStore.init');
      const gateIdx = initBody.search(/if\s*\(\s*(?:!\s*this\.privacyAccepted|this\.privacyAccepted)\b/);
      assert.ok(gateIdx !== -1, 'CamStore.init() must branch on this.privacyAccepted');

      const prefsReadIdx = initBody.indexOf("get('privacyAccepted'");
      assert.ok(prefsReadIdx !== -1 && prefsReadIdx < gateIdx, 'CamStore.init() must read privacyAccepted from preferences before gating');
      assert.match(initBody, /finally\s*\{[^}]*this\.privacyChecked\s*=\s*true\s*;/);

      const preGate = initBody.slice(0, gateIdx);
      for (const gatedCall of [
        'checkPermissionsSync',
        'checkPermissionsOnly',
        'refreshLanIp',
        'syncProEntitlementSilent',
        'startTelemetryAndRemotePoll',
        'restartCameraPipeline',
      ]) {
        assert.ok(
          !preGate.includes(`${gatedCall}(`),
          `CamStore.init() must not call ${gatedCall}() before checking this.privacyAccepted`,
        );
      }

      const postGate = initBody.slice(gateIdx);
      for (const gatedCall of [
        'checkPermissionsSync',
        'refreshLanIp',
        'syncProEntitlementSilent',
        'startTelemetryAndRemotePoll',
      ]) {
        assert.ok(
          postGate.includes(`${gatedCall}(`),
          `CamStore.init() must run ${gatedCall}() only when privacyAccepted is true`,
        );
      }
      assert.match(initBody, /this\.hasCameraPermission\s*=\s*false/);
    });

    it('implements acceptPrivacy() and declinePrivacy()', () => {
      const acceptBody = extractBlock(camStore, /async\s+acceptPrivacy\s*\(\s*\)[^{]*\{/, 'CamStore.acceptPrivacy');
      assert.match(acceptBody, /this\.privacyAccepted\s*=\s*true/);
      assert.match(acceptBody, /\.put\(\s*'privacyAccepted'\s*,\s*true\s*\)/);
      assert.match(acceptBody, /\.flush\s*\(\s*\)/);
      assert.match(acceptBody, /this\.checkPermissionsSync\s*\(\s*\)/);
      assert.match(acceptBody, /this\.refreshLanIp\s*\(\s*\)/);
      assert.match(acceptBody, /this\.syncProEntitlementSilent\s*\(\s*\)/);
      assert.match(acceptBody, /this\.startTelemetryAndRemotePoll\s*\(\s*\)/);
      assert.match(acceptBody, /this\.restartCameraPipeline\s*\(\s*\)/);

      const declineBody = extractBlock(camStore, /declinePrivacy\s*\(\s*\)[^{]*\{/, 'CamStore.declinePrivacy');
      assert.match(declineBody, /this\.privacyAccepted\s*=\s*false/);
      assert.match(declineBody, /terminateSelf\s*\(\s*\)/);
      assert.ok(!declineBody.includes('requestPermissionsFromUser'), 'declinePrivacy() must never request permissions');
    });

    it('saves previewSurfaceId and clears surfaceStartTimer before !privacyAccepted return in onXComponentReady', () => {
      const body = extractBlock(camStore, /onXComponentReady\s*\([^)]*\)[^{]*\{/, 'CamStore.onXComponentReady');
      const saveIdx = body.indexOf('this.previewSurfaceId = surfaceId');
      const clearIdx = body.indexOf('clearTimeout(this.surfaceStartTimer)');
      const guardIdx = body.search(/if\s*\(\s*!this\.privacyAccepted\b/);

      assert.ok(saveIdx !== -1, 'onXComponentReady must save this.previewSurfaceId');
      assert.ok(clearIdx !== -1, 'onXComponentReady must clear this.surfaceStartTimer');
      assert.ok(guardIdx !== -1, 'onXComponentReady must guard on !this.privacyAccepted');
      assert.ok(saveIdx < guardIdx, 'previewSurfaceId must be saved BEFORE the !this.privacyAccepted early return');
      assert.ok(clearIdx < guardIdx, 'surfaceStartTimer must be cleared BEFORE the !this.privacyAccepted early return');
    });

    it('gates camera, mic, foreground, LAN IP, IAP restore, and telemetry behind privacyAccepted', () => {
      const reqCam = extractBlock(camStore, /async\s+requestCameraAndStart\s*\([^)]*\)[^{]*\{/, 'requestCameraAndStart');
      const reqIdx = reqCam.indexOf('requestPermissionsFromUser');
      const reqGuardIdx = reqCam.search(/if\s*\([^)]*!this\.privacyAccepted/);
      assert.ok(reqGuardIdx !== -1 && reqGuardIdx < reqIdx, 'requestCameraAndStart must return before requestPermissionsFromUser when !privacyAccepted');

      const restartNow = extractBlock(camStore, /private\s+async\s+restartCameraPipelineNow\s*\([^)]*\)[^{]*\{/, 'restartCameraPipelineNow');
      assert.match(restartNow, /if\s*\([^)]*!this\.privacyAccepted/);

      const onFg = extractBlock(camStore, /onAppForeground\s*\([^)]*\)[^{]*\{/, 'onAppForeground');
      assert.match(onFg, /if\s*\([^)]*!this\.privacyAccepted/);

      const toggleAudio = extractBlock(camStore, /async\s+toggleAudioOutput\s*\([^)]*\)[^{]*\{/, 'toggleAudioOutput');
      const micReqIdx = toggleAudio.indexOf('requestPermissionsFromUser');
      const audioGuardIdx = toggleAudio.search(/if\s*\([^)]*!this\.privacyAccepted/);
      assert.ok(audioGuardIdx !== -1 && audioGuardIdx < micReqIdx, 'toggleAudioOutput must gate MICROPHONE request behind privacyAccepted');

      const refreshLan = extractBlock(camStore, /refreshLanIp\s*\(\s*\)\s*:\s*void\s*\{/, 'refreshLanIp');
      const lanGuardMatch = /if\s*\(\s*!this\.privacyAccepted\s*\)\s*\{[^}]*return;\s*\}/.exec(refreshLan);
      assert.ok(lanGuardMatch, 'refreshLanIp must guard on !this.privacyAccepted and return early');
      const wifiIdx = refreshLan.indexOf('wifiManager.getIpInfo');
      assert.ok(wifiIdx !== -1 && lanGuardMatch.index < wifiIdx, 'refreshLanIp must check privacyAccepted before wifiManager.getIpInfo()');

      const syncIap = extractBlock(camStore, /async\s+syncProEntitlementSilent\s*\(\s*\)[^{]*\{/, 'syncProEntitlementSilent');
      assert.match(syncIap, /if\s*\(\s*!this\.privacyAccepted\b/);

      const startTelemetry = extractBlock(camStore, /private\s+startTelemetryAndRemotePoll\s*\(\s*\)\s*:\s*void\s*\{/, 'startTelemetryAndRemotePoll');
      const telemetryGuard = /if\s*\(\s*!this\.privacyAccepted\s*\)\s*\{\s*return;\s*\}/.exec(startTelemetry);
      assert.ok(telemetryGuard, 'startTelemetryAndRemotePoll must guard on !this.privacyAccepted');
      const setIntervalIdx = startTelemetry.indexOf('setInterval');
      assert.ok(setIntervalIdx !== -1 && telemetryGuard.index < setIntervalIdx, 'startTelemetryAndRemotePoll must guard !this.privacyAccepted at entry before setInterval');
      assert.match(startTelemetry, /if\s*\(\s*this\.isAiSynthesisActive\s*!==\s*this\.lastAiLabelActive\s*\)\s*\{[^}]*this\.rebuildOverlayLayer\s*\(\s*\)/);
    });

    it('pushes route before syncStatusBarForRoute and handles obs_scan in syncStatusBarForRoute', () => {
      const pushBody = extractBlock(camStore, /pushPage\s*\([^)]*\)\s*:\s*void\s*\{/, 'CamStore.pushPage');
      const pushIdx = pushBody.indexOf('this.navStack.pushPath');
      const syncIdx = pushBody.indexOf('this.syncStatusBarForRoute');
      assert.ok(pushIdx !== -1 && syncIdx !== -1 && pushIdx < syncIdx, 'pushPage must call navStack.pushPath before syncStatusBarForRoute');

      const syncBody = extractBlock(camStore, /syncStatusBarForRoute\s*\([^)]*\)[^{]*\{/, 'CamStore.syncStatusBarForRoute');
      assert.match(syncBody, /this\.navStack\.getAllPathName\s*\(\s*\)/);
      assert.match(syncBody, /'obs_scan'/);
      assert.match(syncBody, /Colors\.white/);
    });
  });

  describe('CamStore AI Synthesis Detection & Video Overlay Labeling', () => {
    const camStore = stripComments(readText(PATHS.camStore));

    it('defines isAiSynthesisActive gated by gpuAvailable first', () => {
      const getterBody = extractBlock(camStore, /get\s+isAiSynthesisActive\s*\(\s*\)[^{]*\{/, 'CamStore.isAiSynthesisActive');
      assert.match(getterBody, /if\s*\(\s*!this\.gpuAvailable\s*\)\s*\{\s*return\s+false;\s*\}/);
      for (const field of [
        'this.bgMode',
        'this.spotlightPct',
        'this.effectId',
        'this.hairColorId',
        'this.retouchPct',
        'this.beautyWhitenPct',
        'this.beautySlimPct',
        'this.beautyEyePct',
      ]) {
        assert.ok(getterBody.includes(field), `isAiSynthesisActive must account for ${field}`);
      }
    });

    it('renders AI生成 in rebuildOverlayLayer() and refreshes on state change in syncGpuParams()', () => {
      const syncBody = extractBlock(camStore, /(?:private\s+)?syncGpuParams\s*\(\s*\)\s*:\s*void\s*\{/, 'CamStore.syncGpuParams');
      assert.match(syncBody, /this\.isAiSynthesisActive\s*!==\s*this\.lastAiLabelActive/);
      assert.match(syncBody, /this\.rebuildOverlayLayer\s*\(\s*\)/);

      const overlayBody = extractBlock(camStore, /(?:private\s+)?rebuildOverlayLayer\s*\([^)]*\)\s*:\s*void\s*\{/, 'CamStore.rebuildOverlayLayer');
      assert.match(overlayBody, /this\.isAiSynthesisActive/);
      assert.match(overlayBody, /this\.lastAiLabelActive\s*=/);
      assert.ok(overlayBody.includes("'AI生成'"), "rebuildOverlayLayer() must render 'AI生成' label");
    });
  });

  describe('Index.ets Explicit Consent UI, Defense-in-Depth Guards & AI HUD', () => {
    const indexRaw = readText(PATHS.indexPage);
    const indexSrc = stripComments(indexRaw);

    it('initializes privacyBoxChecked = false and renders unchecked Checkbox + reject/accept buttons + links', () => {
      assert.match(indexSrc, /@Local\s+privacyBoxChecked:\s*boolean\s*=\s*false\s*;/);
      assert.match(indexSrc, /Checkbox\s*\(/);
      assert.match(indexSrc, /\.select\(\s*this\.privacyBoxChecked\s*\)/);
      assert.ok(indexSrc.includes("'不同意'"), 'Index.ets must render an explicit reject button (不同意)');
      assert.match(indexSrc, /this\.store\.declinePrivacy\s*\(\s*\)/);
      assert.ok(indexSrc.includes("'同意并继续'"), 'Index.ets must render explicit confirm button (同意并继续)');
      assert.match(indexSrc, /if\s*\(\s*!this\.privacyBoxChecked\s*\)/);
      assert.match(indexSrc, /this\.store\.acceptPrivacy\s*\(\s*\)/);
      assert.ok(indexSrc.includes("'《隐私政策》'"));
      assert.ok(indexSrc.includes("'《用户协议》'"));
      assert.match(indexSrc, /pushPage\(\s*'legal_privacy'\s*\)/);
      assert.match(indexSrc, /pushPage\(\s*'legal_terms'\s*\)/);
    });

    it('separates State A (privacy consent gate) and State B (camera permission gate)', () => {
      assert.match(indexSrc, /this\.store\.privacyChecked\s*&&\s*!this\.store\.privacyAccepted/);
      assert.match(
        indexSrc,
        /this\.store\.privacyAccepted\s*&&\s*this\.store\.permissionChecked\s*&&\s*!this\.store\.hasCameraPermission/,
      );
    });

    it('enforces defense-in-depth privacyAccepted && hasCameraPermission guards on every camera/HUD/gesture path', () => {
      const lines = indexSrc.split(/\r?\n/);
      const unguarded = [];
      for (let i = 0; i < lines.length; i++) {
        if (!lines[i].includes('hasCameraPermission')) continue;
        // Look at surrounding condition expression (previous line + current line)
        const windowText = `${lines[i - 1] ?? ''} ${lines[i]}`;
        if (!windowText.includes('privacyAccepted')) {
          unguarded.push(`line ${i + 1}: ${lines[i].trim()}`);
        }
      }
      assert.deepEqual(
        unguarded,
        [],
        `All hasCameraPermission checks in Index.ets must be guarded with privacyAccepted:\n${unguarded.join('\n')}`,
      );
    });

    it('renders top-left AI生成 HUD badge when isAiSynthesisActive without colliding with LIVE pill', () => {
      assert.match(
        indexSrc,
        /this\.store\.privacyAccepted\s*&&\s*this\.store\.hasCameraPermission\s*&&\s*this\.store\.isAiSynthesisActive/,
      );
      assert.ok(indexSrc.includes("'AI生成'"), "Index.ets must render 'AI生成' HUD badge");
      const badgeIdx = indexSrc.indexOf("'AI生成'");
      const sliceAfter = indexSrc.slice(badgeIdx, badgeIdx + 600);
      assert.match(sliceAfter, /\.position\([^)]*left:/, 'AI HUD badge must be positioned on the left/top-left, not bottom-left over modals');
    });
  });

  describe('StudioModals.ets UX & AI Disclosure', () => {
    const modals = stripComments(readText(PATHS.studioModals));

    it('uses tallyRecSolid and >= 8fp fontSize for LIVE badge in sceneCard', () => {
      const sceneCard = extractBlock(modals, /private\s+sceneCard\s*\([^)]*\)[^{]*\{/, 'StudioModals.sceneCard');
      assert.match(sceneCard, /Text\(\s*'LIVE'\s*\)/);
      const liveIdx = sceneCard.indexOf("Text('LIVE')");
      const liveBlock = sceneCard.slice(liveIdx, liveIdx + 350);
      const fsMatch = /\.fontSize\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)/.exec(liveBlock);
      assert.ok(fsMatch && Number.parseFloat(fsMatch[1]) >= 8, 'LIVE badge fontSize must be >= 8fp');
      assert.match(liveBlock, /\.backgroundColor\(\s*Colors\.tallyRecSolid\s*\)/);
      assert.ok(!liveBlock.includes('Colors.tallyRec)'), 'LIVE badge must use Colors.tallyRecSolid instead of low-contrast Colors.tallyRec');
    });

    it('includes AI synthesis explicit-labeling caption in portraitModal', () => {
      const portraitModal = extractBlock(modals, /private\s+portraitModal\s*\(\s*\)[^{]*\{/, 'StudioModals.portraitModal');
      assert.ok(portraitModal.includes('AI 生成合成'), 'portraitModal must disclose AI 生成合成 explicit labeling');
    });
  });

  describe('ObsPages.ets Status Bar Sync & Contrast Tokens', () => {
    const obsPages = stripComments(readText(PATHS.obsPages));

    it('calls syncStatusBarForRoute(true) on ObsScanPage.onShown and pushPage("obs_manual")', () => {
      const scanPage = extractBlock(obsPages, /export\s+struct\s+ObsScanPage\s*\{/, 'ObsScanPage');
      assert.match(scanPage, /\.onShown\(\s*\(\s*\)\s*=>\s*\{[^}]*this\.store\.syncStatusBarForRoute\(\s*true\s*\)/);
      assert.match(scanPage, /this\.store\.pushPage\(\s*'obs_manual'\s*\)/);
      assert.ok(
        !scanPage.includes("navStack.pushPath({ name: 'obs_manual' })"),
        "ObsScanPage must navigate via this.store.pushPage('obs_manual') instead of bypassing pushPage",
      );
    });

    it('calls syncStatusBarForRoute(false) on ObsManualPage.onShown and uses semantic Light/Dark tokens', () => {
      const manualPage = extractBlock(obsPages, /export\s+struct\s+ObsManualPage\s*\{/, 'ObsManualPage');
      assert.match(manualPage, /\.onShown\(\s*\(\s*\)\s*=>\s*\{[^}]*this\.store\.syncStatusBarForRoute\(\s*false\s*\)/);

      const copyBtnIdx = manualPage.indexOf("Button('复制推流地址'");
      assert.ok(copyBtnIdx !== -1, 'ObsManualPage must have 复制推流地址 button');
      const copyBtn = manualPage.slice(copyBtnIdx, copyBtnIdx + 350);
      assert.match(copyBtn, /\.fontColor\(\s*\$r\(\s*'app\.color\.text_primary'\s*\)\s*\)/);
      assert.match(copyBtn, /\.backgroundColor\(\s*\$r\(\s*'app\.color\.bg_secondary'\s*\)\s*\)/);
      assert.match(copyBtn, /\.border\([^)]*\$r\(\s*'app\.color\.border_subtle'\s*\)/);

      assert.ok(
        !manualPage.includes('Colors.modalCard'),
        'ObsManualPage TextInput containers must use $r("app.color.bg_primary") instead of translucent Colors.modalCard',
      );
      assert.match(manualPage, /\.backgroundColor\(\s*\$r\(\s*'app\.color\.bg_primary'\s*\)\s*\)/);
    });
  });

  describe('ProPage.ets & SettingsPages.ets Semantic Contrast Tokens', () => {
    const proPage = stripComments(readText(PATHS.proPage));
    const settingsPages = stripComments(readText(PATHS.settingsPages));

    it('ProPage.ets uses $r("app.color.accent_blue") for 恢复购买', () => {
      const restoreIdx = proPage.indexOf("Text('恢复购买')");
      assert.ok(restoreIdx !== -1);
      const restoreBlock = proPage.slice(restoreIdx, restoreIdx + 250);
      assert.match(restoreBlock, /\.fontColor\(\s*\$r\(\s*'app\.color\.accent_blue'\s*\)\s*\)/);
      assert.ok(!proPage.includes('Colors.accent'), 'ProPage.ets must not use low-contrast Colors.accent on light surfaces');
    });

    it('SettingsPages.ets uses semantic tokens for Pro gold, tally live, aspect tabs, and accent controls', () => {
      assert.ok(settingsPages.includes("$r('app.color.pro_gold_text')"));
      assert.ok(settingsPages.includes("$r('app.color.tally_live')"));
      assert.ok(settingsPages.includes("$r('app.color.accent_blue')"));
      assert.ok(settingsPages.includes("$r('app.color.text_secondary')"));

      assert.ok(!settingsPages.includes('Colors.proGoldBright'), 'SettingsPages.ets must replace Colors.proGoldBright with $r("app.color.pro_gold_text")');
      assert.ok(!settingsPages.includes('Colors.tallyLiveDot'), 'SettingsPages.ets must replace Colors.tallyLiveDot with $r("app.color.tally_live")');
      assert.ok(!settingsPages.includes('Colors.accent'), 'SettingsPages.ets must replace Colors.accent with $r("app.color.accent_blue")');

      const aspectTab = extractBlock(settingsPages, /private\s+aspectTab\s*\([^)]*\)[^{]*\{/, 'SettingsPages.aspectTab');
      assert.ok(!aspectTab.includes('Colors.studioSub'), 'aspectTab unselected text must use $r("app.color.text_secondary")');
      assert.ok(aspectTab.includes("$r('app.color.text_secondary')"));
    });

    it('SettingsPages.ets ObsNetworkPage syncs status bar for light/dark route onShown', () => {
      const obsNetworkPage = extractBlock(settingsPages, /export\s+struct\s+ObsNetworkPage\s*\{/, 'ObsNetworkPage');
      assert.match(obsNetworkPage, /\.onShown\(\s*\(\s*\)\s*=>\s*\{[^}]*this\.store\.syncStatusBarForRoute\(\s*false\s*\)/);
    });
  });

  describe('Legal Documents (privacy.md & terms.md)', () => {
    const privacy = readText(PATHS.privacyMd);
    const terms = readText(PATHS.termsMd);

    it('privacy.md accurately discloses Huawei IAP (@kit.IAPKit)', () => {
      assert.ok(privacy.includes('@kit.IAPKit'), 'privacy.md must disclose @kit.IAPKit');
      assert.ok(
        !/未接入[^。\n]*应用内支付|未集成[^。\n]*支付|不含[^。\n]*支付/.test(privacy),
        'privacy.md must not claim no in-app payment SDK is integrated',
      );
    });

    it('terms.md contains no passive-consent update phrasing', () => {
      for (const bad of ['继续使用本应用即视为', '视为你已阅读并同意', '使用即代表同意', '继续使用即表示同意']) {
        assert.ok(!terms.includes(bad), `terms.md must not contain "${bad}"`);
      }
      assert.ok(
        terms.includes('重新征得') || terms.includes('显著方式提示'),
        'terms.md must state prominent in-app notice / re-consent for material updates',
      );
    });
  });

  describe('AppGallery Remediation & Console Guidance Report', () => {
    it('exists and covers all 10 review items and R4 console paths', () => {
      const doc = readText(PATHS.remediationDoc);

      const requiredMarkers = [
        '【拍摄美化】',
        '【专业拍摄】',
        '版权信息',
        'AI功能声明',
        '华为数字商品及联运服务协议',
        '标准化隐私声明托管服务',
        '应用信息',
        '应用功能',
        '用户隐私',
        '应用资质',
        '其他',
        '使用相机',
        '5.00',
        '复制推流地址',
        '@kit.IAPKit',
      ];

      const missing = requiredMarkers.filter((marker) => !doc.includes(marker));
      assert.deepEqual(missing, [], `Remediation report missing required markers:\n${missing.join('\n')}`);
    });
  });
});
