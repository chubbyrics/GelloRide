import { Pool } from 'pg';

/** The only database features the API uses. Works with node-postgres and PGlite. */
export interface Db {
  query<T = any>(sql: string, params?: unknown[]): Promise<{ rows: T[] }>;
  exec(sql: string): Promise<void>;
}

/**
 * Connects with one DATABASE_URL, or (when `url` is undefined) with the standard
 * PGHOST, PGPORT, PGUSER, PGPASSWORD and PGDATABASE settings. The separate settings
 * avoid trouble with symbols in the password.
 */
export function poolDb(url?: string): Db & { close(): Promise<void> } {
  const host = url ?? process.env.PGHOST ?? '';
  const pool = new Pool({
    ...(url ? { connectionString: url } : {}),
    ssl: /sslmode=disable|localhost|127\.0\.0\.1/.test(host)
      ? undefined
      : { rejectUnauthorized: false },
    max: Number(process.env.DB_POOL_MAX ?? 5),
  });
  return {
    query: async (sql, params) => {
      const r = await pool.query(sql, params as any[]);
      return { rows: r.rows };
    },
    exec: async (sql) => {
      await pool.query(sql);
    },
    close: () => pool.end(),
  };
}
