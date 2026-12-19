import { Pool } from 'pg';

/** The only database features the API uses. Works with node-postgres and PGlite. */
export interface Db {
  query<T = any>(sql: string, params?: unknown[]): Promise<{ rows: T[] }>;
  exec(sql: string): Promise<void>;
}

export function poolDb(url: string): Db & { close(): Promise<void> } {
  const pool = new Pool({
    connectionString: url,
    ssl: /sslmode=disable|localhost|127\.0\.0\.1/.test(url)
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
