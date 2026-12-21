import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const require = createRequire(path.join(repoRoot, 'app-desktop/package.json'));
const esbuild = require('esbuild');
const tmp = mkdtempSync(path.join(tmpdir(), 'emufii-art-'));
const out = path.join(tmp, 'embeddedIcons.mjs');
await esbuild.build({
  entryPoints: [path.join(repoRoot, 'app-desktop/src/main/library/embeddedIcons.ts')],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: out,
});
const { normalizeArtName, getLibretroThumbnailsRepo, getLibretroBoxartUrl, getLibretroFallbackUrl } =
  await import(pathToFileURL(out).href);
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));

test('archive names are normalised to Libretro naming', () => {
  assert.equal(normalizeArtName('Mario Party DS (E)(XenoPhobia).zip'), 'Mario Party DS (Europe)');
  assert.equal(normalizeArtName('Touch Detective (USA).zip'), 'Touch Detective (USA)');
  assert.equal(normalizeArtName('Kirby_Super_Stars_Ultra_(U)(XenoPhobia).nds'), 'Kirby Super Stars Ultra (USA)');
  assert.equal(normalizeArtName('1704 - Mario Party DS (E)(XenoPhobia).nds'), 'Mario Party DS (Europe)');
  assert.equal(normalizeArtName('1897 - Advance Guardian Heroes (E)(RisingCaravan).gba'), 'Advance Guardian Heroes (Europe)');
  assert.equal(normalizeArtName('Fire Emblem - the Sacred Stones # GBA.GBA'), 'Fire Emblem - the Sacred Stones');
});

test('GBA uses its own thumbnail repository', () => {
  assert.equal(getLibretroThumbnailsRepo('GBA', 'Advance Wars.gba'), 'Nintendo_-_Game_Boy_Advance');
  assert.match(getLibretroBoxartUrl('GBA', 'Advance Wars.gba'), /Nintendo_-_Game_Boy_Advance/);
});

test('fallback is a chain of candidate URLs, not a dead single URL', () => {
  const fallback = getLibretroFallbackUrl('GBA', 'Advance Wars.gba', 'Advance Wars');
  assert.ok(fallback.includes('|'), 'expected multiple candidates');
  assert.ok(fallback.split('|').some((u) => u.includes('Advance%20Wars%20(USA).png')));
  assert.match(fallback, /Nintendo_-_Game_Boy_Advance/);
});
