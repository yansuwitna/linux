# Monitor Close All - Website Next.js + SQLite

Website untuk menerima, menyimpan, dan menampilkan laporan dari EA MetaTrader 5
(`monitor.mq5`) setiap kali **semua posisi ditutup** (CLOSE ALL / auto close).

Data yang dikirim EA:

- Jumlah transaksi yang ditutup
- Total lot yang digunakan
- Kerugian terbesar selama grup transaksi (`max_loss`, nilai positif)
- Margin terbesar yang dipakai grup transaksi (`margin_used`)
- Jarak poin tertinggi ke arah berlawanan dari transaksi pertama
  (`max_adverse_points`)
- Saldo terakhir setelah semua posisi ditutup

Data ditampilkan dalam **kartu ringkasan**, **tabel**, dan **grafik**.
Panel **waktu real-time** menampilkan hari, tanggal, jam:menit:detik, serta
**Waktu Data** (waktu sekarang − waktu data baris No. 1 / data pertama) yang
terus diperbarui setiap detik.

Data laporan diperbarui otomatis saat EA mengirim laporan melalui **Server-Sent
Events (SSE)** — bukan polling setiap interval waktu.
Kartu ringkasan menampilkan total laporan, total transaksi, total lot, **Total
Keuntungan** (saldo terakhir − `InpModal`), **Keuntungan Nyata** (Total
Keuntungan × `InpProfitMultiplier`), dan saldo terakhir.
Tabel memuat kolom **Keuntungan** (saldo laporan saat ini dikurangi saldo
laporan sebelumnya; khusus laporan paling lama memakai `close_profit` yang
dihitung EA saat proses close, dengan fallback saldo − `InpModal` untuk data
lama) dan **Keuntungan Real** (Keuntungan × `InpProfitMultiplier` aktif di EA).
Di bawah tabel terdapat bagian **Informasi Input** yang
menampilkan seluruh input EA beserta nilainya dari laporan terbaru, termasuk
status ON/OFF dan API key yang disamarkan.

Tombol **Hapus Semua Data** tersedia di atas tabel. Sebelum menghapus, pengguna
wajib mengetik `HAPUS` dan mengisi kunci reset (`RESET_KEY` atau `API_KEY`).

Tabel dilengkapi **pagination** dengan pilihan jumlah baris per halaman
(10, 25, 50, atau 100). Di bagian paling bawah tabel terdapat baris **Total
Semua Transaksi** yang menjumlahkan nilai **Keuntungan** dan **Keuntungan Real**
dari seluruh baris tabel (semua halaman), bukan hanya halaman aktif.

Grafik pertama menampilkan **saldo** (garis) sekaligus **keuntungan per
laporan** (batang) dalam satu grafik.

Panduan deploy ke VPS/hosting: **[PANDUAN-HOSTING.md](PANDUAN-HOSTING.md)**.

## 1. Prasyarat

- Node.js 20 atau lebih baru (disarankan Node.js 24)
- npm

## 2. Menjalankan Website

```bash
cd MQ5/monitoring/website
npm install
npm run dev
```

Buka `http://localhost:3000`.

Mode produksi:

```bash
npm run build
npm start
```

Atau di Windows cukup klik ganda `start_website.bat`.

## 3. Konfigurasi

Salin `.env.example` menjadi `.env` bila perlu:

```bash
cp .env.example .env
```

| Variabel        | Keterangan                                                        |
| --------------- | ----------------------------------------------------------------- |
| `API_KEY`       | Opsional. Jika diisi, EA wajib mengirim header `X-API-Key` sama.  |
| `RESET_KEY`     | Opsional. Kunci untuk tombol **Hapus Semua Data**. Jika kosong, memakai `API_KEY`. |
| `DATABASE_PATH` | Lokasi database SQLite. Default `./data/reports.db`.              |

Database dan tabel dibuat otomatis saat website pertama kali dijalankan.

## 4. Endpoint API

### `POST /api/reports`

Contoh body yang dikirim EA:

```json
{
  "account": 12345678,
  "account_name": "Nama Akun",
  "server": "Broker-Server",
  "currency": "USD",
  "symbol": "XAUUSD",
  "magic": 20261207,
  "closed_count": 5,
  "total_lot": 0.31,
  "close_profit": 250.75,
  "max_loss": 120.5,
  "margin_used": 350.25,
  "max_adverse_points": 4500,
  "balance": 10250.75,
  "equity": 10250.75,
  "inputs": {
    "InpLot": "0.01",
    "InpMartingale": "2.00",
    "InpMagic": "20261207",
    "InpWebsiteKey": "********"
  },
  "closed_at": "2026.12.11 18:30:00"
}
```

Response `201`:

```json
{
  "ok": true,
  "report": {
    "id": 1,
    "received_at": "2026-12-11T11:30:00.000Z",
    "closed_count": 5,
    "total_lot": 0.31,
    "balance": 10250.75
  }
}
```

Test cepat dengan curl:

```bash
curl -X POST http://localhost:3000/api/reports \
  -H "Content-Type: application/json" \
  -d "{\"account\":12345678,\"symbol\":\"XAUUSD\",\"closed_count\":3,\"total_lot\":0.03,\"balance\":1000.5}"
```

Bila `API_KEY` diisi, tambahkan:

```bash
-H "X-API-Key: kunci-rahasia-anda"
```

### `GET /api/reports?limit=200`

Mengembalikan daftar laporan terbaru beserta ringkasan:

```json
{
  "ok": true,
  "reports": [],
  "summary": {
    "total_reports": 0,
    "total_closed": 0,
    "total_lot": 0,
    "total_profit": 0,
    "last_balance": 0
  }
}
```

### `DELETE /api/reports`

Menghapus **seluruh** laporan dan mengosongkan database. Header wajib:

```http
X-Confirm-Reset: HAPUS
X-Reset-Key: <RESET_KEY atau API_KEY>
```

Jika `RESET_KEY` dan `API_KEY` sama-sama kosong, header `X-Reset-Key` tidak
diperlukan (tetap wajib `X-Confirm-Reset: HAPUS`). Endpoint juga menolak
permintaan lintas-origin.

Contoh:

```bash
curl -X DELETE http://localhost:3000/api/reports \
  -H "X-Confirm-Reset: HAPUS" \
  -H "X-Reset-Key: kunci-reset-anda"
```

## 5. Pengaturan di MetaTrader 5

1. Buka **Tools -> Options -> Expert Advisors**.
2. Centang **Allow WebRequest for listed URL**.
3. Tambahkan URL website, contoh:
   - `http://127.0.0.1:3000` (EA di komputer yang sama)
   - `http://localhost:3000` (alternatif localhost)
   - `http://192.168.1.10:3000` (EA dari perangkat lain di jaringan yang sama)
   - `https://nama-domain-anda.com` (website online)
4. Pasang EA `monitor.ex5` di chart, lalu atur pada tab Input:
   - **InpWebsiteUrl** = `http://127.0.0.1:3000/api/reports`
   - **InpWebsiteKey** = `1234567890` (samakan dengan `API_KEY` di `.env`)
5. Aktifkan **Algo Trading**.

Laporan dikirim saat tombol **CLOSE ALL**, auto close profit, atau auto close loss
menutup minimal satu posisi. Jumlah transaksi dan total lot dihitung dari posisi
yang berhasil ditutup.

## 6. Struktur Proyek

```
website/
├─ app/
│  ├─ api/reports/route.js   # API GET/POST laporan
│  ├─ globals.css
│  ├─ layout.js
│  └─ page.js
├─ components/
│  └─ ReportDashboard.js     # Kartu, grafik Recharts, dan tabel
├─ lib/
│  └─ db.js                  # Koneksi SQLite + skema
├─ data/reports.db           # Dibuat otomatis (tidak di-commit)
└─ package.json
```

## 7. Troubleshooting

- **EA log: `WebRequest` error / err=4014** — URL belum diizinkan. Tambahkan
  `http://localhost:3000` di **Allow WebRequest for listed URL**.
- **HTTP 401** — `API_KEY` di website tidak sama dengan `InpWebsiteKey` di EA.
- **HTTP 400** — body tidak lengkap. Pastikan `closed_count`, `total_lot`, dan
  `balance` berupa angka.
- **Data tidak muncul** — pastikan proses close all benar-benar berhasil
  menutup minimal satu posisi dan EA dalam keadaan Algo Trading aktif.
- **Website di VPS** — jalankan `npm run build && npm start`, buka port 3000,
  lalu gunakan URL publik/domain di `InpWebsiteUrl`.
