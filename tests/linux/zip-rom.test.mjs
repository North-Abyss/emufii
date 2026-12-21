import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const require = createRequire(path.join(repoRoot, 'app-desktop/package.json'));
const esbuild = require('esbuild');
const tmp = mkdtempSync(path.join(tmpdir(), 'emufii-zip-'));
const out = path.join(tmp, 'zipRom.mjs');

await esbuild.build({
  entryPoints: [path.join(repoRoot, 'app-desktop/src/main/library/zipRom.ts')],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: out,
});
const { detectZipConsole, listZipEntries } = await import(pathToFileURL(out).href);
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));

function makeZip(name, entries) {
  const dest = path.join(tmp, name);
  const script = `
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], 'w')
for e in sys.argv[2:]:
    z.writestr(e, b'not-a-real-rom')
z.close()
`;
  execFileSync('python3', ['-c', script, dest, ...entries]);
  return dest;
}

test('lists archive entries without extracting them', async () => {
  const zip = makeZip('pokemon.zip', ['Pokemon Diamond.nds']);
  assert.deepEqual(await listZipEntries(zip), ['Pokemon Diamond.nds']);
});

test('NDS zip is detected from its contents, not its filename', async () => {
  const zip = makeZip('No_Console_In_Name.zip', ['Kirby.nds']);
  assert.equal(await detectZipConsole(zip), 'DS');
});

test('GBA zip is detected from its contents as GBA, separate from DS', async () => {
  const zip = makeZip('Advance Wars.zip', ['advance_wars.gba']);
  assert.equal(await detectZipConsole(zip), 'GBA');
});

test('folder name is used when the archive has no ROM-like entry', async () => {
  const dir = path.join(tmp, 'GBA');
  execFileSync('mkdir', ['-p', dir]);
  const zip = path.join(dir, 'misc.zip');
  execFileSync('python3', [
    '-c',
    "import sys,zipfile; z=zipfile.ZipFile(sys.argv[1],'w'); z.writestr('readme.txt',b'x'); z.close()",
    zip,
  ]);
  assert.equal(await detectZipConsole(zip), 'GBA');
});
