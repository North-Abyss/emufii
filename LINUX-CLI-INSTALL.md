# Installing the Emufii Linux desktop app from the command line

`tools/install-emufii.sh` is a small POSIX `sh` helper that installs a Linux
desktop build of Emufii into your home directory. It runs as a normal user:
**no `sudo`, no root, no ROM downloads and no proprietary blobs.** Node.js is
only needed if you build the app yourself from source.

> **Be honest about what exists:** upstream GitHub Releases currently publish
> **only an Android APK**. There is **no Linux desktop binary** in the official
> release. This helper will not pretend one is available - when it cannot find
> a Linux artifact it stops with an actionable message instead of downloading
> something unrelated.

## Quick install

```sh
curl -fsSL https://raw.githubusercontent.com/North-Abyss/emufii/ci/linux-hardening/tools/install-emufii.sh | sh -s -- install
```

`install` is the default, so `sh -s --` and `sh -s -- install` are equivalent.

If you have the repository checked out, you can also run the script directly:

```sh
sh tools/install-emufii.sh install
```

### Security note

`curl ... | sh` runs code from the source you pipe - only use a URL you trust.
For extra safety, pin the version or asset URL and verify a SHA-256 checksum
(see below) instead of following `latest`.

## Commands

| Command | What it does |
| --- | --- |
| `install` | Install the latest available Linux build (default). Safe to run twice. |
| `update` | Stage a new version, then atomically switch the `current` symlink and command symlink. |
| `uninstall` | Remove only files this helper created; keep your config and games. |
| `status` | Print the installed version, source metadata and bin symlink target. |
| `help` | Show usage and environment variables. |

```sh
sh tools/install-emufii.sh update
sh tools/install-emufii.sh status
sh tools/install-emufii.sh uninstall
sh tools/install-emufii.sh help
```

## Environment variables

All variables are optional and have sane defaults.

| Variable | Default | Purpose |
| --- | --- | --- |
| `EMUFII_VERSION` | `latest` | Release tag/id to query, or `latest`. |
| `EMUFII_REPO` | `jojodogm-ctrl/emufii` | GitHub `owner/repo` for the Releases API. |
| `EMUFII_ASSET_URL` | *(empty)* | Direct artifact URL/path; skips the GitHub lookup. |
| `EMUFII_CHECKSUM_URL` | *(empty)* | SHA-256 checksum file URL/path. |
| `EMUFII_INSTALL_DIR` | `$HOME/.local/share/emufii` | Where version directories are stored. |
| `EMUFII_BIN_DIR` | `$HOME/.local/bin` | Where the `emufii` command symlink is created. |
| `EMUFII_DESKTOP_DIR` | `$HOME/.local/share/applications` | Freedesktop desktop entry directory. |
| `EMUFII_DESKTOP` | `1` | Set to `0` to skip the desktop entry entirely. |

`EMUFII_ASSET_URL` accepts an `https://`/`http://` URL, a `file://` URL or a
plain local path. It is the supported way to install a build you made locally
or an artifact produced by CI in a fork.

## Pinning a version and verifying a checksum

By default the script queries
`https://api.github.com/repos/$EMUFII_REPO/releases/$EMUFII_VERSION` (using
`grep`/`sed`, not `jq`), picks a Linux asset that matches your architecture
(`x64` for `x86_64`/`amd64`, `arm64` for `aarch64`/`arm64`) and prefers
`tar.gz` over `AppImage` over `.deb`. It automatically uses a checksum file
published in the same release when one is present.

You can pin everything explicitly:

```sh
EMUFII_VERSION=v3.0.2 \
EMUFII_ASSET_URL=https://example.invalid/Emufii-3.0.2-x64.tar.gz \
EMUFII_CHECKSUM_URL=https://example.invalid/Emufii-3.0.2-x64.tar.gz.sha256 \
sh tools/install-emufii.sh install
```

The checksum file may be a standard `sha256sum` manifest
(`<digest>  <filename>`) or a bare 64-character digest. When a manifest is
used, verification is done with `sha256sum -c` against the downloaded file.
If the checksum does not match, the install stops before extracting anything.

If no checksum is available, the helper prints a warning rather than claiming
the download was verified.

## There is no official Linux binary (yet)

Official Releases contain the Android APK only. If the API lookup finds no
matching Linux asset, the helper prints:

- that Linux artifacts are not published upstream yet, and
- how to build locally with `npm ci && npm run dist:linux`.

Build from source:

```sh
cd app-desktop
npm ci
npm run dist:linux
# artifacts appear in app-desktop/release/
```

Then install your own `tar.gz`, `AppImage` or `.deb`:

```sh
EMUFII_ASSET_URL=./app-desktop/release/Emufii-2.0.4-x64.tar.gz \
sh tools/install-emufii.sh install
```

CI artifacts from a fork can be consumed the same way by passing the artifact
URL via `EMUFII_ASSET_URL` (and its SHA-256 file via `EMUFII_CHECKSUM_URL`).
The helper never downloads ROMs, game files or vendor blobs.

The install step supports:

- **`.tar.gz`** (preferred) - extracted into a version directory;
- **`.AppImage`** - copied, made executable, then symlinked;
- **`.deb`** - unpacked with `ar x` + `tar`, without `dpkg` or `sudo`.

## Where files go

With the default settings, after `install` or `update`:

```text
$HOME/.local/share/emufii/
  .<version>/                staged app files (one directory per version)
    .emufii-managed          marker: this directory is helper-owned
    .emufii-source           recorded version, repo, arch, asset URL, timestamp
  current -> .<version>      symlink switched atomically on update

$HOME/.local/bin/emufii -> $HOME/.local/share/emufii/current/<executable>
$HOME/.local/share/applications/emufii.desktop   (unless EMUFII_DESKTOP=0)
```

Add `$HOME/.local/bin` to your `PATH` if it is not already there:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

`status` reports the installed label, the recorded source and where the
command symlink points.

## Uninstall behavior

```sh
sh tools/install-emufii.sh uninstall
```

`uninstall` removes **only app-managed files**:

- the `current` symlink,
- version directories carrying the `.emufii-managed` marker,
- the `$HOME/.local/bin/emufii` symlink **only if** it points into the install
  directory (an unrelated command with the same name is left alone),
- the desktop entry **only if** it carries the installer's marker comment.

It keeps everything else and prints what was kept, notably configuration under
`$HOME/.config` (for example `$HOME/.config/emufii`), any ROMs, saves and
emulator data, and other files you placed in `~/.local/bin`.

Re-running `install` with the same version is idempotent: the staging directory
is rebuilt and the symlinks are swapped into place again.

## Requirements and license

- Linux on `x64` (`x86_64`/`amd64`) or `arm64` (`aarch64`/`arm64`); other
  architectures fail with a clear message.
- `sh`, `curl`, `tar`, `mktemp`, `grep`, `sed`, `sha256sum` and `ar` (for
  `.deb`). No `jq`, no `sudo`, no root.
- Node.js 20+ and npm are needed **only** if you build the desktop app from
  source with `npm ci && npm run dist:linux`.

Emufii is free software licensed under **AGPL-3.0**. The project does not
include, download or redistribute ROMs, games, console firmware or proprietary
blobs; you must supply those yourself and follow their own licenses.
