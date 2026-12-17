import { NextResponse } from 'next/server';
import db from '@/lib/db';
import { broadcastSse } from '@/lib/realtime';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const insertReport = db.prepare(`
  INSERT INTO close_reports
    (account, account_name, server, currency, symbol, magic,
     closed_count, total_lot, close_profit, max_loss, margin_used,
     max_adverse_points, balance, equity, closed_at, inputs)
  VALUES
    (@account, @account_name, @server, @currency, @symbol, @magic,
     @closed_count, @total_lot, @close_profit, @max_loss, @margin_used,
     @max_adverse_points, @balance, @equity, @closed_at, @inputs)
`);

const selectReportById = db.prepare(
  'SELECT * FROM close_reports WHERE id = ?'
);

const selectReports = db.prepare(`
  SELECT * FROM (
    SELECT
      *,
      balance - LAG(balance) OVER (ORDER BY id) AS profit
    FROM close_reports
  )
  ORDER BY id DESC
  LIMIT ?
`);

const selectSummary = db.prepare(`
  SELECT
    COUNT(*)                        AS total_reports,
    COALESCE(SUM(closed_count), 0)  AS total_closed,
    COALESCE(SUM(total_lot), 0)     AS total_lot
  FROM close_reports
`);

const selectLastBalance = db.prepare(
  'SELECT balance FROM close_reports ORDER BY id DESC LIMIT 1'
);

const selectFirstReceived = db.prepare(
  'SELECT received_at FROM close_reports ORDER BY id ASC LIMIT 1'
);

const selectTotalProfit = db.prepare(`
  SELECT COALESCE(SUM(diff), 0) AS total_profit
  FROM (
    SELECT balance - LAG(balance) OVER (ORDER BY id) AS diff
    FROM close_reports
  )
  WHERE diff IS NOT NULL
`);

function toNumber(value) {
  if (value === null || value === undefined || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function toText(value, maxLength = 255) {
  if (typeof value !== 'string') return null;
  return value.trim().slice(0, maxLength);
}

function normalizeInputs(value) {
  if (value && typeof value === 'object' && !Array.isArray(value)) {
    const cleaned = {};
    for (const [key, entry] of Object.entries(value).slice(0, 100)) {
      cleaned[String(key).slice(0, 80)] = String(entry ?? '').slice(0, 200);
    }
    return JSON.stringify(cleaned);
  }
  if (typeof value === 'string' && value.length <= 20000) return value;
  return null;
}

function noStore(payload, init) {
  return NextResponse.json(payload, {
    ...init,
    headers: { 'Cache-Control': 'no-store' },
  });
}

export async function GET(request) {
  const url = new URL(request.url);
  const requested = Number(url.searchParams.get('limit'));
  const limit = Number.isFinite(requested)
    ? Math.min(Math.max(Math.trunc(requested), 1), 1000)
    : 200;

  const reports = selectReports.all(limit);
  const summary = selectSummary.get();
  const last = selectLastBalance.get();
  const first = selectFirstReceived.get();
  const total = selectTotalProfit.get();

  return noStore({
    ok: true,
    reports,
    summary: {
      total_reports: summary.total_reports,
      total_closed: summary.total_closed,
      total_lot: Number(summary.total_lot.toFixed(2)),
      total_profit: Number(total.total_profit.toFixed(2)),
      first_received_at: first ? first.received_at : null,
      last_balance: last ? last.balance : 0,
    },
  });
}

export async function POST(request) {
  const expectedKey = process.env.API_KEY;

  if (expectedKey) {
    const providedKey = request.headers.get('x-api-key');
    if (providedKey !== expectedKey) {
      return noStore(
        { ok: false, error: 'API key tidak valid' },
        { status: 401 }
      );
    }
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return noStore(
      { ok: false, error: 'Body harus berupa JSON yang valid' },
      { status: 400 }
    );
  }

  const closedCount = toNumber(body.closed_count ?? body.closedCount);
  const totalLot = toNumber(body.total_lot ?? body.totalLot);
  const balance = toNumber(body.balance);
  const equity = toNumber(body.equity);
  const closeProfit = toNumber(body.close_profit ?? body.closeProfit);
  const maxLossRaw = toNumber(body.max_loss ?? body.maxLoss);
  const maxLoss = maxLossRaw === null ? null : Math.abs(maxLossRaw);
  const marginUsedRaw = toNumber(body.margin_used ?? body.marginUsed);
  const marginUsed =
    marginUsedRaw === null || marginUsedRaw < 0 ? null : marginUsedRaw;
  const maxAdverseRaw = toNumber(
    body.max_adverse_points ?? body.maxAdversePoints
  );
  const maxAdversePoints =
    maxAdverseRaw === null || maxAdverseRaw < 0 ? null : maxAdverseRaw;
  const account = toNumber(body.account);
  const magic = toNumber(body.magic);

  if (closedCount === null || !Number.isInteger(closedCount) || closedCount < 0) {
    return noStore(
      { ok: false, error: 'closed_count wajib berupa bilangan bulat >= 0' },
      { status: 400 }
    );
  }

  if (totalLot === null || totalLot < 0) {
    return noStore(
      { ok: false, error: 'total_lot wajib berupa angka >= 0' },
      { status: 400 }
    );
  }

  if (balance === null) {
    return noStore(
      { ok: false, error: 'balance wajib berupa angka' },
      { status: 400 }
    );
  }

  const info = insertReport.run({
    account: account === null ? null : Math.trunc(account),
    account_name: toText(body.account_name ?? body.accountName),
    server: toText(body.server),
    currency: toText(body.currency, 20),
    symbol: toText(body.symbol, 50),
    magic: magic === null ? null : Math.trunc(magic),
    closed_count: closedCount,
    total_lot: totalLot,
    close_profit: closeProfit,
    max_loss: maxLoss,
    margin_used: marginUsed,
    max_adverse_points: maxAdversePoints,
    balance,
    equity,
    closed_at: toText(body.closed_at ?? body.closedAt, 50),
    inputs: normalizeInputs(body.inputs),
  });

  const report = selectReportById.get(info.lastInsertRowid);

  broadcastSse({
    type: 'report',
    id: report.id,
    received_at: report.received_at,
  });

  return noStore({ ok: true, report }, { status: 201 });
}

// Menghapus seluruh data laporan (reset database).
// Dilindungi konfirmasi teks "HAPUS" dan kunci reset (RESET_KEY/API_KEY).
export async function DELETE(request) {
  if (request.headers.get('x-confirm-reset') !== 'HAPUS') {
    return noStore(
      { ok: false, error: 'Konfirmasi reset tidak valid' },
      { status: 400 }
    );
  }

  const resetKey = process.env.RESET_KEY || process.env.API_KEY;
  if (resetKey) {
    const providedKey = request.headers.get('x-reset-key');
    if (providedKey !== resetKey) {
      return noStore(
        { ok: false, error: 'Kunci reset salah' },
        { status: 401 }
      );
    }
  }

  const origin = request.headers.get('origin');
  if (origin) {
    try {
      if (new URL(origin).host !== request.headers.get('host')) {
        return noStore(
          { ok: false, error: 'Permintaan reset ditolak' },
          { status: 403 }
        );
      }
    } catch {
      return noStore(
        { ok: false, error: 'Permintaan reset ditolak' },
        { status: 403 }
      );
    }
  }

  const info = db.prepare('DELETE FROM close_reports').run();
  try {
    db.prepare("DELETE FROM sqlite_sequence WHERE name = 'close_reports'").run();
  } catch {
    // Tabel sqlite_sequence belum ada; abaikan.
  }

  broadcastSse({ type: 'reset', deleted: info.changes });

  return noStore({ ok: true, deleted: info.changes });
}
