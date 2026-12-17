import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';

const dbPath =
  process.env.DATABASE_PATH || path.join(process.cwd(), 'data', 'reports.db');

fs.mkdirSync(path.dirname(dbPath), { recursive: true });

const globalForDb = globalThis;

const db = globalForDb.__monitorReportDb || new Database(dbPath);

// Idempotent: aman dijalankan ulang saat hot reload maupun saat start.
db.pragma('journal_mode = WAL');
db.pragma('busy_timeout = 5000');
db.exec(`
  CREATE TABLE IF NOT EXISTS close_reports (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    received_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    account       INTEGER,
    account_name  TEXT,
    server        TEXT,
    currency      TEXT,
    symbol        TEXT,
    magic         INTEGER,
    closed_count  INTEGER NOT NULL DEFAULT 0,
    total_lot     REAL    NOT NULL DEFAULT 0,
    close_profit  REAL,
    max_loss      REAL,
    margin_used   REAL,
    max_adverse_points REAL,
    balance       REAL    NOT NULL DEFAULT 0,
    equity        REAL,
    closed_at     TEXT,
    inputs        TEXT
  );

  CREATE INDEX IF NOT EXISTS idx_close_reports_received_at
    ON close_reports (received_at);
`);

// Migrasi database lama yang belum memiliki kolom tambahan.
const columns = db.prepare('PRAGMA table_info(close_reports)').all();
if (!columns.some((column) => column.name === 'inputs')) {
  db.exec('ALTER TABLE close_reports ADD COLUMN inputs TEXT');
}
if (!columns.some((column) => column.name === 'close_profit')) {
  db.exec('ALTER TABLE close_reports ADD COLUMN close_profit REAL');
}
if (!columns.some((column) => column.name === 'max_loss')) {
  db.exec('ALTER TABLE close_reports ADD COLUMN max_loss REAL');
}
if (!columns.some((column) => column.name === 'margin_used')) {
  db.exec('ALTER TABLE close_reports ADD COLUMN margin_used REAL');
}
if (!columns.some((column) => column.name === 'max_adverse_points')) {
  db.exec('ALTER TABLE close_reports ADD COLUMN max_adverse_points REAL');
}

globalForDb.__monitorReportDb = db;

export default db;
