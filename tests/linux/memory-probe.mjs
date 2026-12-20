#!/usr/bin/env node
/**
 * Linux memory probe for Emufii Desktop.
 *
 * Launches the built Electron app inside a (possibly headless) X session,
 * samples the RSS of the whole Electron process tree from /proc, and also
 * starts a synthetic "game-like" child that holds a fixed amount of RAM.
 *
 * IMPORTANT: no ROMs are downloaded or used. A real emulator + real game cannot
 * be measured in CI; the synthetic child is a documented proxy. Claims based on
 * this probe must say "app process tree" and "synthetic workload", not "games".
 *
 * Usage:
 *   ELECTRON_BIN=node_modules/.bin/electron \
 *   DURATION_MS=8000 RSS_LIMIT_MB=1024 SYNTHETIC_MB=256 \
 *   node tests/linux/memory-probe.mjs
 */
import fs from 'node:fs';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';

const ELECTRON_BIN = process.env.ELECTRON_BIN || 'node_modules/.bin/electron';
const APP_PATH = process.env.APP_PATH || '.'; // must point at the built app
const DURATION_MS = Number(process.env.DURATION_MS || 8000);
const RSS_LIMIT_MB = Number(process.env.RSS_LIMIT_MB || 1024);
const SYNTHETIC_MB = Number(process.env.SYNTHETIC_MB || 256);
// When false, an over-budget combined result is reported but does not fail CI.
// Used by the workflow so the measured gap stays visible as evidence.
const STRICT_COMBINED = process.env.STRICT_COMBINED !== '0';
const SAMPLE_MS = Number(process.env.SAMPLE_MS || 250);
const OUTPUT = process.env.OUTPUT || 'artifacts/memory-report.json';

function readNum(file) {
  try {
    const text = fs.readFileSync(file, 'utf8');
    const m = text.match(/^VmRSS:\s+(\d+)\s+kB/m);
    return m ? Number(m[1]) / 1024 : 0; // MB
  } catch {
    return 0;
  }
}

function ppidOf(pid) {
  try {
    const stat = fs.readFileSync(`/proc/${pid}/stat`, 'utf8');
    const end = stat.lastIndexOf(')');
    return Number(stat.slice(end + 2).trim().split(/\s+/)[1]);
  } catch {
    return 0;
  }
}

function electronTreeRss(rootPid) {
  const all = fs
    .readdirSync('/proc')
    .filter((n) => /^\d+$/.test(n))
    .map(Number);
  const children = new Map();
  for (const pid of all) {
    const ppid = ppidOf(pid);
    if (!children.has(ppid)) children.set(ppid, []);
    children.get(ppid).push(pid);
  }
  const queue = [rootPid];
  const seen = new Set();
  let total = 0;
  while (queue.length) {
    const pid = queue.shift();
    if (seen.has(pid)) continue;
    seen.add(pid);
    total += readNum(`/proc/${pid}/status`);
    for (const child of children.get(pid) || []) queue.push(child);
  }
  return total;
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function launchArgs() {
  const args = ['--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage'];
  if (process.env.ELECTRON_EXTRA_ARGS) args.push(...process.env.ELECTRON_EXTRA_ARGS.split(' '));
  args.push(APP_PATH); // load Emufii, not Electron's default app
  if (!process.env.DISPLAY) {
    const probe = spawnSync('sh', ['-c', 'command -v xvfb-run'], { encoding: 'utf8' });
    if (probe.status === 0) return { cmd: 'xvfb-run', args: ['-a', ELECTRON_BIN, ...args] };
  }
  return { cmd: ELECTRON_BIN, args };
}

async function main() {
  const { cmd, args } = launchArgs();
  const app = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'], env: process.env, detached: true });
  app.stdout.on('data', () => {});
  app.stderr.on('data', (chunk) => {
    const line = String(chunk).trim();
    if (line) process.stderr.write(`[electron] ${line}\n`);
  });

  // Synthetic stand-in for an emulator + game. Holds RAM, does not touch ROMs.
  const game = spawn(
    process.execPath,
    [
      '-e',
      `const b=Buffer.alloc(${SYNTHETIC_MB}*1024*1024,1); b[0]=1;` +
        `setInterval(()=>{b[0]=(b[0]+1)%256},1000);`,
    ],
    { stdio: 'ignore', detached: true }
  );

  await sleep(600); // let the renderer settle
  const start = Date.now();
  const samples = [];
  let appPeak = 0;
  let combinedPeak = 0;
  while (Date.now() - start < DURATION_MS) {
    const appRss = electronTreeRss(app.pid);
    const gameRss = readNum(`/proc/${game.pid}/status`);
    appPeak = Math.max(appPeak, appRss);
    combinedPeak = Math.max(combinedPeak, appRss + gameRss);
    samples.push({ t_ms: Date.now() - start, app_mb: +appRss.toFixed(1), synthetic_mb: +gameRss.toFixed(1) });
    await sleep(SAMPLE_MS);
  }

  // Capture the status BEFORE we terminate it ourselves.
  const appExitedEarly = app.exitCode !== null || app.signalCode !== null;

  function killTree(pid, signal) {
    try {
      process.kill(-pid, signal); // detached process group: wrapper + renderer children
    } catch {
      try { process.kill(pid, signal); } catch {}
    }
  }
  killTree(app.pid, 'SIGTERM');
  killTree(game.pid, 'SIGTERM');
  await sleep(300);
  killTree(app.pid, 'SIGKILL');
  killTree(game.pid, 'SIGKILL');

  // A "pass" with a dead app is worthless. Reject it explicitly.
  const valid = !appExitedEarly && appPeak > 0 && samples.some((s) => s.app_mb > 0);

  const report = {
    generated_at: new Date().toISOString(),
    platform: process.platform,
    electron_bin: cmd,
    app_path: APP_PATH,
    duration_ms: DURATION_MS,
    limit_mb: RSS_LIMIT_MB,
    synthetic_game_mb: SYNTHETIC_MB,
    app_peak_rss_mb: +appPeak.toFixed(1),
    combined_peak_rss_mb: +combinedPeak.toFixed(1),
    app_exited_early: appExitedEarly,
    measurement_valid: valid,
    pass_app: valid && appPeak < RSS_LIMIT_MB,
    pass_combined: valid && combinedPeak < RSS_LIMIT_MB,
    combined_enforced: STRICT_COMBINED,
    note: 'No ROMs used; synthetic child is a proxy for an emulator+game workload.',
    samples,
  };

  fs.mkdirSync(path.dirname(OUTPUT), { recursive: true });
  fs.writeFileSync(OUTPUT, JSON.stringify(report, null, 2) + '\n');
  console.log(
    `app peak ${report.app_peak_rss_mb} MB | app+synthetic peak ${report.combined_peak_rss_mb} MB | ` +
      `limit ${RSS_LIMIT_MB} MB | pass=${report.pass_app && report.pass_combined}`
  );
  if (valid && !report.pass_combined) {
    console.warn(
      `BUDGET GAP: app + ${SYNTHETIC_MB} MB synthetic game exceeded ${RSS_LIMIT_MB} MB ` +
        `(${report.combined_peak_rss_mb} MB). Evidence only${STRICT_COMBINED ? ' (failing)' : ' (not enforced in this run)'}.`
    );
  }

  if (!report.pass_app || (!report.pass_combined && STRICT_COMBINED)) process.exitCode = 1;
}

main().catch((err) => {
  console.error(err);
  process.exitCode = 2;
});
