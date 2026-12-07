import json
import os
import re
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

COMMON_FILES = os.path.join(
    os.environ.get("APPDATA", ""),
    "MetaQuotes",
    "Terminal",
    "Common",
    "Files",
)
STATE_FILE = os.path.join(COMMON_FILES, "monitor_web_state.json")
CMD_FILE = os.path.join(COMMON_FILES, "monitor_web_cmd.txt")
PORT = 8080

ALLOWED_CMD = re.compile(
    r"^(BUY:[0-9]|SELL:[0-9]|TP:[0-9]|CLOSE_ALL|CLOSE_BUY|CLOSE_SELL|CLOSE_PROFIT|TOGGLE_AUTO|TOGGLE_SOUND|TOGGLE_BLINK)$"
)

HTML_PAGE = """<!DOCTYPE html>
<html lang="id">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Account Monitor Web</title>
<style>
  :root {
    --bg: #141622;
    --panel: #1b1e2e;
    --card: #23273b;
    --border: #343952;
    --text: #e6e9f2;
    --muted: #9aa3b8;
    --gold: #f5c542;
    --lime: #22e56b;
    --red: #ff4d4f;
    --blue: #3b9eff;
    --tomato: #ff7052;
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body {
    background: var(--bg);
    color: var(--text);
    font-family: 'Consolas', 'Courier New', monospace;
    padding: 14px;
  }
  .topbar {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: center;
    gap: 10px;
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 10px 16px;
    margin-bottom: 12px;
  }
  .title { color: var(--gold); font-size: 18px; font-weight: bold; }
  .badge {
    display: inline-block;
    padding: 4px 10px;
    border-radius: 999px;
    font-size: 12px;
    font-weight: bold;
    background: #2b3148;
    color: var(--muted);
  }
  .badge.live { background: rgba(34, 229, 107, 0.16); color: var(--lime); border: 1px solid rgba(34, 229, 107, 0.4); }
  .badge.mode { background: rgba(59, 158, 255, 0.16); color: var(--blue); border: 1px solid rgba(59, 158, 255, 0.4); }

  .layout {
    display: grid;
    grid-template-columns: 1.25fr 1.1fr;
    gap: 12px;
  }
  @media (max-width: 1100px) { .layout { grid-template-columns: 1fr; } }

  .left-top {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 12px;
    margin-bottom: 12px;
  }
  @media (max-width: 720px) { .left-top { grid-template-columns: 1fr; } }

  .col { display: flex; flex-direction: column; gap: 12px; }
  .card {
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 12px 14px;
  }
  .card h2 {
    color: var(--gold);
    font-size: 13.5px;
    margin-bottom: 8px;
    letter-spacing: 0.4px;
  }
  .kv {
    display: flex;
    justify-content: space-between;
    padding: 4px 0;
    border-bottom: 1px dashed rgba(255,255,255,0.06);
    font-size: 13.5px;
  }
  .kv:last-child { border-bottom: none; }
  .kv .k { color: var(--muted); }
  .kv.buy .k, .kv.buy .v { color: var(--blue); }
  .kv.sell .k, .kv.sell .v { color: var(--tomato); }
  .pos { color: var(--lime) !important; }
  .neg { color: var(--red) !important; }
  .neu { color: var(--text); }

  /* Buttons */
  .btn-stack { display: flex; flex-direction: column; gap: 6px; margin-top: 10px; }
  .btn-row { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; }
  .mart-grid { display: flex; flex-direction: column; gap: 5px; }
  .mart-row { display: grid; grid-template-columns: 1fr 1fr 1.15fr; gap: 6px; }
  button.btn {
    border: none;
    border-radius: 5px;
    color: #fff;
    font-family: inherit;
    font-size: 12px;
    font-weight: bold;
    padding: 7px 6px;
    cursor: pointer;
    transition: filter 0.12s, transform 0.06s;
  }
  button.btn:hover { filter: brightness(1.15); }
  button.btn:active { transform: scale(0.97); }
  .b-fire { background: #b22222; }
  .b-buy { background: #2c63d6; }
  .b-sell { background: #c9203f; }
  .b-green { background: #228b22; }
  .b-sea { background: #2e8b57; }
  .b-gray { background: #5a6070; }
  .b-orange { background: #d97706; }

  /* Signal Box */
  .sig-box {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 12px 14px;
  }
  .sig-line { font-size: 13px; margin-bottom: 5px; }
  .sig-main {
    margin-top: 10px;
    font-family: 'Arial Black', Impact, sans-serif;
    font-size: 36px;
    letter-spacing: 1px;
    text-align: center;
    padding: 10px 8px;
    border-radius: 6px;
    background: rgba(0,0,0,0.22);
  }
  .tone-strong_buy { color: var(--lime); }
  .tone-strong_sell { color: var(--red); }
  .tone-buy { color: var(--blue); }
  .tone-sell { color: var(--tomato); }
  .tone-neutral { color: var(--gold); }

  table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
  th {
    text-align: left;
    color: var(--muted);
    border-bottom: 1px solid var(--border);
    padding: 6px 4px;
    font-weight: normal;
  }
  td { padding: 5px 4px; border-bottom: 1px solid rgba(255,255,255,0.04); }
  th.num, td.num { text-align: right; }
  .summary {
    margin-top: 8px;
    font-size: 13px;
    color: var(--muted);
    padding-top: 8px;
    border-top: 1px solid var(--border);
  }
  .empty { color: var(--muted); text-align: center; padding: 12px 0; }

  #toast {
    position: fixed;
    bottom: 18px;
    right: 18px;
    background: #23273b;
    border: 1px solid var(--gold);
    color: var(--gold);
    padding: 8px 14px;
    border-radius: 6px;
    font-size: 13px;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.2s;
  }
  #toast.show { opacity: 1; }

  .charts-grid {
    display: grid;
    grid-template-columns: repeat(3, 1fr);
    gap: 12px;
    margin-bottom: 12px;
  }
  @media (max-width: 1150px) { .charts-grid { grid-template-columns: 1fr; } }
  .chart-card {
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 10px 12px;
  }
  .chart-hdr {
    display: flex;
    justify-content: space-between;
    align-items: center;
    margin-bottom: 6px;
    flex-wrap: wrap;
    gap: 6px;
  }
  .chart-hdr h2 { color: var(--gold); font-size: 13px; margin: 0; }
  .chart-wrap {
    background: #ffffff;
    border-radius: 6px;
    overflow: hidden;
    border: 1px solid #cbd5e1;
  }
  canvas.mt5-canvas { display: block; width: 100%; }
</style>
</head>
<body>
  <div class="topbar">
    <div class="title">== ACCOUNT MONITOR == <span id="symInfo" style="color:#9aa3b8;font-size:13px;"></span></div>
    <div style="display:flex;gap:8px;align-items:center;">
      <span class="badge mode">INTERAKTIF</span>
      <span id="statusBadge" class="badge">Menunggu data...</span>
      <span id="updatedAt" style="font-size:12px;color:#9aa3b8;">-</span>
    </div>
  </div>

  <div class="charts-grid">
    <div class="chart-card">
      <div class="chart-hdr">
        <h2 id="titleC0">GRAFIK 1</h2>
        <div id="bidC0" style="font-size:12px;color:#e6e9f2;">Bid: -</div>
      </div>
      <div class="chart-wrap">
        <canvas id="chartCandle0" class="mt5-canvas" height="250"></canvas>
        <canvas id="chartWPR0" class="mt5-canvas" height="85" style="border-top:1px solid #cbd5e1;"></canvas>
      </div>
    </div>
    <div class="chart-card">
      <div class="chart-hdr">
        <h2 id="titleC1">GRAFIK 2</h2>
        <div id="bidC1" style="font-size:12px;color:#e6e9f2;">Bid: -</div>
      </div>
      <div class="chart-wrap">
        <canvas id="chartCandle1" class="mt5-canvas" height="250"></canvas>
        <canvas id="chartWPR1" class="mt5-canvas" height="85" style="border-top:1px solid #cbd5e1;"></canvas>
      </div>
    </div>
    <div class="chart-card">
      <div class="chart-hdr">
        <h2 id="titleC2">GRAFIK 3</h2>
        <div id="bidC2" style="font-size:12px;color:#e6e9f2;">Bid: -</div>
      </div>
      <div class="chart-wrap">
        <canvas id="chartCandle2" class="mt5-canvas" height="250"></canvas>
        <canvas id="chartWPR2" class="mt5-canvas" height="85" style="border-top:1px solid #cbd5e1;"></canvas>
      </div>
    </div>
  </div>

  <div class="layout">
    <div>
      <div class="left-top">
        <div class="card">
          <h2>== INFORMASI AKUN ==</h2>
          <div class="kv"><span class="k">Saldo</span><span class="v" id="balance">-</span></div>
          <div class="kv"><span class="k">Ekuiti</span><span class="v" id="equity">-</span></div>
          <div class="kv"><span class="k">Total P/L</span><span class="v" id="totalPL">-</span></div>
          <div class="kv buy"><span class="k">Lot Buy</span><span class="v" id="buyLot">-</span></div>
          <div class="kv buy"><span class="k">P/L Buy</span><span class="v" id="buyPL">-</span></div>
          <div class="kv sell"><span class="k">Lot Sell</span><span class="v" id="sellLot">-</span></div>
          <div class="kv sell"><span class="k">P/L Sell</span><span class="v" id="sellPL">-</span></div>

          <div class="btn-stack">
            <button class="btn b-fire" onclick="sendCmd('CLOSE_ALL')">CLOSE ALL</button>
            <div class="btn-row">
              <button class="btn b-buy" onclick="sendCmd('CLOSE_BUY')">CLOSE BUY</button>
              <button class="btn b-sell" onclick="sendCmd('CLOSE_SELL')">CLOSE SELL</button>
            </div>
            <div class="btn-row">
              <button id="btnSound" class="btn b-sea" onclick="sendCmd('TOGGLE_SOUND')">BUNYI: ON</button>
              <button id="btnBlink" class="btn b-sea" onclick="sendCmd('TOGGLE_BLINK')">KEDIP: ON</button>
            </div>
            <button id="btnAuto" class="btn b-gray" onclick="sendCmd('TOGGLE_AUTO')">AUTO CLOSE: OFF</button>
            <button class="btn b-green" onclick="sendCmd('CLOSE_PROFIT')">CLOSE PROFIT</button>
          </div>
        </div>

        <div class="card">
          <h2>== ORDER MARTINGALE &amp; TP ==</h2>
          <div class="mart-grid" id="martGrid"></div>
        </div>
      </div>

      <div class="card">
        <h2>== ANALISA BOLLINGER BANDS &amp; WILLIAMS %R ==</h2>
        <div class="sig-box">
          <div class="sig-line" id="sigBB">BB  : Menunggu data...</div>
          <div class="sig-line" id="sigWPR">WPR : Menunggu data...</div>
          <div class="sig-main tone-neutral" id="sigMain">WAIT / NETRAL</div>
        </div>
      </div>
    </div>

    <div class="col">
      <div class="card">
        <h2>== TRANSAKSI BERJALAN ==</h2>
        <table>
          <thead>
            <tr><th>No</th><th>Waktu</th><th>Simbol</th><th>Tipe</th><th class="num">Lot</th><th class="num">P/L</th></tr>
          </thead>
          <tbody id="openBody"><tr><td colspan="6" class="empty">Menunggu data...</td></tr></tbody>
        </table>
        <div class="summary" id="openTotal">-</div>
      </div>

      <div class="card">
        <h2>== 10 TRANSAKSI TERAKHIR ==</h2>
        <table>
          <thead>
            <tr><th>No</th><th>Waktu</th><th>Simbol</th><th>Tipe</th><th class="num">Lot</th><th class="num">P/L</th></tr>
          </thead>
          <tbody id="histBody"><tr><td colspan="6" class="empty">Menunggu data...</td></tr></tbody>
        </table>
        <div class="summary" id="histTotal">-</div>
      </div>
    </div>
  </div>

  <div id="toast"></div>

<script>
let toastTimer = null;
function showToast(msg) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove('show'), 1800);
}

async function sendCmd(cmd, label) {
  const aksi = label || cmd;
  if (!confirm(`Yakin ingin menjalankan perintah:\n\n${aksi} ?`)) return;
  try {
    const res = await fetch('/api/cmd', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ cmd })
    });
    const d = await res.json();
    if (d.ok) {
      showToast('Perintah dikirim: ' + aksi);
      setTimeout(refresh, 400);
    } else {
      showToast('Gagal: ' + (d.error || 'unknown'));
    }
  } catch (e) {
    showToast('Gagal mengirim perintah');
  }
}

function fmt(n) {
  return Number(n || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}
function fmtInt(n) {
  return Math.round(Number(n || 0)).toLocaleString('en-US');
}
function plClass(v) { return v > 0 ? 'pos' : (v < 0 ? 'neg' : 'neu'); }
function plText(v) { return (v > 0 ? '+' : '') + fmt(v); }

function renderMartingale(lots, tps, targetIdx) {
  const g = document.getElementById('martGrid');
  if (!lots || !tps) return;
  let html = '';
  for (let i = 0; i < lots.length; i++) {
    const lt = Number(lots[i]).toFixed(2);
    const tpCls = (i === targetIdx) ? 'b-orange' : 'b-gray';
    html += `
      <div class="mart-row">
        <button class="btn b-buy" onclick="sendCmd('BUY:${i}', 'BUY ${lt}')">BUY ${lt}</button>
        <button class="btn b-sell" onclick="sendCmd('SELL:${i}', 'SELL ${lt}')">SELL ${lt}</button>
        <button class="btn ${tpCls}" onclick="sendCmd('TP:${i}', 'Set Target TP ${fmtInt(tps[i])}')">TP ${fmtInt(tps[i])}</button>
      </div>`;
  }
  g.innerHTML = html;
}

function renderRows(tbodyId, rows, emptyMsg) {
  const tb = document.getElementById(tbodyId);
  if (!rows || rows.length === 0) {
    tb.innerHTML = `<tr><td colspan="6" class="empty">${emptyMsg}</td></tr>`;
    return;
  }
  tb.innerHTML = rows.map(r => `
    <tr class="${plClass(r.pl)}">
      <td>${r.no}</td>
      <td>${r.time}</td>
      <td>${r.symbol}</td>
      <td>${r.type}</td>
      <td class="num">${Number(r.lot).toFixed(2)}</td>
      <td class="num">${plText(r.pl)}</td>
    </tr>
  `).join('');
}

function drawSingleChart(idx, chartObj, d) {
  const candles = (chartObj && chartObj.candles) ? chartObj.candles : [];
  const tfLabel = (chartObj && chartObj.tf) ? chartObj.tf : '-';
  const digits = d.digits != null ? d.digits : 2;
  const bid = Number(d.bid || 0);
  const sym = d.symbol || '';
  const openPos = (d.open_positions || []).filter(p => p.symbol === sym);

  document.getElementById('titleC' + idx).textContent = `GRAFIK ${idx + 1} (${sym} ${tfLabel})`;
  document.getElementById('bidC' + idx).textContent = bid ? `Bid: ${bid.toFixed(digits)}` : 'Bid: -';

  const c1 = document.getElementById('chartCandle' + idx);
  const c2 = document.getElementById('chartWPR' + idx);
  const w = c1.parentElement.clientWidth;
  if (w <= 0) return;
  if (c1.width !== w) c1.width = w;
  if (c2.width !== w) c2.width = w;

  const ctx = c1.getContext('2d');
  const H = c1.height;
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, w, H);

  if (candles.length < 2) {
    ctx.fillStyle = '#64748b';
    ctx.font = '14px Consolas';
    ctx.fillText('Menunggu data grafik dari EA MT5...', 16, 40);
    return;
  }

  const padL = 8, padR = 78, padT = 14, padB = 22;
  const plotW = w - padL - padR;
  const plotH = H - padT - padB;

  let minP = Infinity, maxP = -Infinity;
  for (const c of candles) {
    // [time, o, h, l, c, up, mid, low, wpr]
    minP = Math.min(minP, c[3], c[7]);
    maxP = Math.max(maxP, c[2], c[5]);
  }
  for (const p of openPos) {
    if (p.price) { minP = Math.min(minP, p.price); maxP = Math.max(maxP, p.price); }
  }
  if (bid) { minP = Math.min(minP, bid); maxP = Math.max(maxP, bid); }
  const range = (maxP - minP) || 1;
  minP -= range * 0.05;
  maxP += range * 0.05;
  const yOf = p => padT + ((maxP - p) / (maxP - minP)) * plotH;
  const step = plotW / candles.length;
  const xOf = i => padL + i * step + step * 0.5;

  // Grid horizontal & label harga
  ctx.strokeStyle = '#e2e8f0';
  ctx.lineWidth = 1;
  ctx.fillStyle = '#334155';
  ctx.font = '11px Consolas';
  for (let g = 0; g <= 5; g++) {
    const val = minP + (maxP - minP) * (g / 5);
    const y = yOf(val);
    ctx.beginPath(); ctx.moveTo(padL, y); ctx.lineTo(w - padR, y); ctx.stroke();
    ctx.fillText(val.toFixed(digits), w - padR + 5, y + 4);
  }

  // Bollinger Bands lines (Upper, Mid, Lower)
  const drawLine = (idx, color, dash) => {
    ctx.save();
    ctx.strokeStyle = color;
    ctx.lineWidth = 1.3;
    if (dash) ctx.setLineDash(dash);
    ctx.beginPath();
    candles.forEach((c, i) => {
      const x = xOf(i), y = yOf(c[idx]);
      if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
    });
    ctx.stroke();
    ctx.restore();
  };
  drawLine(5, '#0ea5e9', null);      // Upper
  drawLine(6, '#64748b', [4, 3]);    // Mid
  drawLine(7, '#0ea5e9', null);      // Lower

  // Candlesticks (hijau & merah)
  const cw = Math.max(2, Math.floor(step * 0.65));
  candles.forEach((c, i) => {
    const x = xOf(i);
    const o = c[1], h = c[2], l = c[3], cl = c[4];
    const bull = cl >= o;
    const clr = bull ? '#008000' : '#dc2626';
    ctx.strokeStyle = clr;
    ctx.fillStyle = clr;
    ctx.lineWidth = 1;
    // Wick
    ctx.beginPath();
    ctx.moveTo(x, yOf(h));
    ctx.lineTo(x, yOf(l));
    ctx.stroke();
    // Body
    const y1 = yOf(Math.max(o, cl));
    const y2 = yOf(Math.min(o, cl));
    ctx.fillRect(x - cw / 2, y1, cw, Math.max(1.5, y2 - y1));
  });

  // Garis posisi transaksi berjalan (BUY biru, SELL merah)
  openPos.forEach(p => {
    if (!p.price) return;
    const y = yOf(p.price);
    const clr = p.type === 'BUY' ? '#2563eb' : '#dc2626';
    ctx.save();
    ctx.strokeStyle = clr;
    ctx.lineWidth = 1.4;
    ctx.setLineDash([6, 4]);
    ctx.beginPath(); ctx.moveTo(padL, y); ctx.lineTo(w - padR, y); ctx.stroke();
    ctx.restore();
    // Label posisi
    const lbl = `${p.type} ${Number(p.lot).toFixed(2)} (${p.pl >= 0 ? '+' : ''}${fmt(p.pl)})`;
    ctx.font = 'bold 11px Consolas';
    const tw = ctx.measureText(lbl).width + 8;
    ctx.fillStyle = clr;
    ctx.fillRect(padL + 4, y - 14, tw, 15);
    ctx.fillStyle = '#ffffff';
    ctx.fillText(lbl, padL + 8, y - 3);
  });

  // Garis Bid saat ini
  if (bid) {
    const yb = yOf(bid);
    ctx.save();
    ctx.strokeStyle = '#0f172a';
    ctx.lineWidth = 1;
    ctx.setLineDash([2, 2]);
    ctx.beginPath(); ctx.moveTo(padL, yb); ctx.lineTo(w - padR, yb); ctx.stroke();
    ctx.restore();
    ctx.fillStyle = '#0f172a';
    ctx.fillRect(w - padR + 2, yb - 8, padR - 4, 16);
    ctx.fillStyle = '#ffffff';
    ctx.font = 'bold 11px Consolas';
    ctx.fillText(bid.toFixed(digits), w - padR + 5, yb + 4);
  }

  // Label waktu sumbu X
  ctx.fillStyle = '#475569';
  ctx.font = '10px Consolas';
  const labelEvery = Math.max(1, Math.floor(candles.length / 8));
  for (let i = 0; i < candles.length; i += labelEvery) {
    ctx.fillText(candles[i][0], xOf(i) - 14, H - 6);
  }

  // Sub-grafik Williams %R
  const ctx2 = c2.getContext('2d');
  const H2 = c2.height;
  ctx2.fillStyle = '#ffffff';
  ctx2.fillRect(0, 0, w, H2);
  const pT2 = 12, pB2 = 12, pH2 = H2 - pT2 - pB2;
  const yWpr = v => pT2 + ((0 - v) / 100) * pH2;

  // Level -20 & -80
  [[-20, '#ef4444'], [-80, '#16a34a']].forEach(([lv, clr]) => {
    const y = yWpr(lv);
    ctx2.save();
    ctx2.strokeStyle = clr;
    ctx2.setLineDash([4, 3]);
    ctx2.beginPath(); ctx2.moveTo(padL, y); ctx2.lineTo(w - padR, y); ctx2.stroke();
    ctx2.restore();
    ctx2.fillStyle = clr;
    ctx2.font = '10px Consolas';
    ctx2.fillText(String(lv), w - padR + 5, y + 3);
  });

  // Garis WPR
  ctx2.strokeStyle = '#1d4ed8';
  ctx2.lineWidth = 1.5;
  ctx2.beginPath();
  candles.forEach((c, i) => {
    const x = xOf(i), y = yWpr(c[8]);
    if (i === 0) ctx2.moveTo(x, y); else ctx2.lineTo(x, y);
  });
  ctx2.stroke();

  const lastWpr = candles[candles.length - 1][8];
  ctx2.fillStyle = '#1e293b';
  ctx2.font = 'bold 11px Consolas';
  ctx2.fillText(`Williams %R: ${Number(lastWpr).toFixed(2)}`, padL + 6, 12);
}

function drawCharts(d) {
  const charts = d.charts || [];
  for (let i = 0; i < 3; i++) {
    drawSingleChart(i, charts[i] || { tf: '-', candles: [] }, d);
  }
}

async function refresh() {
  try {
    const res = await fetch('/api/state', { cache: 'no-store' });
    const d = await res.json();
    const badge = document.getElementById('statusBadge');
    if (d.error) {
      badge.className = 'badge';
      badge.textContent = 'Menunggu EA MT5...';
      return;
    }
    badge.className = 'badge live';
    badge.textContent = 'LIVE';
    document.getElementById('updatedAt').textContent = d.updated || '-';
    const tf = (d.timeframe || '').replace('PERIOD_', '');
    document.getElementById('symInfo').textContent = d.symbol ? `(${d.symbol} ${tf})` : '';
    drawCharts(d);

    const cur = d.currency || '';
    document.getElementById('balance').textContent = `${fmt(d.balance)} ${cur}`;
    document.getElementById('equity').textContent = `${fmt(d.equity)} ${cur}`;

    const tpl = document.getElementById('totalPL');
    tpl.textContent = `${fmt(d.total_pl)} (${d.pos_count} posisi)`;
    tpl.className = 'v ' + plClass(d.total_pl);

    document.getElementById('buyLot').textContent = fmt(d.buy_lot);
    const bpl = document.getElementById('buyPL');
    bpl.textContent = fmt(d.buy_pl);
    bpl.className = 'v ' + plClass(d.buy_pl);

    document.getElementById('sellLot').textContent = fmt(d.sell_lot);
    const spl = document.getElementById('sellPL');
    spl.textContent = fmt(d.sell_pl);
    spl.className = 'v ' + plClass(d.sell_pl);

    const bSound = document.getElementById('btnSound');
    bSound.textContent = d.sound_on ? 'BUNYI: ON' : 'BUNYI: OFF';
    bSound.className = 'btn ' + (d.sound_on ? 'b-sea' : 'b-gray');

    const bBlink = document.getElementById('btnBlink');
    bBlink.textContent = d.blink_on ? 'KEDIP: ON' : 'KEDIP: OFF';
    bBlink.className = 'btn ' + (d.blink_on ? 'b-sea' : 'b-gray');

    const bAuto = document.getElementById('btnAuto');
    bAuto.textContent = (d.auto_close ? 'AUTO CLOSE: ON @ ' : 'AUTO CLOSE: OFF @ ') + fmt(d.target);
    bAuto.className = 'btn ' + (d.auto_close ? 'b-orange' : 'b-gray');

    renderMartingale(d.lot_levels, d.tp_levels, d.target_idx);

    const a = d.analysis || {};
    const bbEl = document.getElementById('sigBB');
    bbEl.textContent = `BB(${a.bb_period},${a.bb_dev}) : ${a.bb_text}  |  L:${a.bb_low}  U:${a.bb_up}`;
    bbEl.className = 'sig-line ' + (a.bb_tone === 'buy' ? 'pos' : (a.bb_tone === 'sell' ? 'neg' : ''));

    const wprEl = document.getElementById('sigWPR');
    wprEl.textContent = `WPR(${a.wpr_period})   : ${a.wpr_text}  |  Nilai: ${Number(a.wpr_val || 0).toFixed(2)}`;
    wprEl.className = 'sig-line ' + (a.wpr_tone === 'buy' ? 'pos' : (a.wpr_tone === 'sell' ? 'neg' : ''));

    const mainEl = document.getElementById('sigMain');
    mainEl.textContent = a.signal || 'WAIT / NETRAL';
    mainEl.className = 'sig-main tone-' + (a.signal_tone || 'neutral');

    renderRows('openBody', d.open_positions, 'Tidak ada transaksi berjalan');
    const ot = document.getElementById('openTotal');
    ot.textContent = `Total (${d.open_total_count} pos) : ${plText(d.open_total_pl)}  |  Lot: ${Number(d.open_total_lot || 0).toFixed(2)}`;
    ot.className = 'summary ' + (d.open_total_count > 0 ? plClass(d.open_total_pl) : '');

    renderRows('histBody', d.history, 'Belum ada riwayat transaksi');
    const ht = document.getElementById('histTotal');
    ht.textContent = `Total (${d.hist_count} trx) : ${plText(d.hist_pl)}  |  Win: ${d.hist_wins}  Loss: ${d.hist_losses}`;
    ht.className = 'summary ' + (d.hist_count > 0 ? plClass(d.hist_pl) : '');
  } catch (e) {
    const badge = document.getElementById('statusBadge');
    badge.className = 'badge';
    badge.textContent = 'Terputus';
  }
}

refresh();
setInterval(refresh, 1000);
</script>
</body>
</html>
"""


class MonitorHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/" or self.path.startswith("/?"):
            body = HTML_PAGE.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path.startswith("/api/state"):
            if os.path.exists(STATE_FILE):
                try:
                    with open(STATE_FILE, "r", encoding="utf-8", errors="replace") as f:
                        raw = f.read()
                    json.loads(raw)
                    body = raw.encode("utf-8")
                except Exception:
                    body = b'{"error":"reading"}'
            else:
                body = b'{"error":"no_data"}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        if self.path == "/api/cmd":
            length = int(self.headers.get("Content-Length", 0))
            raw = self.rfile.read(length).decode("utf-8", errors="replace")
            try:
                data = json.loads(raw)
                cmd = str(data.get("cmd", "")).strip()
                if not ALLOWED_CMD.match(cmd):
                    body = b'{"ok":false,"error":"invalid_cmd"}'
                else:
                    os.makedirs(COMMON_FILES, exist_ok=True)
                    with open(CMD_FILE, "w", encoding="utf-8") as f:
                        f.write(cmd)
                    body = b'{"ok":true}'
            except Exception as e:
                body = json.dumps({"ok": False, "error": str(e)}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, format, *args):
        pass


def get_local_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", PORT), MonitorHandler)
    ip = get_local_ip()
    print("Account Monitor Web (Interaktif) berjalan di:")
    print(f"  Lokal : http://localhost:{PORT}")
    print(f"  LAN   : http://{ip}:{PORT}")
    print(f"Sumber data: {STATE_FILE}")
    print("Tekan Ctrl+C untuk berhenti.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
