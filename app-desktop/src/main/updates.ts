/**
 * Pure update-selection logic for Emufii Desktop.
 *
 * GitHub Releases mix Android and Desktop artifacts. The desktop updater must
 * only ever offer a release that actually contains a downloadable binary for
 * the running platform. Kept separate from ipc.ts so it can be unit-tested
 * without Electron.
 */

export interface ReleaseAsset {
  name?: string;
  browser_download_url?: string;
}

export interface Release {
  tag_name?: string;
  assets?: ReleaseAsset[];
  html_url?: string;
  body?: string;
}

export interface DesktopUpdate {
  latestVersion: string;
  updateAvailable: boolean;
  release: Release | null;
  asset: ReleaseAsset | null;
  notes: string;
}

export function parseSemver(value: string): number[] {
  const clean = (value || '').replace(/^v/i, '').split('-')[0];
  return clean.split('.').map((n) => parseInt(n, 10) || 0);
}

export function isNewerSemver(current: string, latest: string): boolean {
  const c = parseSemver(current);
  const l = parseSemver(latest);
  for (let i = 0; i < Math.max(c.length, l.length); i++) {
    const cv = c[i] || 0;
    const lv = l[i] || 0;
    if (lv > cv) return true;
    if (lv < cv) return false;
  }
  return false;
}

/** Pick a desktop binary for this platform from a release's asset list. */
export function desktopAsset(release: Release, platform: NodeJS.Platform): ReleaseAsset | null {
  const assets = Array.isArray(release.assets) ? release.assets : [];
  const has = (ext: string) =>
    assets.find((a) => typeof a.name === 'string' && a.name.toLowerCase().endsWith(ext)) || null;

  if (platform === 'win32') return has('.exe');
  if (platform === 'linux') return has('.appimage') || has('.deb');
  if (platform === 'darwin') return has('.dmg');
  return null;
}

/**
 * Select the newest Desktop release from a list (newest first).
 * Android-only releases are ignored entirely.
 */
export function selectDesktopUpdate(
  currentVersion: string,
  releases: Release[],
  platform: NodeJS.Platform
): DesktopUpdate {
  for (const release of Array.isArray(releases) ? releases : []) {
    const asset = desktopAsset(release, platform);
    if (!asset || !release.tag_name) continue;

    const taggedVersion = release.tag_name.replace(/^v/i, '').replace(/-desktop.*$/i, '');
    if (!taggedVersion) continue;

    return {
      latestVersion: taggedVersion,
      updateAvailable: isNewerSemver(currentVersion, taggedVersion),
      release,
      asset,
      notes:
        release.body ||
        'Includes the latest Emufii Desktop improvements, real-time friend status updates, and emulator configurations.',
    };
  }

  return {
    latestVersion: currentVersion,
    updateAvailable: false,
    release: null,
    asset: null,
    notes: 'No Desktop binary is attached to any recent release. Your installation is up to date.',
  };
}
