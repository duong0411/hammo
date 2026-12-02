const { Pool } = require('pg');

const connectionString =
  process.env.DATABASE_URL ||
  'postgresql://hammo:hammo_local_dev_pw@db:5432/hammo';

const pool = new Pool({ connectionString });

async function initDb(retries = 12) {
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      await pool.query('SELECT 1');
      await pool.query(`
        CREATE TABLE IF NOT EXISTS users (
          id SERIAL PRIMARY KEY,
          name TEXT NOT NULL,
          email TEXT UNIQUE NOT NULL,
          phone TEXT DEFAULT '',
          password_hash TEXT NOT NULL,
          chip_id TEXT NOT NULL DEFAULT 'hammo',
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      `);
      await pool.query(`
        CREATE TABLE IF NOT EXISTS password_resets (
          id SERIAL PRIMARY KEY,
          user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
          email TEXT NOT NULL,
          code_hash TEXT NOT NULL,
          expires_at TIMESTAMPTZ NOT NULL,
          used BOOLEAN NOT NULL DEFAULT FALSE,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      `);
      await pool.query(`
        CREATE INDEX IF NOT EXISTS idx_password_resets_email
        ON password_resets (email, used, expires_at DESC);
      `);
      console.log('[DB] PostgreSQL ready & schema initialized');
      return;
    } catch (err) {
      console.warn(
        `[DB] Waiting for PostgreSQL (${attempt}/${retries}): ${err.message}`,
      );
      if (attempt === retries) throw err;
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
}

module.exports = { pool, initDb };
