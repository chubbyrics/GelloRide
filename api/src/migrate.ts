import * as fs from 'node:fs';
import * as path from 'node:path';
import * as bcrypt from 'bcryptjs';
import { Db, poolDb } from './db';

/** Runs every migrations/*.sql file once, in name order. */
export async function migrate(db: Db, dir = path.join(__dirname, '..', '..', 'migrations')) {
  await db.exec(
    'CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, at timestamptz NOT NULL DEFAULT now())',
  );
  const done = new Set(
    (await db.query<{ name: string }>('SELECT name FROM schema_migrations')).rows.map((r) => r.name),
  );
  const files = fs.readdirSync(dir).filter((f) => f.endsWith('.sql')).sort();
  for (const file of files) {
    if (done.has(file)) continue;
    await db.exec(fs.readFileSync(path.join(dir, file), 'utf8'));
    await db.query('INSERT INTO schema_migrations (name) VALUES ($1)', [file]);
  }
}

/** Creates the first admin from ADMIN_EMAIL / ADMIN_PASSWORD if there is none yet. */
export async function seedAdmin(db: Db, email?: string, password?: string) {
  if (!email) return false;
  // The owner account (ADMIN_EMAIL) may show full contact details.
  await db.query("UPDATE users SET can_reveal = true WHERE lower(email) = $1 AND role = 'admin'", [email.trim().toLowerCase()]);
  if (!password) return false;
  const have = await db.query("SELECT 1 FROM users WHERE role = 'admin' LIMIT 1");
  if (have.rows.length) return false;
  await db.query(
    "INSERT INTO users (email, password_hash, full_name, role, can_reveal) VALUES ($1, $2, 'Admin', 'admin', true) ON CONFLICT DO NOTHING",
    [email.trim().toLowerCase(), await bcrypt.hash(password, 12)],
  );
  return true;
}

/** ADMIN_INVITES="a@x.com,b@x.com": super admins with no password yet. They create it the first time they sign in. */
export async function seedInvites(db: Db, list?: string) {
  let n = 0;
  for (const raw of (list ?? '').split(',')) {
    const email = raw.trim().toLowerCase();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) continue;
    const name = email.split('@')[0].replace(/[._\d]+/g, ' ').trim() || 'Admin';
    const r = await db.query(
      "INSERT INTO users (email, full_name, role, admin_level, invited_at) VALUES ($1,$2,'admin','super', now()) ON CONFLICT DO NOTHING RETURNING id",
      [email, name.replace(/\b\w/g, (c) => c.toUpperCase())],
    );
    n += r.rows.length;
  }
  return n;
}

if (require.main === module) {
  const url = process.env.PGHOST ? undefined : process.env.DATABASE_URL;
  if (!url && !process.env.PGHOST) {
    console.error('Set PGHOST, PGUSER and PGPASSWORD (or DATABASE_URL) first.');
    process.exit(1);
  }
  const db = poolDb(url);
  migrate(db)
    .then(() => seedAdmin(db, process.env.ADMIN_EMAIL, process.env.ADMIN_PASSWORD))
    .then((made) => {
      console.log(made ? 'Database ready. First admin created.' : 'Database ready.');
      return db.close();
    })
    .catch((e) => {
      console.error(e);
      process.exit(1);
    });
}
