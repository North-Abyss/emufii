import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';

// Bundle the real TypeScript module so the test exercises shipped logic.
// Works from any cwd; only needs `npm ci` in app-desktop first.
const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const require = createRequire(path.join(repoRoot, 'app-desktop/package.json'));
const esbuild = require('esbuild');
const tmp = mkdtempSync(path.join(tmpdir(), 'emufii-updates-'));
const out = path.join(tmp, 'updates.mjs');
await esbuild.build({
  entryPoints: [path.join(repoRoot, 'app-desktop/src/main/updates.ts')],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: out,
});
const { selectDesktopUpdate, isNewerSemver } = await import(pathToFileURL(out).href);
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));

const apk = (name) => ({ name, browser_download_url: `https://example.invalid/${name}` });

test('Android-only releases are never offered as a desktop update', () => {
  const result = selectDesktopUpdate(
    '2.0.4',
    [
      { tag_name: 'v3.0.2', assets: [apk('Emufii-3.0.2-170.apk')], body: 'Android notes' },
      { tag_name: 'v3.0.1', assets: [apk('Emufii-3.0.1-169.apk')], body: 'Android notes' },
    ],
    'linux'
  );
  assert.equal(result.updateAvailable, false);
  assert.equal(result.latestVersion, '2.0.4');
  assert.equal(result.asset, null);
  assert.match(result.notes, /No Desktop binary/i);
});

test('newest release with a desktop asset is chosen', () => {
  const deb = { name: 'emufii_2.1.0_amd64.deb', browser_download_url: 'https://example.invalid/emufii_2.1.0_amd64.deb' };
  const result = selectDesktopUpdate(
    '2.0.4',
    [
      { tag_name: 'v3.0.2', assets: [apk('Emufii-3.0.2-170.apk')], body: 'Android notes' },
      { tag_name: 'v2.1.0-desktop', assets: [deb], body: 'Desktop notes', html_url: 'https://example.invalid/r' },
    ],
    'linux'
  );
  assert.equal(result.updateAvailable, true);
  assert.equal(result.latestVersion, '2.1.0');
  assert.equal(result.asset.name, 'emufii_2.1.0_amd64.deb');
  assert.equal(result.notes, 'Desktop notes');
});

test('a desktop release at the current version is not offered again', () => {
  const result = selectDesktopUpdate(
    '2.0.4',
    [{ tag_name: 'v2.0.4-desktop', assets: [apk('emufii-2.0.4.AppImage')] }],
    'linux'
  );
  assert.equal(result.updateAvailable, false);
  assert.equal(result.latestVersion, '2.0.4');
});

test('semver comparison handles multi-digit components', () => {
  assert.equal(isNewerSemver('2.0.4', '2.0.10'), true);
  assert.equal(isNewerSemver('2.0.4', '2.0.3'), false);
  assert.equal(isNewerSemver('3.0.2', '2.0.4'), false);
});
