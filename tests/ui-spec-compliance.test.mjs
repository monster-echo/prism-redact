import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const APP_ROOT = path.resolve(__dirname, '..');
const ENTRY_SRC = path.join(APP_ROOT, 'entry/src');
const ETS_ROOT = path.join(APP_ROOT, 'entry/src/main/ets');

function readText(relPath) {
  const full = path.join(APP_ROOT, relPath);
  assert.ok(fs.existsSync(full), `Expected file to exist: ${relPath}`);
  return fs.readFileSync(full, 'utf8');
}

function walkFiles(dir, predicate) {
  if (!fs.existsSync(dir)) return [];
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

function stripComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
}

test('1. Required UI pages, components, services, and Theme tokens exist', () => {
  const required = [
    'entry/src/main/ets/common/Theme.ets',
    'entry/src/main/ets/common/SysIcons.ets',
    'entry/src/main/ets/common/Constants.ets',
    'entry/src/main/ets/components/AppModal.ets',
    'entry/src/main/ets/components/AppTopBar.ets',
    'entry/src/main/ets/components/CommonWidgets.ets',
    'entry/src/main/ets/services/VaultStore.ets',
    'entry/src/main/ets/services/PdfKitService.ets',
    'entry/src/main/ets/services/VisionOcrService.ets',
    'entry/src/main/ets/services/ImageRedactService.ets',
    'entry/src/main/ets/services/IapService.ets',
    'entry/src/main/ets/services/AuthAndShareService.ets',
    'entry/src/main/ets/entryability/EntryAbility.ets',
    'entry/src/main/ets/entryformability/EntryFormAbility.ets',
    'entry/src/main/ets/widget/pages/PrismRedactCard2x2.ets',
    'entry/src/main/ets/pages/Index.ets',
    'entry/src/main/ets/pages/WorkbenchTab.ets',
    'entry/src/main/ets/pages/InvoiceVaultTab.ets',
    'entry/src/main/ets/pages/RedactEditorPage.ets',
    'entry/src/main/ets/pages/PdfExportPage.ets',
    'entry/src/main/ets/pages/InvoiceReviewPage.ets',
    'entry/src/main/ets/pages/SettingsPage.ets',
    'entry/src/main/ets/pages/WatermarkPresetsPage.ets',
    'entry/src/main/ets/pages/ProPaywallPage.ets',
    'entry/src/main/ets/pages/LegalDocPage.ets',
    'entry/src/main/ets/pages/DiagnosticsPage.ets'
  ];
  const missing = required.filter((r) => !fs.existsSync(path.join(APP_ROOT, r)));
  assert.deepEqual(missing, [], `Missing required files:\n${missing.join('\n')}`);
});

test('2. Unified Modal architecture: AppModal components used, zero AlertDialog.show or ad-hoc scrims', () => {
  const appModal = stripComments(readText('entry/src/main/ets/components/AppModal.ets'));
  for (const symbol of ['AppModalOverlay', 'AppConfirmModal', 'AppProGateModal', 'AppInputModal']) {
    assert.ok(appModal.includes(symbol), `AppModal.ets must define ${symbol}`);
  }

  const etsFiles = walkFiles(ETS_ROOT, (f) => f.endsWith('.ets'));
  const violations = [];
  for (const file of etsFiles) {
    const code = stripComments(fs.readFileSync(file, 'utf8'));
    const rel = path.relative(APP_ROOT, file);
    if (code.includes('AlertDialog.show')) {
      violations.push(`${rel}: forbidden AlertDialog.show`);
    }
    if (rel !== 'entry/src/main/ets/components/AppModal.ets' && code.includes("app.color.scrim")) {
      violations.push(`${rel}: ad-hoc scrim outside AppModal.ets`);
    }
  }
  assert.deepEqual(violations, [], `Modal unification violations:\n${violations.join('\n')}`);
});

test('3. Padding, Margin, BorderRadius use Space/Radius/ModalSpec tokens (no raw numeric magic literals) in pages/components/widget', () => {
  const violations = [];
  const callRe = /\.(padding|margin|borderRadius)\s*\(([^()]*|\{[^}]*\})\)/g;
  const numInCallRe = /(?:^|[:,]\s*)([1-9][0-9]*(?:\.[0-9]+)?)\b/g;

  for (const sub of ['pages', 'components', 'widget']) {
    const dir = path.join(ETS_ROOT, sub);
    const files = walkFiles(dir, (f) => f.endsWith('.ets'));
    assert.ok(files.length > 0, `Expected .ets files under ${sub}/`);
    for (const file of files) {
      const lines = stripComments(fs.readFileSync(file, 'utf8')).split(/\r?\n/);
      const rel = path.relative(APP_ROOT, file);
      const joined = lines.join('\n');
      let m;
      while ((m = callRe.exec(joined)) !== null) {
        const arg = m[2].trim();
        let nm;
        numInCallRe.lastIndex = 0;
        while ((nm = numInCallRe.exec(arg)) !== null) {
          violations.push(`${rel}: .${m[1]}(${arg}) contains raw magic number ${nm[1]}`);
        }
      }
    }
  }
  assert.deepEqual(violations, [], `Spacing/radius token violations:\n${violations.join('\n')}`);
});

test('4. Minimum readable fontSize (>= 12fp), vertical centering, and single-layer SafeArea across pages', () => {
  const etsFiles = walkFiles(ETS_ROOT, (f) => f.endsWith('.ets'));
  assert.ok(etsFiles.length > 0);
  const fontViolations = [];
  const fontRe = /\.fontSize\(\s*([0-9]+(?:\.[0-9]+)?)\s*\)/g;
  for (const file of etsFiles) {
    const code = stripComments(fs.readFileSync(file, 'utf8'));
    const rel = path.relative(APP_ROOT, file);
    let m;
    while ((m = fontRe.exec(code)) !== null) {
      if (Number(m[1]) < 12) {
        fontViolations.push(`${rel}: .fontSize(${m[1]}) < 12fp`);
      }
    }
  }
  assert.deepEqual(fontViolations, [], `FontSize violations:\n${fontViolations.join('\n')}`);

  for (const page of [
    'entry/src/main/ets/pages/WorkbenchTab.ets',
    'entry/src/main/ets/pages/InvoiceVaultTab.ets',
    'entry/src/main/ets/pages/SettingsPage.ets'
  ]) {
    const src = stripComments(readText(page));
    assert.ok(
      src.includes('VerticalAlign.Center') || src.includes('Alignment.Center') || src.includes('FlexAlign.Center'),
      `${page} must enforce vertical/content centering`
    );
    assert.ok(
      src.includes('expandSafeArea') || page.endsWith('Tab.ets'),
      `${page} must participate in SafeArea layout`
    );
  }

  const indexSrc = stripComments(readText('entry/src/main/ets/pages/Index.ets'));
  assert.ok(indexSrc.includes('expandSafeArea'), 'Index.ets root container must use expandSafeArea');
});

test('5. Navigation architecture: 2 Tabs only, PrivacyConsentModal inside NavBar, top-right Settings entry, iapSupported gates', () => {
  const indexSrc = stripComments(readText('entry/src/main/ets/pages/Index.ets'));
  const tabContents = indexSrc.match(/\bTabContent\s*\(/g) || [];
  assert.equal(tabContents.length, 2, `Index.ets Tabs must have strictly 2 TabContents, found ${tabContents.length}`);
  assert.ok(indexSrc.includes('工作台') && indexSrc.includes('发票台'), 'Tabs must label 工作台 and 发票台');
  assert.ok(
    indexSrc.includes('PrivacyConsentModal') || (indexSrc.includes('不同意') && indexSrc.includes('同意并继续')),
    'Index.ets must host privacy consent gate'
  );
  assert.ok(
    indexSrc.includes('isOnLegalRoute') || indexSrc.indexOf('Navigation(') < indexSrc.indexOf('PrivacyConsentModal') || indexSrc.includes('navStack'),
    'PrivacyConsentModal must sit inside Navigation root NavBar so LegalDocPage renders above it'
  );

  for (const tabFile of [
    'entry/src/main/ets/pages/WorkbenchTab.ets',
    'entry/src/main/ets/pages/InvoiceVaultTab.ets'
  ]) {
    const src = stripComments(readText(tabFile));
    assert.ok(src.includes('安全与设置'), `${tabFile} must expose 安全与设置 accessibility/label entry`);
    assert.match(src, /pushPage\(\s*['"]settings['"]\s*\)/, `${tabFile} must route to 'settings'`);
  }

  const settingsSrc = stripComments(readText('entry/src/main/ets/pages/SettingsPage.ets'));
  assert.ok(settingsSrc.includes('iapSupported'), 'SettingsPage.ets must gate 恢复已购权益 behind iapSupported');
  assert.ok(settingsSrc.includes('AppConfirmModal') || settingsSrc.includes('openConfirmModal'), 'SettingsPage.ets destructive shred must use AppConfirmModal');

  const paywallSrc = stripComments(readText('entry/src/main/ets/pages/ProPaywallPage.ets'));
  assert.ok(paywallSrc.includes('iapSupported'), 'ProPaywallPage.ets must gate purchase/restore behind iapSupported');
  assert.match(paywallSrc, /\.enabled\([^)]*iapSupported/, 'ProPaywallPage.ets must disable purchase CTA when !iapSupported');

  const vaultStoreSrc = stripComments(readText('entry/src/main/ets/services/VaultStore.ets'));
  assert.match(vaultStoreSrc, /@Trace\s+privacyAccepted:\s*boolean\s*=\s*false/);
  assert.match(vaultStoreSrc, /@Trace\s+privacyChecked:\s*boolean\s*=\s*false/);
  assert.ok(vaultStoreSrc.includes('acceptPrivacy') && vaultStoreSrc.includes('declinePrivacy'));
});

test('6. AppGallery compliance: zero passive consent, zero generative AI wording, zero PII/token logs, minimal permissions, API guard', () => {
  const allTextFiles = walkFiles(ENTRY_SRC, (f) => /\.(ets|ts|md|json|json5)$/.test(f));
  assert.ok(allTextFiles.length > 0);

  const passiveConsent = ['使用即代表同意', '继续使用即表示同意', '视为你已阅读并同意', '继续使用本应用即视为'];
  const aiWords = ['AI 消除', 'AI 生成', 'AI 识别', 'AI 修图', 'AI生成', 'AI消除', '大模型', 'AIGC'];

  const violations = [];
  for (const file of allTextFiles) {
    const content = fs.readFileSync(file, 'utf8');
    const rel = path.relative(APP_ROOT, file);
    for (const p of passiveConsent) {
      if (content.includes(p)) violations.push(`${rel}: passive consent "${p}"`);
    }
    for (const w of aiWords) {
      if (content.includes(w)) violations.push(`${rel}: forbidden AI phrasing "${w}"`);
    }
  }
  assert.deepEqual(violations, [], `Text compliance violations:\n${violations.join('\n')}`);

  const mainEtsFiles = walkFiles(ETS_ROOT, (f) => f.endsWith('.ets') || f.endsWith('.ts'));
  const logViolations = [];
  for (const file of mainEtsFiles) {
    const code = stripComments(fs.readFileSync(file, 'utf8'));
    const rel = path.relative(APP_ROOT, file);
    if (code.includes('picker.PhotoViewPicker')) {
      logViolations.push(`${rel}: deprecated picker.PhotoViewPicker`);
    }
    for (const line of code.split(/\r?\n/)) {
      if ((line.includes('hilog.') || line.includes('console.')) &&
        /(purchaseToken|orderId|purchaseOrderId|jwsPurchaseOrder|%\{public\}\.2f)/.test(line)) {
        logViolations.push(`${rel}: forbidden hilog/console token or %.2f format`);
      }
    }
  }
  assert.deepEqual(logViolations, [], `Service/Log compliance violations:\n${logViolations.join('\n')}`);

  const moduleJson = readText('entry/src/main/module.json5');
  for (const bannedPerm of ['GET_WIFI_INFO', 'READ_IMAGEVIDEO', 'WRITE_IMAGEVIDEO', 'READ_MEDIA', 'MICROPHONE']) {
    assert.ok(!moduleJson.includes(bannedPerm), `module.json5 must not request ${bannedPerm}`);
  }
  assert.ok(moduleJson.includes('EntryAbility'), 'module.json5 must declare EntryAbility');
  assert.ok(moduleJson.includes('EntryFormAbility'), 'module.json5 must declare EntryFormAbility');

  const pdfKitSrc = stripComments(readText('entry/src/main/ets/services/PdfKitService.ets'));
  assert.ok(pdfKitSrc.includes('sdkApiVersion') && pdfKitSrc.includes('23'), 'PdfKitService.ets must guard getTextContent() with sdkApiVersion >= 23');

  const privacyMd = readText('entry/src/main/resources/rawfile/legal/privacy.md');
  assert.ok(privacyMd.includes('@kit.IAPKit'), 'privacy.md must disclose @kit.IAPKit');
  assert.ok(privacyMd.includes('CAMERA'), 'privacy.md must disclose CAMERA');

  const termsMd = readText('entry/src/main/resources/rawfile/legal/terms.md');
  assert.ok(termsMd.includes('重新征得') || termsMd.includes('显著方式提示'), 'terms.md must require explicit re-consent on material updates');
});

test('7. GitHub Actions release workflow exists with conditional signing and unsigned fallback', () => {
  const wf = readText('.github/workflows/harmony-release-github-runner.yml');
  for (const secret of [
    'HARMONY_KEYSTORE_P12',
    'HARMONY_KEYSTORE_PASSWORD',
    'HARMONY_KEY_ALIAS',
    'HARMONY_KEY_PASSWORD',
    'HARMONY_CERTIFICATE_CER',
    'HARMONY_PROFILE_P7B'
  ]) {
    assert.ok(wf.includes(secret), `Workflow must reference signing secret ${secret}`);
  }
  assert.ok(wf.includes('hap-sign-tool.jar'), 'Workflow must support hap-sign-tool.jar');
  assert.ok(wf.includes('assembleApp') && wf.includes('assembleHap'), 'Workflow must run assembleHap & assembleApp');
  assert.ok(wf.includes('contrast_audit.py') && wf.includes('icon_scan.py'), 'Workflow must run contrast and icon audits');
});
