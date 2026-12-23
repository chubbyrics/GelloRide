import * as crypto from 'node:crypto';

/**
 * Encryption at rest for photos (selfies, licenses, OR/CR, IDs) and 2-step secrets.
 * AES-256-GCM: each item gets its own random IV and an integrity tag, so a stolen
 * database copy shows only scrambled bytes without DATA_KEY (which lives on Render only).
 */
let key: Buffer | null = null;

export function initVault(dataKey: string | undefined, jwtSecret: string) {
  if (dataKey) {
    const raw = /^[0-9a-f]{64}$/i.test(dataKey) ? Buffer.from(dataKey, 'hex') : crypto.createHash('sha256').update(dataKey).digest();
    key = raw;
  } else {
    // Fallback so nothing breaks: derived from JWT_SECRET. Set DATA_KEY so the two can be changed separately.
    key = Buffer.from(crypto.hkdfSync('sha256', jwtSecret, 'gelloride-vault', 'photos-v1', 32));
    console.warn('DATA_KEY is not set. Photos are encrypted with a key derived from JWT_SECRET. Set DATA_KEY on Render.');
  }
}

const VERSION = 1;

export function seal(plain: Buffer): Buffer {
  if (!key) throw new Error('Vault not ready.');
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv('aes-256-gcm', key, iv);
  const body = Buffer.concat([c.update(plain), c.final()]);
  return Buffer.concat([Buffer.from([VERSION]), iv, c.getAuthTag(), body]);
}

/** Reads sealed data. Old, not yet encrypted photos (they start with the JPEG or PNG marker) pass through. */
export function open(stored: Buffer): Buffer {
  if (!key) throw new Error('Vault not ready.');
  if (stored[0] !== VERSION) return stored;
  const d = crypto.createDecipheriv('aes-256-gcm', key, stored.subarray(1, 13));
  d.setAuthTag(stored.subarray(13, 29));
  return Buffer.concat([d.update(stored.subarray(29)), d.final()]);
}

export const sealText = (t: string) => 'enc1:' + seal(Buffer.from(t, 'utf8')).toString('base64');
export const openText = (t: string | null | undefined) => (!t ? '' : t.startsWith('enc1:') ? open(Buffer.from(t.slice(5), 'base64')).toString('utf8') : t);

/** Encrypts anything saved before encryption existed. Safe to run on every start. */
export async function sealExisting(db: { query: (q: string, p?: unknown[]) => Promise<{ rows: any[] }> }) {
  const photos = (await db.query('SELECT user_id, kind, data FROM user_photos WHERE get_byte(data, 0) <> $1', [VERSION])).rows;
  for (const r of photos) await db.query('UPDATE user_photos SET data = $1 WHERE user_id = $2 AND kind = $3', [seal(Buffer.from(r.data)), r.user_id, r.kind]);
  const secrets = (await db.query("SELECT id, totp_secret FROM users WHERE totp_secret IS NOT NULL AND totp_secret NOT LIKE 'enc1:%'")).rows;
  for (const r of secrets) await db.query('UPDATE users SET totp_secret = $1 WHERE id = $2', [sealText(r.totp_secret), r.id]);
  return photos.length + secrets.length;
}
