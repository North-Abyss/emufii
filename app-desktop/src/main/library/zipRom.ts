/**
 * Minimal ZIP archive inspection for ROM library scanning.
 *
 * Reads only the ZIP central directory - never extracts or executes ROM data.
 * Used to classify zipped ROMs whose archive filename does not mention the
 * console (e.g. "Pokemon Diamond.zip" containing "pokemon.nds").
 */
import { open } from 'node:fs/promises';

const EOCD_SIGNATURE = 0x06054b50;
const CENTRAL_SIGNATURE = 0x02014b50;

export async function listZipEntries(filePath: string, limit = 128): Promise<string[]> {
  const handle = await open(filePath, 'r');
  try {
    const stat = await handle.stat();
    if (stat.size < 22) return [];

    // End of Central Directory lives in the last 64 KiB (+ comment slack).
    const tailLength = Math.min(stat.size, 66 * 1024);
    const tail = Buffer.allocUnsafe(tailLength);
    await handle.read(tail, 0, tailLength, stat.size - tailLength);

    let eocd = -1;
    for (let i = tail.length - 22; i >= 0; i--) {
      if (tail.readUInt32LE(i) === EOCD_SIGNATURE) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) return [];

    const count = tail.readUInt16LE(eocd + 10);
    let offset = tail.readUInt32LE(eocd + 16);
    const names: string[] = [];

    for (let i = 0; i < count && names.length < limit; i++) {
      const header = Buffer.allocUnsafe(46);
      await handle.read(header, 0, 46, offset);
      if (header.readUInt32LE(0) !== CENTRAL_SIGNATURE) break;

      const nameLength = header.readUInt16LE(28);
      const extraLength = header.readUInt16LE(30);
      const commentLength = header.readUInt16LE(32);
      const nameBuffer = Buffer.allocUnsafe(nameLength);
      await handle.read(nameBuffer, 0, nameLength, offset + 46);
      names.push(nameBuffer.toString('utf8'));

      offset += 46 + nameLength + extraLength + commentLength;
    }
    return names;
  } finally {
    await handle.close();
  }
}

const FOLDER_CONSOLES: Record<string, string> = {
  gba: 'GBA', gameboyadvance: 'GBA', mgba: 'GBA',
  nds: 'DS', ds: 'DS', nintendods: 'DS',
  ps2: 'PS2', playstation2: 'PS2',
  psp: 'PSP', playstationportable: 'PSP',
  '3ds': '3DS', n3ds: '3DS', nintendo3ds: '3DS',
  switch: 'Switch', nintendoswitch: 'Switch',
  wii: 'Wii', nintendowii: 'Wii',
  gc: 'GameCube', ngc: 'GameCube', gamecube: 'GameCube',
};

/** Classify a zipped ROM by the files inside it, falling back to its folder. */
export async function detectZipConsole(filePath: string): Promise<string | null> {
  let names: string[] = [];
  try {
    names = await listZipEntries(filePath);
  } catch {
    names = [];
  }

  for (const name of names) {
    const lower = name.toLowerCase();
    const base = lower.split('/').pop() || lower;
    if (/\.(nds|dsi|ids|srl)$/.test(base)) return 'DS';
    if (/\.(gba|agb)$/.test(base)) return 'GBA';
    if (/\.(3ds|cxi|cci|cia)$/.test(base)) return '3DS';
    if (/\.(nsp|xci)$/.test(base)) return 'Switch';
    if (/\.iso$/.test(base)) {
      if (lower.includes('psp')) return 'PSP';
      if (lower.includes('ps2')) return 'PS2';
      if (lower.includes('wii')) return 'Wii';
    }
  }

  const parts = filePath.toLowerCase().split(/[\\/]/).reverse();
  for (const part of parts) {
    const cleaned = part.replace(/[^a-z0-9]/g, '');
    if (FOLDER_CONSOLES[cleaned]) return FOLDER_CONSOLES[cleaned];
  }
  return null;
}
