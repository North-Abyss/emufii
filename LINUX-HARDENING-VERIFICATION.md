# Linux hardening — verification evidence

Companion to `PLAN.md` and `PROMPT.md`. Everything below was measured locally on
2026-12-20 under a hard 2 GB / 2 CPU container cap, then encoded as CI in
`.github/workflows/linux-hardening.yml`. No ROMs, no emulator downloads, no
secrets, no private repos, no upstream files changed in the research phase.

## 1. Plan check (before testing)

| PLAN.md claim | Verdict | Evidence |
| --- | --- | --- |
| Electron 33 + TS, `npm run dist:linux` → AppImage/deb/tar.gz x64+arm64 | ✅ verified | `app-desktop/package.json:13-30`, `electron-builder.yml:17-32` |
| Linux emulator detection + `wireguard.ts`/`coordinator.ts` exist | ✅ verified | `app-desktop/README.md:46-81`, `src/main/network/` |
| Custom emulator path (issue #27) is the best PR candidate | ❌ **stale** | Already implemented: `storage.ts:43,158`, `SettingsScreen.ts:1080-1111`, `ipc.ts:534-555`, `manager.ts:65-66,...` |
| WireGuard "interface names" gap | ⚠️ mostly addressed | `wireguard.ts:97-115` uses nmcli → wg-quick; config validated (`:46-51`), mode 0600 (`:91`) |
| "Lite mode" (disable SFX/animations) to propose | ❌ **stale** | Both toggles already exist: `SettingsScreen.ts:629-640,1193-1202` |
| Emulator matrix only PSP/PS2/GC-Wii | ❌ **stale** | melonDS, mGBA, Azahar/Citra/Lime3DS, Eden/Ryujinx/Yuzu detected in `manager.ts:305-427,774-813` |
| Upstream publishes Linux desktop binaries | ❌ **false** | Releases contain only `Emufii-3.0.2-170.apk` (`gh release view v3.0.2`) |

## 2. Test results

### 2.1 Constrained memory (`tests/linux/memory-probe.mjs`)

Environment: `node:20-bookworm-slim` + xvfb/swiftshader, `--memory=2g
--memory-swap=2g --cpus=2`, real Emufii (`npm run build`), 8 s sample window,
256 MB synthetic child standing in for an emulator+game. **No ROMs used.**

| Metric | Measured | Limit | Result |
| --- | --- | --- | --- |
| App process-tree peak RSS (local) | **814.8 MB** | 1024 MB | ✅ pass |
| App + synthetic game peak RSS (local) | **1108.3 MB** | 1024 MB | ❌ **BUDGET GAP** |
| App process-tree peak RSS (GitHub Actions, artifact `linux-memory-report`) | **965.1 MB** | 1024 MB | ✅ pass (narrow margin) |
| App + synthetic game peak RSS (GitHub Actions) | **1258.6 MB** | 1024 MB | ❌ **BUDGET GAP** |

Honest reading: on this software-rendered headless stack the app alone stays
under 1 GB, but adding even a modest 256 MB emulator-like process pushes the
combined footprint **~84 MB over** the 1 GB budget. This is evidence for the
"old devices" concern, not proof about real GPU-backed gameplay. The workflow
records the gap (`STRICT_COMBINED=0`) instead of hiding it or failing the build.

Bug found and fixed during testing: an initial probe reported a false "pass"
because `xvfb-run` was missing `xauth` (app never launched), and a later one
measured Electron's *default app* because no app path was passed. The probe now
rejects dead/empty measurements (`measurement_valid`) and passes `APP_PATH=.`.

### 2.2 Multi-container network (`tests/netplay/`)

Two Alpine containers with `NET_ADMIN`, WireGuard peers at `10.66.1.2` and
`10.66.1.3` (matching the address plan in `wireguard.ts`), HTTP health endpoint
over the tunnel. Result: `wg-quick up` on both peers, successful handshake,
`GET /health → 200 emufii-ok`, `peer-b` exited 0 (`NETPLAY-TEST-PASS`).
A zero-byte readiness sentinel caused one false timeout; fixed by writing a
non-empty marker.

### 2.3 Packaging

`npm run dist:linux` builds all six targets (AppImage/deb/tar.gz × x64/arm64)
but electron-builder then tries to **publish** and fails without `GH_TOKEN`.
That is expected and out of scope: CI uses the same command with
`--publish never`, so no release is created and no secret is needed.

### 2.4 curl installer (`tools/install-emufii.sh`)

Local tar.gz with checksum: `install → run installed binary → status →
update → uninstall → status` all passed; SHA-256 verified via `sha256sum -c`;
symlinks swapped atomically; config intentionally kept on uninstall. The helper
refuses to pretend an upstream Linux binary exists and prints build instructions.

## 3. Claims we can and cannot make

**Can:** "The app process tree peaked at ~815 MB and app + a 256 MB synthetic
game at ~1.11 GB in a 2 GB software-rendered Linux container; CI reproduces it."
"WireGuard config shape used by the app supports a working handshake and HTTP
over two containers." "A no-sudo curl helper installs/updates/uninstalls a
locally built Linux artifact."

**Cannot:** "Games run in under 1 GB" (no ROMs/emulators were used; measured
value is over 1 GB anyway). "Linux support was added" (it already exists).
"Tauri/Rust rewrite is merged" (it is only a proposal).

## 4. Next actions (only after CI is green)

1. **Issue (evidence-backed):** Desktop high memory on low-end Linux — request
   Lite mode / lighter backend. Include §2.1 numbers, note software rendering,
   propose benchmark → maintainer agreement → PR. Never demand a rewrite.
2. **Issue (documentation/reality):** Linux build targets exist but no Linux
   artifact is published on Releases; ask whether CI can attach AppImage/deb/
   tar.gz. Link the curl helper as the consumer.
3. **PR candidate (narrow):** make emulator config paths Flatpak-aware on Linux
   — `manager.ts:104-117` (PPSSPP), `:450-454` (Dolphin), melonDS/mGBA write to
   `~/.config/...` while Flatpak apps read `~/.var/app/<id>/config/...`;
   only PCSX2 (`:197-210`) handles this today.
