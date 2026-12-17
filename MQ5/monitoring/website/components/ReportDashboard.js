'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Bar,
  CartesianGrid,
  Cell,
  ComposedChart,
  Legend,
  Line,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';

function formatNumber(value, maxDigits = 2) {
  if (value === null || value === undefined) return '-';
  return new Intl.NumberFormat('id-ID', {
    maximumFractionDigits: maxDigits,
  }).format(value);
}

const integerFormat = new Intl.NumberFormat('id-ID', {
  maximumFractionDigits: 0,
});

function formatInteger(value) {
  if (value === null || value === undefined) return '-';
  return integerFormat.format(value);
}

function formatSignedInteger(value) {
  if (value === null || value === undefined) return '-';
  return `${value > 0 ? '+' : ''}${integerFormat.format(value)}`;
}

function profitClass(value) {
  if (value === null || value === undefined || value === 0) return 'muted';
  return value > 0 ? 'pos' : 'neg';
}

function getPageNumbers(totalPages, currentPage) {
  const windowSize = 5;
  const start = Math.max(
    1,
    Math.min(currentPage - 2, totalPages - (windowSize - 1))
  );
  const end = Math.min(totalPages, start + (windowSize - 1));
  const pages = [];
  for (let page = start; page <= end; page += 1) pages.push(page);
  return pages;
}

const EA_INPUTS = [
  { key: 'InpAllSymbols', label: 'Hitung semua simbol (false = simbol chart saja)' },
  { key: 'InpFilterMagic', label: 'Filter berdasarkan Magic Number' },
  { key: 'InpModal', label: 'Modal awal akun' },
  { key: 'InpProfitMultiplier', label: 'Pengali keuntungan' },
  { key: 'InpProfitTarget', label: 'Notifikasi jika total profit melebihi nilai ini' },
  { key: 'InpSoundFile', label: 'File suara notifikasi' },
  { key: 'InpSoundInterval', label: 'Interval bunyi (detik)' },
  { key: 'InpBlinkColor', label: 'Warna kedip' },
  { key: 'InpShowPanel', label: 'Tampilkan panel info grafik' },
  { key: 'InpShowComma', label: 'Tampilkan koma pemisah ribuan' },
  { key: 'InpX', label: 'Posisi X panel' },
  { key: 'InpY', label: 'Posisi Y panel' },
  { key: 'InpLot', label: 'Lot awal (tombol 1)' },
  { key: 'InpMartingale', label: 'Pengali martingale per tombol' },
  { key: 'InpMartingaleSame', label: 'Jumlah transaksi dengan lot sama per level' },
  { key: 'InpMaxMartingale', label: 'Jumlah maksimal level martingale auto trade' },
  { key: 'InpMagic', label: 'Magic number order' },
  { key: 'InpFlashTaskbar', label: 'Taskbar MT5 ikut berkedip' },
  { key: 'InpAutoCloseProfit', label: 'Nilai dasar target auto close' },
  { key: 'InpAutoCloseLoss', label: 'Batas kerugian auto close (0 = nonaktif)' },
  { key: 'InpEarlyClose', label: 'Aktifkan Tutup Awal' },
  { key: 'InpEarlyTrades', label: 'Jumlah transaksi maksimal untuk Tutup Awal' },
  { key: 'InpEarlyProfit', label: 'Total keuntungan untuk Tutup Awal' },
  { key: 'InpAutoCloseOn', label: 'Auto close aktif saat EA dimulai' },
  { key: 'InpAutoTradeOn', label: 'Auto trade aktif saat EA dimulai' },
  { key: 'InpBBPeriod', label: 'Periode Bollinger Bands' },
  { key: 'InpBBDev', label: 'Deviasi Bollinger Bands' },
  { key: 'InpWPRPeriod', label: 'Periode Williams %R' },
  { key: 'InpWPROverbought', label: 'Level Overbought WPR (SELL)' },
  { key: 'InpWPROversold', label: 'Level Oversold WPR (BUY)' },
  { key: 'InpAutoDistance', label: 'Jarak antar transaksi otomatis (poin)' },
  { key: 'InpGridMultiplier', label: 'Pengali jarak grid antar transaksi' },
  { key: 'InpAutoStrongOnly', label: 'Auto trade hanya saat sinyal STRONG' },
  { key: 'InpWebsiteUrl', label: 'URL API website' },
  { key: 'InpWebsiteKey', label: 'API Key website (disamarkan)' },
];

function getInputValue(inputs, key) {
  if (!inputs) return '-';
  const value = inputs[key];
  if (value === undefined || value === null || value === '') return '-';
  if (value === 'true') return 'ON';
  if (value === 'false') return 'OFF';
  return String(value);
}

function toDate(value) {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function formatDateTime(value) {
  const date = toDate(value);
  if (!date) return value || '-';
  return date.toLocaleString('id-ID', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
}

function formatShortDate(value) {
  const date = toDate(value);
  if (!date) return value || '';
  return date.toLocaleString('id-ID', {
    day: '2-digit',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });
}

function formatDayName(date) {
  if (!date) return '-';
  return date.toLocaleDateString('id-ID', { weekday: 'long' });
}

function formatFullDate(date) {
  if (!date) return '-';
  return date.toLocaleDateString('id-ID', {
    day: '2-digit',
    month: 'long',
    year: 'numeric',
  });
}

function formatClock(date) {
  if (!date) return '-';
  return date.toLocaleTimeString('id-ID', {
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false,
  });
}

function formatDuration(totalSeconds) {
  const seconds = Math.max(0, Math.floor(Number(totalSeconds) || 0));
  const days = Math.floor(seconds / 86400);
  const hours = Math.floor((seconds % 86400) / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const secs = seconds % 60;

  const parts = [];
  if (days > 0) parts.push(`${days} Hari`);
  if (hours > 0) parts.push(`${hours} Jam`);
  if (minutes > 0) parts.push(`${minutes} Menit`);
  parts.push(`${secs} Detik`);

  return parts.join(' ');
}

function ChartTooltip({ active, payload, label }) {
  if (!active || !payload || payload.length === 0) return null;

  return (
    <div className="chart-tooltip">
      <div className="chart-tooltip-label">{label}</div>
      {payload.map((item) => (
        <div key={item.dataKey} className="chart-tooltip-row">
          <span style={{ color: item.color }}>{item.name}</span>
          <strong>
            {item.name === 'Saldo'
              ? formatInteger(item.value)
              : item.name === 'Keuntungan'
                ? formatSignedInteger(item.value)
                : formatNumber(item.value, 2)}
          </strong>
        </div>
      ))}
    </div>
  );
}

function SunIcon() {
  return (
    <svg
      className="icon"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41" />
    </svg>
  );
}

function MoonIcon() {
  return (
    <svg
      className="icon"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" />
    </svg>
  );
}

function LiveInfo({ dataStartAt }) {
  const [now, setNow] = useState(null);

  useEffect(() => {
    setNow(new Date());
    const timer = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);

  const startDate = toDate(dataStartAt);
  const dataAge = now && startDate ? (now - startDate) / 1000 : null;

  return (
    <section className="live-info">
      <article className="live-info-card">
        <div className="live-info-label">Hari</div>
        <div className="live-info-value">{formatDayName(now)}</div>
      </article>
      <article className="live-info-card">
        <div className="live-info-label">Tanggal</div>
        <div className="live-info-value">{formatFullDate(now)}</div>
      </article>
      <article className="live-info-card">
        <div className="live-info-label">Waktu Sekarang</div>
        <div className="live-info-value clock-value">{formatClock(now)}</div>
      </article>
      <article className="live-info-card">
        <div className="live-info-label">Waktu Data</div>
        <div className="live-info-value">
          {dataAge === null ? '-' : formatDuration(dataAge)}
        </div>
        <div className="live-info-sub">
          {startDate
            ? `Data pertama ${formatDateTime(startDate.toISOString())}`
            : 'Belum ada data'}
        </div>
      </article>
    </section>
  );
}

export default function ReportDashboard() {
  const [reports, setReports] = useState([]);
  const [summary, setSummary] = useState({
    total_reports: 0,
    total_closed: 0,
    total_lot: 0,
    total_profit: 0,
    first_received_at: null,
    last_balance: 0,
  });
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [lastUpdated, setLastUpdated] = useState(null);
  const [theme, setTheme] = useState('dark');
  const [resetOpen, setResetOpen] = useState(false);
  const [resetText, setResetText] = useState('');
  const [resetKey, setResetKey] = useState('');
  const [resetError, setResetError] = useState('');
  const [resetting, setResetting] = useState(false);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(10);

  useEffect(() => {
    const current = document.documentElement.getAttribute('data-theme');
    setTheme(current === 'light' ? 'light' : 'dark');
  }, []);

  const toggleTheme = () => {
    const next = theme === 'dark' ? 'light' : 'dark';
    setTheme(next);
    document.documentElement.setAttribute('data-theme', next);
    try {
      localStorage.setItem('theme', next);
    } catch {
      // Abaikan jika localStorage tidak tersedia.
    }
  };

  const loadReports = useCallback(async (silent = false) => {
    if (!silent) setLoading(true);
    try {
      const response = await fetch('/api/reports?limit=1000', {
        cache: 'no-store',
      });
      const data = await response.json();

      if (!response.ok || !data.ok) {
        throw new Error(data.error || 'Gagal mengambil data laporan');
      }

      setReports(data.reports || []);
      setSummary(
        data.summary || {
          total_reports: 0,
          total_closed: 0,
          total_lot: 0,
          total_profit: 0,
          first_received_at: null,
          last_balance: 0,
        }
      );
      setError('');
      setLastUpdated(new Date());
    } catch (err) {
      setError(err.message || 'Terjadi kesalahan saat mengambil data');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadReports();

    // Data hanya diperbarui saat EA mengirim laporan (event dari server),
    // bukan dengan polling interval.
    const source = new EventSource('/api/events');
    source.onmessage = (event) => {
      try {
        const message = JSON.parse(event.data);
        if (message.type === 'report' || message.type === 'reset') {
          loadReports(true);
        }
      } catch {
        // Abaikan pesan yang bukan JSON.
      }
    };

    return () => source.close();
  }, [loadReports]);

  useEffect(() => {
    if (!resetOpen) return undefined;
    const onKeyDown = (event) => {
      if (event.key === 'Escape' && !resetting) setResetOpen(false);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [resetOpen, resetting]);

  const openReset = () => {
    setResetText('');
    setResetKey('');
    setResetError('');
    setResetOpen(true);
  };

  const closeReset = () => {
    if (resetting) return;
    setResetOpen(false);
  };

  const confirmReset = async () => {
    if (resetText.trim().toUpperCase() !== 'HAPUS') {
      setResetError('Ketik HAPUS untuk mengonfirmasi penghapusan.');
      return;
    }

    setResetting(true);
    setResetError('');

    try {
      const response = await fetch('/api/reports', {
        method: 'DELETE',
        headers: {
          'X-Confirm-Reset': 'HAPUS',
          'X-Reset-Key': resetKey,
        },
      });
      const data = await response.json().catch(() => ({}));

      if (!response.ok || !data.ok) {
        throw new Error(data.error || 'Gagal menghapus data');
      }

      setResetOpen(false);
      setResetText('');
      setResetKey('');
      setReports([]);
      setSummary({
        total_reports: 0,
        total_closed: 0,
        total_lot: 0,
        total_profit: 0,
        first_received_at: null,
        last_balance: 0,
      });
      await loadReports(true);
    } catch (err) {
      setResetError(err.message || 'Gagal menghapus data');
    } finally {
      setResetting(false);
    }
  };

  const chartAxisColor = theme === 'dark' ? '#93a4c3' : '#64748b';
  const chartGridColor = theme === 'dark' ? '#223354' : '#dbe4f0';

  const latestCurrency = reports[0]?.currency || '';

  const latestInputs = useMemo(() => {
    const raw = reports[0]?.inputs;
    if (!raw) return null;
    if (typeof raw === 'object') return raw;
    try {
      return JSON.parse(raw);
    } catch {
      return null;
    }
  }, [reports]);

  const profitMultiplier = useMemo(() => {
    const raw = latestInputs ? Number(latestInputs.InpProfitMultiplier) : NaN;
    return Number.isFinite(raw) ? raw : 1;
  }, [latestInputs]);

  const modal = useMemo(() => {
    const raw = latestInputs ? Number(latestInputs.InpModal) : NaN;
    return Number.isFinite(raw) ? raw : null;
  }, [latestInputs]);

  const lastBalance = Number(summary.last_balance) || 0;
  const totalProfit =
    modal === null ? Number(summary.total_profit) || 0 : lastBalance - modal;
  const realProfit = totalProfit * profitMultiplier;

  const tableRows = useMemo(
    () =>
      reports.map((report) => {
        // Baris pertama (laporan paling lama) tidak punya saldo sebelumnya.
        // Gunakan profit yang dihitung EA saat close (close_profit).
        // Jika belum ada (laporan lama), fallback ke Saldo - Modal (InpModal).
        const profit =
          report.profit === null || report.profit === undefined
            ? report.close_profit !== null && report.close_profit !== undefined
              ? Number(report.close_profit)
              : modal === null
                ? null
                : report.balance - modal
            : report.profit;

        return {
          ...report,
          profit,
          real_profit:
            profit === null || profit === undefined
              ? null
              : profit * profitMultiplier,
        };
      }),
    [reports, profitMultiplier, modal]
  );

  const tableTotals = useMemo(
    () =>
      tableRows.reduce(
        (totals, report) => ({
          closed_count:
            totals.closed_count + (Number(report.closed_count) || 0),
          total_lot: totals.total_lot + (Number(report.total_lot) || 0),
          margin_used: totals.margin_used + (Number(report.margin_used) || 0),
          max_loss: Math.max(totals.max_loss, Number(report.max_loss) || 0),
          max_adverse_points: Math.max(
            totals.max_adverse_points,
            Number(report.max_adverse_points) || 0
          ),
          profit: totals.profit + (Number(report.profit) || 0),
          real_profit:
            totals.real_profit + (Number(report.real_profit) || 0),
        }),
        {
          closed_count: 0,
          total_lot: 0,
          margin_used: 0,
          max_loss: 0,
          max_adverse_points: 0,
          profit: 0,
          real_profit: 0,
        }
      ),
    [tableRows]
  );

  const chartData = useMemo(
    () =>
      [...tableRows].reverse().map((report, index) => ({
        sequence: index + 1,
        label: formatShortDate(report.received_at),
        balance: report.balance,
        profit: report.profit || 0,
        total_lot: report.total_lot,
        closed_count: report.closed_count,
      })),
    [tableRows]
  );

  const totalPages = Math.max(1, Math.ceil(tableRows.length / pageSize));
  const currentPage = Math.min(page, totalPages);
  const startIndex = (currentPage - 1) * pageSize;
  const pagedRows = tableRows.slice(startIndex, startIndex + pageSize);
  const pageNumbers = getPageNumbers(totalPages, currentPage);

  useEffect(() => {
    setPage((previous) =>
      Math.min(previous, Math.max(1, Math.ceil(tableRows.length / pageSize)))
    );
  }, [tableRows.length, pageSize]);

  const changePageSize = (event) => {
    setPageSize(Number(event.target.value));
    setPage(1);
  };

  return (
    <main className="page">
      <header className="hero">
        <div>
          <h1>Monitor Close All</h1>
          <p>
            Laporan otomatis dari EA MetaTrader 5 setiap semua posisi ditutup:
            jumlah transaksi, total lot, dan saldo terakhir.
          </p>
        </div>
        <div className="hero-actions">
          <button
            type="button"
            className="theme-btn"
            onClick={toggleTheme}
            aria-label={
              theme === 'dark'
                ? 'Ganti ke tema terang'
                : 'Ganti ke tema gelap'
            }
            title={theme === 'dark' ? 'Ganti ke tema terang' : 'Ganti ke tema gelap'}
          >
            {theme === 'dark' ? <SunIcon /> : <MoonIcon />}
            {theme === 'dark' ? 'Terang' : 'Gelap'}
          </button>
          <div className="live-badge">
            <span className={`live-dot ${error ? 'error' : ''}`} />
            {error
              ? 'Terputus'
              : lastUpdated
                ? `Update ${lastUpdated.toLocaleTimeString('id-ID')}`
                : 'Menghubungkan...'}
          </div>
          <button
            type="button"
            className="refresh-btn"
            onClick={() => loadReports()}
            disabled={loading}
          >
            {loading ? 'Memuat...' : 'Muat Ulang'}
          </button>
        </div>
      </header>

      {error ? <div className="error-banner">{error}</div> : null}

      <LiveInfo
        dataStartAt={
          summary.first_received_at ||
          reports[reports.length - 1]?.received_at
        }
      />

      <section className="cards">
        <article className="card">
          <div className="card-label">Total Laporan</div>
          <div className="card-value">{formatNumber(summary.total_reports, 0)}</div>
          <div className="card-sub">Kejadian close all tercatat</div>
        </article>
        <article className="card">
          <div className="card-label">Total Transaksi</div>
          <div className="card-value blue">{formatNumber(summary.total_closed, 0)}</div>
          <div className="card-sub">Posisi yang ditutup</div>
        </article>
        <article className="card">
          <div className="card-label">Total Lot Digunakan</div>
          <div className="card-value">{formatNumber(summary.total_lot, 2)}</div>
          <div className="card-sub">Akumulasi seluruh laporan</div>
        </article>
        <article className="card">
          <div className="card-label">Total Keuntungan</div>
          <div className={`card-value ${totalProfit >= 0 ? 'green' : 'red'}`}>
            {formatSignedInteger(totalProfit)}{' '}
            <span className="small muted">{latestCurrency}</span>
          </div>
          <div className="card-sub">Saldo terakhir &minus; modal awal (InpModal)</div>
        </article>
        <article className="card">
          <div className="card-label">Keuntungan Nyata</div>
          <div className={`card-value ${realProfit >= 0 ? 'green' : 'red'}`}>
            {formatSignedInteger(realProfit)}{' '}
            <span className="small muted">{latestCurrency}</span>
          </div>
          <div className="card-sub">
            Total Keuntungan &times; pengali{' '}
            {formatNumber(profitMultiplier, 4)}
          </div>
        </article>
        <article className="card">
          <div className="card-label">Saldo Terakhir</div>
          <div className="card-value green">
            {formatInteger(summary.last_balance)}{' '}
            <span className="small muted">{latestCurrency}</span>
          </div>
          <div className="card-sub">Setelah penutupan semua posisi</div>
        </article>
      </section>

      <section className="section">
        <div className="section-head">
          <h2>Grafik Riwayat</h2>
          <span>
            {chartData.length > 0
              ? `${chartData.length} laporan terakhir`
              : 'Belum ada data'}
          </span>
        </div>

        {chartData.length === 0 ? (
          <div className="empty">
            <strong>Belum ada laporan masuk</strong>
            Jalankan EA dan lakukan CLOSE ALL, data akan muncul otomatis di sini.
          </div>
        ) : (
          <div className="chart-grid">
            <div className="chart-box">
              <div className="chart-title">Saldo setelah close all &amp; keuntungan</div>
              <ResponsiveContainer width="100%" height={300}>
                <ComposedChart data={chartData} margin={{ top: 8, right: 18, left: 4, bottom: 4 }}>
                  <CartesianGrid stroke={chartGridColor} strokeDasharray="4 6" vertical={false} />
                  <XAxis
                    dataKey="label"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    minTickGap={28}
                    tickLine={false}
                  />
                  <YAxis
                    yAxisId="left"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    tickLine={false}
                    width={78}
                    tickFormatter={(value) => formatNumber(value, 0)}
                    domain={['auto', 'auto']}
                  />
                  <YAxis
                    yAxisId="right"
                    orientation="right"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    tickLine={false}
                    width={58}
                    tickFormatter={(value) => formatNumber(value, 0)}
                  />
                  <Tooltip content={<ChartTooltip />} />
                  <Legend
                    wrapperStyle={{ fontSize: 11, color: chartAxisColor }}
                    formatter={(value) => (
                      <span style={{ color: chartAxisColor }}>{value}</span>
                    )}
                  />
                  <Bar
                    yAxisId="right"
                    dataKey="profit"
                    name="Keuntungan"
                    maxBarSize={26}
                    radius={[4, 4, 0, 0]}
                  >
                    {chartData.map((entry, index) => (
                      <Cell
                        key={`profit-${index}`}
                        fill={entry.profit >= 0 ? '#22c55e' : '#ef4444'}
                      />
                    ))}
                  </Bar>
                  <Line
                    yAxisId="left"
                    type="monotone"
                    dataKey="balance"
                    name="Saldo"
                    stroke="#38bdf8"
                    strokeWidth={2.5}
                    dot={{ r: 3, fill: '#38bdf8' }}
                    activeDot={{ r: 5 }}
                  />
                </ComposedChart>
              </ResponsiveContainer>
            </div>

            <div className="chart-box">
              <div className="chart-title">Total lot dan jumlah transaksi</div>
              <ResponsiveContainer width="100%" height={300}>
                <ComposedChart data={chartData} margin={{ top: 8, right: 18, left: 4, bottom: 4 }}>
                  <CartesianGrid stroke={chartGridColor} strokeDasharray="4 6" vertical={false} />
                  <XAxis
                    dataKey="label"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    minTickGap={28}
                    tickLine={false}
                  />
                  <YAxis
                    yAxisId="left"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    tickLine={false}
                    width={58}
                    tickFormatter={(value) => formatNumber(value, 2)}
                  />
                  <YAxis
                    yAxisId="right"
                    orientation="right"
                    stroke={chartAxisColor}
                    tick={{ fontSize: 10 }}
                    tickLine={false}
                    width={40}
                    allowDecimals={false}
                  />
                  <Tooltip content={<ChartTooltip />} />
                  <Legend
                    wrapperStyle={{ fontSize: 11, color: chartAxisColor }}
                    formatter={(value) => (
                      <span style={{ color: chartAxisColor }}>{value}</span>
                    )}
                  />
                  <Bar
                    yAxisId="left"
                    dataKey="total_lot"
                    name="Total Lot"
                    fill="#3b82f6"
                    radius={[4, 4, 0, 0]}
                    maxBarSize={34}
                  />
                  <Line
                    yAxisId="right"
                    type="monotone"
                    dataKey="closed_count"
                    name="Jumlah Transaksi"
                    stroke="#f59e0b"
                    strokeWidth={2}
                    dot={{ r: 2.5, fill: '#f59e0b' }}
                  />
                </ComposedChart>
              </ResponsiveContainer>
            </div>
          </div>
        )}
      </section>

      <section className="section">
        <div className="section-head">
          <h2>Tabel Laporan Close All</h2>
          <div className="section-actions">
            <span>Data terbaru ditampilkan di paling atas</span>
            <button type="button" className="danger-btn" onClick={openReset}>
              Hapus Semua Data
            </button>
          </div>
        </div>

        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>No</th>
                <th>Waktu Diterima</th>
                <th>Akun</th>
                <th>Simbol</th>
                <th className="num">Jumlah Trx</th>
                <th className="num">Total Lot</th>
                <th className="num">Margin Digunakan</th>
                <th className="num">Kerugian Terbesar</th>
                <th className="num">Jarak Lawan Terbesar</th>
                <th className="num">Saldo</th>
                <th className="num">Keuntungan</th>
                <th className="num">Keuntungan Real</th>
              </tr>
            </thead>
            <tbody>
              {reports.length === 0 ? (
                <tr>
                  <td colSpan={12}>
                    <div className="empty">
                      <strong>Belum ada data</strong>
                      Laporan akan tersimpan otomatis saat EA mengirim data
                      setelah proses close all.
                    </div>
                  </td>
                </tr>
              ) : (
                pagedRows.map((report, index) => (
                  <tr key={report.id}>
                    <td className="muted">
                      {tableRows.length - (startIndex + index)}
                    </td>
                    <td>{formatDateTime(report.received_at)}</td>
                    <td>
                      <div className="strong">{report.account ?? '-'}</div>
                      <div className="small muted">
                        {report.account_name || report.server || '-'}
                      </div>
                    </td>
                    <td>
                      <span className="pill">{report.symbol || '-'}</span>
                    </td>
                    <td className="num strong">{formatNumber(report.closed_count, 0)}</td>
                    <td className="num">{formatNumber(report.total_lot, 2)}</td>
                    <td className="num">
                      {report.margin_used === null ||
                      report.margin_used === undefined
                        ? '-'
                        : formatNumber(report.margin_used, 2)}{' '}
                      <span className="small muted">{report.currency || ''}</span>
                    </td>
                    <td
                      className={`num strong ${
                        Number(report.max_loss) > 0 ? 'neg' : 'muted'
                      }`}
                    >
                      {report.max_loss === null ||
                      report.max_loss === undefined
                        ? '-'
                        : Number(report.max_loss) > 0
                          ? `-${formatInteger(report.max_loss)}`
                          : formatInteger(report.max_loss)}
                    </td>
                    <td className="num">
                      {report.max_adverse_points === null ||
                      report.max_adverse_points === undefined
                        ? '-'
                        : `${formatNumber(report.max_adverse_points, 0)} poin`}
                    </td>
                    <td className="num strong pos">
                      {formatInteger(report.balance)}{' '}
                      <span className="small muted">{report.currency || ''}</span>
                    </td>
                    <td className={`num strong ${profitClass(report.profit)}`}>
                      {formatSignedInteger(report.profit)}
                    </td>
                    <td className={`num strong ${profitClass(report.real_profit)}`}>
                      {formatSignedInteger(report.real_profit)}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
            {tableRows.length > 0 ? (
              <tfoot>
                <tr className="total-row">
                  <td colSpan={4} className="total-label">
                    Total Semua Transaksi
                  </td>
                  <td className="num strong">
                    {formatNumber(tableTotals.closed_count, 0)}
                  </td>
                  <td className="num strong">
                    {formatNumber(tableTotals.total_lot, 2)}
                  </td>
                  <td className="num strong">
                    {formatNumber(tableTotals.margin_used, 2)}
                  </td>
                  <td
                    className={`num strong ${
                      tableTotals.max_loss > 0 ? 'neg' : 'muted'
                    }`}
                  >
                    {tableTotals.max_loss > 0
                      ? `-${formatInteger(tableTotals.max_loss)}`
                      : formatInteger(tableTotals.max_loss)}
                  </td>
                  <td className="num strong">
                    {`${formatNumber(tableTotals.max_adverse_points, 0)} poin`}
                  </td>
                  <td className="num muted">-</td>
                  <td className={`num strong ${profitClass(tableTotals.profit)}`}>
                    {formatSignedInteger(tableTotals.profit)}
                  </td>
                  <td className={`num strong ${profitClass(tableTotals.real_profit)}`}>
                    {formatSignedInteger(tableTotals.real_profit)}
                  </td>
                </tr>
              </tfoot>
            ) : null}
          </table>
        </div>

        {tableRows.length > 0 ? (
          <div className="pagination">
            <div className="pagination-info">
              Menampilkan {startIndex + 1}&ndash;
              {Math.min(startIndex + pageSize, tableRows.length)} dari{' '}
              {tableRows.length} laporan
            </div>
            <div className="pagination-controls">
              <label className="page-size">
                Baris per halaman
                <select value={pageSize} onChange={changePageSize}>
                  {[10, 25, 50, 100].map((size) => (
                    <option key={size} value={size}>
                      {size}
                    </option>
                  ))}
                </select>
              </label>
              <button
                type="button"
                className="page-btn"
                onClick={() => setPage(currentPage - 1)}
                disabled={currentPage <= 1}
                aria-label="Halaman sebelumnya"
              >
                &lsaquo;
              </button>
              {pageNumbers.map((pageNumber) => (
                <button
                  key={pageNumber}
                  type="button"
                  className={`page-btn ${pageNumber === currentPage ? 'active' : ''}`}
                  onClick={() => setPage(pageNumber)}
                >
                  {pageNumber}
                </button>
              ))}
              <button
                type="button"
                className="page-btn"
                onClick={() => setPage(currentPage + 1)}
                disabled={currentPage >= totalPages}
                aria-label="Halaman berikutnya"
              >
                &rsaquo;
              </button>
            </div>
          </div>
        ) : null}

        <div className="api-note">
          Endpoint EA: <code>POST /api/reports</code> dengan header{' '}
          <code>Content-Type: application/json</code>. Bila variabel{' '}
          <code>API_KEY</code> diisi, sertakan header <code>X-API-Key</code>.
          Database SQLite tersimpan di <code>data/reports.db</code>.
        </div>
      </section>

      <section className="section">
        <div className="section-head">
          <h2>Informasi Input</h2>
          <span>
            {latestInputs
              ? `Semua input EA dari laporan terbaru (${formatDateTime(
                  reports[0]?.received_at
                )})`
              : 'Semua input EA akan tampil setelah laporan pertama diterima'}
          </span>
        </div>

        <div className="input-meta">
          <span>
            Akun: <strong>{reports[0]?.account ?? '-'}</strong>
          </span>
          <span>
            Simbol: <strong>{reports[0]?.symbol ?? '-'}</strong>
          </span>
          <span>
            Server: <strong>{reports[0]?.server ?? '-'}</strong>
          </span>
          <span className="muted">InpWebsiteKey disamarkan.</span>
        </div>

        <div className="table-wrap">
          <table className="input-table">
            <thead>
              <tr>
                <th>Input</th>
                <th>Nilai</th>
                <th>Keterangan</th>
              </tr>
            </thead>
            <tbody>
              {EA_INPUTS.map(({ key, label }) => {
                const value = getInputValue(latestInputs, key);
                const isOn = value === 'ON';
                const isOff = value === 'OFF';
                return (
                  <tr key={key}>
                    <td>
                      <code className="input-name">{key}</code>
                    </td>
                    <td
                      className={`input-value ${
                        isOn ? 'pos' : isOff ? 'muted' : ''
                      }`}
                    >
                      {value}
                    </td>
                    <td className="muted input-desc">{label}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>

        {!latestInputs ? (
          <div className="api-note">
            Laporan lama belum menyertakan data input. Nilai akan muncul otomatis
            setelah EA versi terbaru mengirim laporan berikutnya.
          </div>
        ) : null}
      </section>

      {resetOpen ? (
        <div
          className="modal-overlay"
          role="presentation"
          onMouseDown={(event) => {
            if (event.target === event.currentTarget) closeReset();
          }}
        >
          <div
            className="modal"
            role="dialog"
            aria-modal="true"
            aria-labelledby="reset-title"
          >
            <h2 id="reset-title">Hapus semua data?</h2>
            <p>
              Seluruh laporan close all akan dihapus permanen dari database.
              Tindakan ini tidak dapat dibatalkan.
            </p>

            <label className="modal-field">
              <span>
                Ketik <strong>HAPUS</strong> untuk melanjutkan
              </span>
              <input
                type="text"
                value={resetText}
                onChange={(event) => setResetText(event.target.value)}
                placeholder="HAPUS"
                autoFocus
                disabled={resetting}
              />
            </label>

            <label className="modal-field">
              <span>
                Kunci reset (API_KEY) &mdash; kosongkan jika tidak diatur
              </span>
              <input
                type="password"
                value={resetKey}
                onChange={(event) => setResetKey(event.target.value)}
                placeholder="Kunci reset"
                disabled={resetting}
              />
            </label>

            {resetError ? <div className="modal-error">{resetError}</div> : null}

            <div className="modal-actions">
              <button
                type="button"
                className="refresh-btn"
                onClick={closeReset}
                disabled={resetting}
              >
                Batal
              </button>
              <button
                type="button"
                className="danger-btn"
                onClick={confirmReset}
                disabled={
                  resetting || resetText.trim().toUpperCase() !== 'HAPUS'
                }
              >
                {resetting ? 'Menghapus...' : 'Hapus Semua Data'}
              </button>
            </div>
          </div>
        </div>
      ) : null}
    </main>
  );
}
