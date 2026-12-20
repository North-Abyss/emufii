#!/bin/sh
# install-emufii.sh - curl-install helper for the Emufii Linux desktop app.
#
# Design goals:
#   * POSIX sh, no jq, no sudo, no root requirement.
#   * No ROM downloads and no proprietary blobs - we only handle the open
#     source desktop app artifact (tar.gz / AppImage / .deb).
#   * Everything lands under $HOME by default, so `curl ... | sh` is safe to
#     run as a normal user.
#
# Usage:
#   curl -fsSL <raw-url>/install-emufii.sh | sh -s -- install
#   sh tools/install-emufii.sh [install|update|uninstall|status|help]
#
set -eu

PROG=${0##*/}
BIN_NAME=emufii

# ---------------------------------------------------------------------------
# Configuration (environment overrides, all optional)
# ---------------------------------------------------------------------------
HOME_DIR=${HOME:-}
if [ -z "$HOME_DIR" ]; then
  printf '%s: error: HOME is not set\n' "$PROG" >&2
  exit 1
fi

VERSION=${EMUFII_VERSION:-latest}                 # latest, a tag, or a release id
REPO=${EMUFII_REPO:-jojodogm-ctrl/emufii}          # GitHub owner/repo
ASSET_URL=${EMUFII_ASSET_URL:-}                    # direct override (tests, fork CI)
CHECKSUM_URL=${EMUFII_CHECKSUM_URL:-}              # SHA-256 checksum file URL/path
INSTALL_DIR=${EMUFII_INSTALL_DIR:-$HOME_DIR/.local/share/emufii}
BIN_DIR=${EMUFII_BIN_DIR:-$HOME_DIR/.local/bin}
# Use "-" (not ":-") so an explicitly empty value disables the desktop entry.
DESKTOP_DIR=${EMUFII_DESKTOP_DIR-$HOME_DIR/.local/share/applications}
EMUFII_DESKTOP=${EMUFII_DESKTOP:-1}                # set to 0 to skip desktop entry

CURRENT_LINK=$INSTALL_DIR/current
TMP_WORK=""

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------
die()  { printf '%s: error: %s\n' "$PROG" "$*" >&2; exit 1; }
warn() { printf '%s: warning: %s\n' "$PROG" "$*" >&2; }
info() { printf '%s\n' "$*"; }

security_note() {
  cat <<EOF
Security note: 'curl ... | sh' executes code from the source you pipe. Only
use a URL you trust. Pinning EMUFII_VERSION / EMUFII_ASSET_URL and verifying a
SHA-256 file with EMUFII_CHECKSUM_URL is strongly recommended.
EOF
}

cleanup() {
  if [ -n "$TMP_WORK" ] && [ -d "$TMP_WORK" ]; then
    rm -rf "$TMP_WORK"
  fi
  return 0
}
trap cleanup EXIT
trap 'cleanup; exit 130' HUP INT TERM

# Atomic symlink/file swap: create the replacement next to the destination,
# then rename over it in one operation. GNU mv -T keeps a symlink-to-directory
# from being followed; the fallback keeps BusyBox systems working.
atomic_swap() {
  _tmp=$1
  _dst=$2
  if mv -Tf "$_tmp" "$_dst" 2>/dev/null; then
    return 0
  fi
  rm -f "$_dst"
  mv -f "$_tmp" "$_dst"
}

# Strip query strings and return just the file name of a URL or path.
asset_basename() {
  _u=${1%%\?*}
  printf '%s\n' "${_u##*/}"
}

sanitize_label() {
  printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'
}

detect_arch() {
  machine=$(uname -m)
  case "$machine" in
    x86_64|amd64) ARCH=x64 ;;
    aarch64|arm64) ARCH=arm64 ;;
    *) die "Unsupported architecture '$machine'. Emufii Linux builds target x64 (x86_64/amd64) and arm64 (aarch64/arm64)." ;;
  esac
}

# ---------------------------------------------------------------------------
# GitHub Releases discovery - no jq, just grep/sed over the API JSON.
# Default lookup: https://api.github.com/repos/$EMUFII_REPO/releases/$EMUFII_VERSION
# Tags use /releases/tags/<tag>; numeric release ids use /releases/<id>.
# ---------------------------------------------------------------------------
api_url_for_version() {
  case "$VERSION" in
    latest) printf 'https://api.github.com/repos/%s/releases/latest\n' "$REPO" ;;
    ''|*[!0-9]*) printf 'https://api.github.com/repos/%s/releases/tags/%s\n' "$REPO" "$VERSION" ;;
    *) printf 'https://api.github.com/repos/%s/releases/%s\n' "$REPO" "$VERSION" ;;
  esac
}

# Return 0 if asset name "$1" has extension "$2" and matches detected ARCH.
asset_matches() {
  name=$1
  want=$2
  lower=$(printf '%s' "$name" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz')
  case "$lower" in
    *.tar.gz|*.tgz) kind=tar.gz ;;
    *.appimage) kind=AppImage ;;
    *.deb) kind=deb ;;
    *) return 1 ;;
  esac
  if [ "$kind" != "$want" ]; then
    return 1
  fi
  case "$ARCH" in
    x64)
      case "$lower" in *arm64*|*aarch64*) return 1 ;; esac
      case "$lower" in *x64*|*x86_64*|*amd64*) : ;; *) return 1 ;; esac
      ;;
    arm64)
      case "$lower" in *x64*|*x86_64*|*amd64*) return 1 ;; esac
      case "$lower" in *arm64*|*aarch64*) : ;; *) return 1 ;; esac
      ;;
  esac
  return 0
}

detect_kind_from_url() {
  name=$(asset_basename "$ASSET_URL")
  lower=$(printf '%s' "$name" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz')
  case "$lower" in
    *.tar.gz|*.tgz) FOUND_KIND=tar.gz ;;
    *.appimage) FOUND_KIND=AppImage ;;
    *.deb) FOUND_KIND=deb ;;
    *) return 1 ;;
  esac
}

no_asset_error() {
  cat >&2 <<EOF
$PROG: error: no Linux desktop artifact is published upstream for $ARCH.

Upstream GitHub Releases currently publish only the Android APK. There is no
Linux x64/arm64 binary to download, and this helper will not fetch ROMs or
proprietary blobs.

Build the desktop app locally instead:

  cd app-desktop && npm ci && npm run dist:linux

Then point the helper at your build, or at a CI-built artifact from a fork:

  EMUFII_ASSET_URL=./app-desktop/release/Emufii-2.0.4-$ARCH.tar.gz sh tools/install-emufii.sh install
  EMUFII_ASSET_URL=https://example.invalid/Emufii-$ARCH.tar.gz sh tools/install-emufii.sh install

Set EMUFII_CHECKSUM_URL to a SHA-256 checksum file to verify the download.
EOF
  exit 1
}

discover_asset() {
  api_url=$(api_url_for_version)
  info "Querying $api_url"
  json=$TMP_WORK/release.json
  if ! curl -fsSL "$api_url" -o "$json"; then
    die "Could not read release information from $api_url. Check EMUFII_REPO and EMUFII_VERSION, then retry."
  fi
  if [ ! -s "$json" ]; then
    die "Empty response from $api_url. Check EMUFII_REPO and EMUFII_VERSION, then retry."
  fi

  # One asset URL per line, extracted from the JSON "browser_download_url".
  grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' "$json" 2>/dev/null \
    | sed -e 's/^.*browser_download_url"[[:space:]]*:[[:space:]]*"//' -e 's/"$//' \
    > "$TMP_WORK/assets.txt" || true

  # If the release ships a checksum file, use it automatically.
  while IFS= read -r u; do
    if [ -z "$u" ]; then
      continue
    fi
    n=$(asset_basename "$u")
    case "$n" in
      *sha256*|*SHA256*|*checksum*|*Checksum*|*.sha256) CHECKSUM_URL=$u; break ;;
    esac
  done < "$TMP_WORK/assets.txt"

  # Preference order: tar.gz (preferred), then AppImage, then .deb.
  for kind in tar.gz AppImage deb; do
    while IFS= read -r u; do
      if [ -z "$u" ]; then
        continue
      fi
      n=$(asset_basename "$u")
      if asset_matches "$n" "$kind"; then
        ASSET_URL=$u
        FOUND_KIND=$kind
        return 0
      fi
    done < "$TMP_WORK/assets.txt"
  done

  no_asset_error
}

# ---------------------------------------------------------------------------
# Download / checksum / extraction
# ---------------------------------------------------------------------------
fetch() {
  src=$1
  dst=$2
  case "$src" in
    http://*|https://*)
      curl -fsSL "$src" -o "$dst" || die "Download failed: $src"
      ;;
    file://*)
      path=${src#file://}
      if [ ! -f "$path" ]; then
        die "File not found: $path"
      fi
      cp "$path" "$dst"
      ;;
    *)
      if [ ! -f "$src" ]; then
        die "File not found: $src"
      fi
      cp "$src" "$dst"
      ;;
  esac
}

verify_checksum() {
  if [ -z "$CHECKSUM_URL" ]; then
    info "  checksum: none available (set EMUFII_CHECKSUM_URL to verify)"
    return 0
  fi

  sums=$TMP_WORK/checksums.txt
  if ! fetch "$CHECKSUM_URL" "$sums"; then
    warn "checksum file could not be downloaded; continuing without verification"
    return 0
  fi

  asset_name=$(asset_basename "$ASSET_URL")
  one=$TMP_WORK/one-checksum.txt
  # Keep only the entry for this asset and normalise it to sha256sum format.
  awk -v n="$asset_name" '
    { name=$NF; sub(/^\*/, "", name); sub(/^.*\//, "", name);
      if (name == n) print $1 "  " n }
  ' "$sums" > "$one"
  if [ -s "$one" ]; then
    # sha256sum -c style verification, run from the directory holding the asset.
    if (cd "$TMP_WORK" && sha256sum -c one-checksum.txt); then
      info "  checksum: OK (sha256sum -c)"
    else
      die "SHA-256 checksum verification failed for $asset_name"
    fi
    return 0
  fi

  # Some releases publish a bare 64-hex digest instead of a checksum manifest.
  # Only trust it when the file has a single line, so a manifest for other
  # assets cannot be mistaken for a digest of this one.
  lines=$(awk 'END {print NR+0}' "$sums")
  if [ "$lines" -le 1 ]; then
    digest=$(awk 'NR==1 && NF==1 && length($1)==64 && $1 ~ /^[0-9a-fA-F]+$/ {print $1}' "$sums")
    if [ "${#digest}" -eq 64 ]; then
      actual=$(sha256sum "$asset_file" | awk '{print $1}')
      if [ "$actual" = "$digest" ]; then
        info "  checksum: OK (sha256)"
      else
        die "SHA-256 checksum mismatch for $asset_name"
      fi
      return 0
    fi
  fi

  warn "no checksum entry for $asset_name; verification skipped"
}

# electron-builder tar.gz files normally contain one top-level folder; flatten
# it when present, but leave a flat archive (e.g. a locally built test asset)
# untouched.
extract_tarball() {
  archive=$1
  dest=$2
  roots=$(tar -tzf "$archive" 2>/dev/null | sed -e 's|^\./||' -e 's|/.*$||' | sort -u | sed '/^$/d')
  count=$(printf '%s\n' "$roots" | sed '/^$/d' | wc -l | tr -d ' ')
  if [ "$count" -eq 1 ] && tar -tzf "$archive" | grep -q "^$roots/"; then
    tar -xzf "$archive" -C "$dest" --strip-components=1
  else
    tar -xzf "$archive" -C "$dest"
  fi
}

extract_deb() {
  file=$1
  dest=$2
  # ar x + tar only: never call dpkg, apt or sudo.
  (cd "$TMP_WORK" && ar x "$file") || die "Could not extract .deb (is 'ar' installed?)"
  data=$(ls "$TMP_WORK"/data.tar.* 2>/dev/null | head -n 1 || true)
  if [ -z "$data" ]; then
    die "Could not find a data archive inside the .deb file"
  fi
  case "$data" in
    *.gz)  tar -xzf "$data" -C "$dest" ;;
    *.xz)  tar -xJf "$data" -C "$dest" ;;
    *.zst) tar --zstd -xf "$data" -C "$dest" || die "zstd support is required for this .deb" ;;
    *)     tar -xf "$data" -C "$dest" ;;
  esac
}

find_app_rel() {
  root=$1
  for c in emufii Emufii emufii.AppImage Emufii.AppImage \
           usr/bin/emufii usr/share/emufii/emufii usr/share/emufii/Emufii; do
    if [ -f "$root/$c" ]; then
      printf '%s\n' "$c"
      return 0
    fi
  done
  found=$(find "$root" -type f \( -name emufii -o -name Emufii -o -name '*.AppImage' \) -print 2>/dev/null | head -n 1 || true)
  if [ -n "$found" ]; then
    printf '%s\n' "${found#"$root"/}"
    return 0
  fi
  return 1
}

derive_label() {
  if [ "$VERSION" != "latest" ]; then
    LABEL=$(sanitize_label "$VERSION")
  else
    n=$(asset_basename "$ASSET_URL")
    for s in .tar.gz .tgz .AppImage .appimage .deb; do
      case "$n" in
        *"$s") n=${n%"$s"}; break ;;
      esac
    done
    LABEL=$(sanitize_label "$n")
  fi
  if [ -z "$LABEL" ]; then
    LABEL=local
  fi
}

install_desktop_entry() {
  if [ "$EMUFII_DESKTOP" = "0" ] || [ -z "$DESKTOP_DIR" ]; then
    return 0
  fi
  if ! mkdir -p "$DESKTOP_DIR" 2>/dev/null; then
    warn "cannot create $DESKTOP_DIR; skipping desktop entry"
    return 0
  fi
  dest=$DESKTOP_DIR/emufii.desktop
  tmp=$DESKTOP_DIR/.emufii.desktop.$$
  cat > "$tmp" <<EOF
[Desktop Entry]
# Managed by emufii installer (install-emufii.sh)
Type=Application
Name=Emufii
Comment=Play your emulators online with friends
Exec=$BIN_DIR/$BIN_NAME
Icon=emufii
Categories=Game;Emulator;Network;
Terminal=false
EOF
  atomic_swap "$tmp" "$dest"
  chmod 644 "$dest" 2>/dev/null || true
  info "  desktop: $dest"
}

prune_stale() {
  # Only remove version directories that carry our marker file.
  for d in "$INSTALL_DIR"/.[A-Za-z0-9]*; do
    if [ ! -d "$d" ]; then
      continue
    fi
    if [ ! -f "$d/.emufii-managed" ]; then
      continue
    fi
    if [ "$d" = "$STAGE" ]; then
      continue
    fi
    rm -rf "$d"
    info "  removed old version: ${d##*/}"
  done
}

# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------
do_install() {
  detect_arch
  security_note
  TMP_WORK=$(mktemp -d "${TMPDIR:-/tmp}/emufii-install.XXXXXX")

  if [ -z "$ASSET_URL" ]; then
    discover_asset
  else
    info "Using EMUFII_ASSET_URL override: $ASSET_URL"
    if ! detect_kind_from_url; then
      die "Unsupported asset type: $(asset_basename "$ASSET_URL"). Expected .tar.gz, .AppImage or .deb."
    fi
  fi

  derive_label
  info "Installing Emufii ($LABEL, $ARCH) into $INSTALL_DIR"

  asset_name=$(asset_basename "$ASSET_URL")
  asset_file=$TMP_WORK/$asset_name
  fetch "$ASSET_URL" "$asset_file"
  info "  downloaded: $asset_name"
  verify_checksum

  mkdir -p "$INSTALL_DIR" "$BIN_DIR"
  STAGE=$INSTALL_DIR/.$LABEL
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  printf 'managed-by=emufii-install-helper\n' > "$STAGE/.emufii-managed"
  {
    printf 'version=%s\n' "$VERSION"
    printf 'label=%s\n' "$LABEL"
    printf 'repo=%s\n' "$REPO"
    printf 'arch=%s\n' "$ARCH"
    printf 'asset_url=%s\n' "$ASSET_URL"
    printf 'installed_utc=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$STAGE/.emufii-source"

  case "$FOUND_KIND" in
    tar.gz)
      extract_tarball "$asset_file" "$STAGE"
      ;;
    AppImage)
      # Copy, make executable, then symlink - no AppImage runtime launch here.
      cp "$asset_file" "$STAGE/emufii"
      chmod 755 "$STAGE/emufii"
      ;;
    deb)
      extract_deb "$asset_file" "$STAGE"
      ;;
  esac

  APP_REL=$(find_app_rel "$STAGE" || true)
  if [ -z "$APP_REL" ]; then
    die "No Emufii executable was found inside the $FOUND_KIND asset"
  fi
  chmod 755 "$STAGE/$APP_REL" 2>/dev/null || true

  # Atomic symlink swap: new version is staged first, then "current" and the
  # command in ~/.local/bin are replaced in one rename each.
  tmp_link=$INSTALL_DIR/.current.$$
  ln -s ".$LABEL" "$tmp_link"
  atomic_swap "$tmp_link" "$CURRENT_LINK"

  tmp_bin=$BIN_DIR/.emufii.$$
  ln -s "$CURRENT_LINK/$APP_REL" "$tmp_bin"
  atomic_swap "$tmp_bin" "$BIN_DIR/$BIN_NAME"

  install_desktop_entry
  if [ "$CMD" = "update" ]; then
    prune_stale
  fi

  info "Installed Emufii $LABEL"
  info "  app dir: $STAGE"
  info "  current: $CURRENT_LINK -> $(readlink "$CURRENT_LINK")"
  info "  command: $BIN_DIR/$BIN_NAME -> $(readlink "$BIN_DIR/$BIN_NAME")"
}

do_uninstall() {
  info "Uninstalling Emufii..."
  removed=0

  if [ -L "$CURRENT_LINK" ]; then
    target=$(readlink "$CURRENT_LINK")
    rm -f "$CURRENT_LINK"
    info "  removed symlink: $CURRENT_LINK (was -> $target)"
    removed=1
  fi

  if [ -d "$INSTALL_DIR" ]; then
    for d in "$INSTALL_DIR"/.[A-Za-z0-9]*; do
      if [ -d "$d" ] && [ -f "$d/.emufii-managed" ]; then
        rm -rf "$d"
        info "  removed app dir: $d"
        removed=1
      fi
    done
    rmdir "$INSTALL_DIR" 2>/dev/null || true
  fi

  # Only remove the command symlink when it points into our install directory.
  if [ -L "$BIN_DIR/$BIN_NAME" ]; then
    target=$(readlink "$BIN_DIR/$BIN_NAME")
    case "$target" in
      "$INSTALL_DIR"/*)
        rm -f "$BIN_DIR/$BIN_NAME"
        info "  removed command symlink: $BIN_DIR/$BIN_NAME"
        removed=1
        ;;
      *)
        info "  kept unrelated command: $BIN_DIR/$BIN_NAME"
        ;;
    esac
  fi

  # Only remove the desktop entry if it carries our marker comment.
  if [ -n "$DESKTOP_DIR" ]; then
    dest=$DESKTOP_DIR/emufii.desktop
    if [ -f "$dest" ] && grep -q 'Managed by emufii installer' "$dest" 2>/dev/null; then
      rm -f "$dest"
      info "  removed desktop entry: $dest"
      removed=1
    fi
  fi

  if [ "$removed" -eq 0 ]; then
    info "  nothing to remove; Emufii was not installed by this helper"
  fi

  info "Kept (not managed by this installer):"
  info "  - configuration under $HOME_DIR/.config (e.g. $HOME_DIR/.config/emufii)"
  info "  - any ROMs, game files, saves and emulator data you added"
  info "  - $BIN_DIR and any other files you created there"
}

do_status() {
  if [ -L "$CURRENT_LINK" ]; then
    target=$(readlink "$CURRENT_LINK")
    stage=$INSTALL_DIR/$target
    info "Emufii: installed"
    info "  install dir: $INSTALL_DIR"
    info "  current: $CURRENT_LINK -> $target"
    if [ -f "$stage/.emufii-source" ]; then
      info "  source:"
      sed 's/^/    /' "$stage/.emufii-source"
    else
      info "  source: unknown (missing .emufii-source)"
    fi
  else
    info "Emufii: not installed (no $CURRENT_LINK symlink)"
  fi

  if [ -L "$BIN_DIR/$BIN_NAME" ]; then
    info "  command: $BIN_DIR/$BIN_NAME -> $(readlink "$BIN_DIR/$BIN_NAME")"
  else
    info "  command: $BIN_DIR/$BIN_NAME (missing)"
  fi

  if [ -n "$DESKTOP_DIR" ] && [ -f "$DESKTOP_DIR/emufii.desktop" ]; then
    info "  desktop entry: $DESKTOP_DIR/emufii.desktop"
  fi
}

help() {
  cat <<EOF
Usage: sh $PROG [install|update|uninstall|status|help]

Subcommands (default: install):
  install    Install a Linux desktop Emufii build into \$HOME/.local
  update     Install a new version and atomically switch the current symlink
  uninstall  Remove only files created by this helper (config is kept)
  status     Show installed version, source and bin symlink target
  help       Show this message

Environment variables:
  EMUFII_VERSION=latest          Release tag/id, or "latest"
  EMUFII_REPO=jojodogm-ctrl/emufii
  EMUFII_ASSET_URL=              Direct artifact URL/path (skips GitHub lookup)
  EMUFII_CHECKSUM_URL=           SHA-256 checksum file URL/path
  EMUFII_INSTALL_DIR=\$HOME/.local/share/emufii
  EMUFII_BIN_DIR=\$HOME/.local/bin
  EMUFII_DESKTOP_DIR=\$HOME/.local/share/applications
  EMUFII_DESKTOP=1               Set to 0 to skip the desktop entry

Upstream releases currently contain only the Android APK - no Linux binary.
Build locally with: cd app-desktop && npm ci && npm run dist:linux
Then use EMUFII_ASSET_URL with your tar.gz / AppImage / .deb artifact.

No sudo, no root and no ROM downloads. Emufii is AGPL-3.0.
EOF
}

CMD=${1:-install}
case "$CMD" in
  install|update)
    do_install
    ;;
  uninstall)
    do_uninstall
    ;;
  status)
    do_status
    ;;
  help|--help|-h)
    help
    ;;
  *)
    die "Unknown subcommand '$CMD'. Run: sh $PROG help"
    ;;
esac
