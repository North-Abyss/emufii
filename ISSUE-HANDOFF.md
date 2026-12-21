# Issue handoff for the Emufii owner

Short version: **two issues were opened because they are two different problems
with two different owners/decisions.** They are not duplicates.

## Issue #32 — performance / backend decision

**What it asks:** consider a Lite mode or a lighter backend for low-end Linux.

**Why it is separate:** it is about the *running app's footprint*. It needs a
product decision from maintainers (Lite mode preset, minimum specs, or exploring
Tauri/Slinky). No code change is proposed yet — by design.

**Evidence (reproducible, no ROMs):**
- CI job `memory-2gb` in `.github/workflows/linux-hardening.yml`, 2 GB / 2 CPU
  container, real Emufii (`APP_PATH=.`), 8 s sample.
- App process-tree peak: **965 MB** in CI (815 MB locally).
- App + 256 MB synthetic game stand-in: **1259 MB** in CI (1108 MB locally).
- The probe invalidates dead/empty measurements, so these are real app numbers.
- Software rendering (xvfb/swiftshader) is a worst case; we say that explicitly.
- Full numbers: `LINUX-HARDENING-VERIFICATION.md`.

**Decision needed:** does the maintainer want (1) a Lite mode preset, (2) docs
for minimum specs, and/or (3) exploration of a Tauri/Slinky backend? We can
implement (1) and the benchmark after agreement.

## Issue #33 — distribution decision

**What it asks:** publish Linux desktop artifacts, or document a channel for them.

**Why it is separate:** it is about *getting the app*, not how much RAM it uses.
`electron-builder.yml` already targets AppImage/deb/tar.gz x64+arm64 and CI
built all six successfully. But Releases contain only `Emufii-3.0.2-170.apk`,
so a Linux user has no official download. A curl helper cannot honestly install
what is not published.

**Evidence:** `gh release view v3.0.2 --json assets` → one APK; `PACKAGING-PASS`
job green in the fork workflow; `tools/install-emufii.sh` + `LINUX-CLI-INSTALL.md`
provide `install`/`update`/`uninstall`/`status`, checksum verification and a
clear error when no Linux asset exists.

**Decision needed:** attach CI-built artifacts to releases (with SHA-256), and
whether the helper/workflow should become an upstream PR.

## Candidate third issue — updater offers Android release to Desktop

Screenshot evidence (captured from a two-window multiplayer test): a Desktop
`v2.0.4` window shows **"Emufii 3.0.2 is available"** with Android release notes
and an "Update now" button. Cause: `app:checkForUpdates` compares the desktop
version to the latest GitHub release tag, which is the Android `v3.0.2` APK; no
desktop asset is attached. Fixed **fork-only** in `d85de38` (only offer an update
when a matching desktop asset exists). Not yet reported upstream — can be opened
on maintainer request with the screenshot.

## What we did not do

- No PR, no ROMs, no emulator downloads, no keys/codes, no publishing.
- No claim that games run under 1 GB — the measured combined figure is over it.
- No claim that Linux support was added — it already exists.

## Links

- Fork branch: https://github.com/North-Abyss/emufii/tree/ci/linux-hardening
- Agent rules and reproduction: `AGENTS.md`
- Evidence: `LINUX-HARDENING-VERIFICATION.md`
- CI run: https://github.com/North-Abyss/emufii/actions/workflows/linux-hardening.yml
