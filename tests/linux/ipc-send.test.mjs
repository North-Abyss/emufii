import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const source = readFileSync(path.join(repoRoot, 'app-desktop/src/main/ipc.ts'), 'utf8');

test('send() forwards to webContents instead of recursing', () => {
  const body = source.match(/const send = \(channel[^\n]*\n[\s\S]*?\n  \};/)?.[0] || '';
  assert.ok(body.length > 0, 'send() helper not found');
  assert.match(body, /mainWindow\.webContents\.send\(channel, payload\)/);
  assert.doesNotMatch(body, /^\s*send\(channel, payload\);/m, 'send() must not call itself');
});
