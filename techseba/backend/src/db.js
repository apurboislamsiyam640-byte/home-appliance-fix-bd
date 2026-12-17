'use strict';
const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');
const config = require('./config');

let pool = null;
if (config.databaseUrl) {
  const needsSsl =
    /sslmode=require/i.test(config.databaseUrl) || process.env.PGSSLMODE === 'require';
  pool = new Pool({
    connectionString: config.databaseUrl,
    ssl: needsSsl ? { rejectUnauthorized: false } : undefined,
  });
  pool.on('error', (err) => console.error('[db] pool error:', err.message));
} else {
  console.warn('[db] DATABASE_URL not set - /health works, /api routes return 503');
}

function query(text, params) {
  if (!pool) {
    const err = new Error('Database not configured (set DATABASE_URL)');
    err.status = 503;
    // Reject, never throw synchronously: callers build Promise.all([...])
    // arrays, and a sync throw there orphans the other promises, whose
    // unhandled rejections crash the process.
    return Promise.reject(err);
  }
  return pool.query(text, params);
}

/** Idempotent: schema.sql uses CREATE TABLE/INDEX IF NOT EXISTS throughout. */
async function initSchema() {
  if (!pool) return false;
  const sql = fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8');
  await pool.query(sql);
  console.log('[db] schema ready');
  return true;
}

module.exports = { pool, query, initSchema };
