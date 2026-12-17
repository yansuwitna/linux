# Panduan Penerapan Account Monitor MT5 + Website Laporan Close All

Folder ini berisi EA **Account Monitor** untuk MetaTrader 5 dan aplikasi
**website Next.js + SQLite** yang mencatat laporan setiap kali EA menutup semua
posisi (CLOSE ALL / auto close).

Data yang dicatat:

- Jumlah transaksi yang ditutup
- Total lot yang digunakan
- Kerugian terbesar yang pernah tercapai selama grup transaksi tersebut
  (`max_loss`, nilai positif)
- Margin terbesar yang pernah dipakai grup transaksi tersebut
  (`margin_used`)
- Jarak poin tertinggi ke arah berlawanan dari harga buka transaksi
  pertama grup (`max_adverse_points`). Untuk BUY diukur dari Bid yang
  turun dan untuk SELL diukur dari Ask yang naik.
- Saldo terakhir setelah semua posisi ditutup

Data ditampilkan di website dalam bentuk kartu ringkasan, tabel, dan grafik.

---

## 1. Isi Folder

| File / Folder            | Keterangan                                                        |
| ------------------------ | ----------------------------------------------------------------- |
| `monitor.mq5`            | Kode sumber EA MetaTrader 5                                       |
| `monitor.ex5`            | EA hasil kompilasi lama — **kompilasi ulang** setelah perubahan   |
| `website/`               | Aplikasi Next.js + SQLite (lihat `website/README.md`)             |
| `website/PANDUAN-HOSTING.md` | Panduan deploy ke VPS/hosting (Nginx, HTTPS, PM2, backup)     |
| `website/start_website.bat` | Menjalankan website dengan klik ganda di Windows               |
| `panduan.md`             | Panduan ini                                                       |

> `web_monitor.py` dan `start_web_monitor.bat` adalah Web Monitor Python versi
> lama. EA terbaru **tidak lagi** menulis `monitor_web_state.json` dan tidak
> membaca `monitor_web_cmd.txt`, sehingga Web Monitor Python tidak akan
> menerima data baru.

---

## 2. Prasyarat

- MetaTrader 5
- Node.js 20 atau lebih baru (disarankan Node.js 24) dan npm
- EA dijalankan dengan **Algo Trading** aktif

---

## 3. Menjalankan Website

1. Buka terminal di folder `website`:

   ```bash
   cd MQ5/monitoring/website
   ```

2. Pasang dependensi (sekali saja):

   ```bash
   npm install
   ```

3. Jalankan mode pengembangan:

   ```bash
   npm run dev
   ```

4. Buka `http://localhost:3000`.

Atau di Windows cukup klik ganda:

```text
website\start_website.bat
```

Mode produksi:

```bash
npm run build
npm start
```

Database SQLite dibuat otomatis di `website/data/reports.db`.

### Konfigurasi opsional

Salin `website/.env.example` menjadi `website/.env`:

```env
# Opsional. Jika diisi, EA wajib mengirim X-API-Key yang sama.
API_KEY=

# Opsional. Kunci tombol Hapus Semua Data (default memakai API_KEY).
RESET_KEY=

# Opsional. Default: ./data/reports.db
DATABASE_PATH=
```

Jika `API_KEY` diisi, isi juga `InpWebsiteKey` di EA dengan nilai yang sama.
Saat menghapus semua data lewat website, masukkan `RESET_KEY` (atau `API_KEY`
jika `RESET_KEY` kosong).

---

## 4. Memasang EA di MetaTrader 5

1. Di MetaTrader 5: **File → Open Data Folder**.
2. Buka folder `MQL5\Experts\`.
3. Salin `monitor.mq5` ke folder tersebut, lalu buka di **MetaEditor** dan klik
   **Compile** untuk menghasilkan `monitor.ex5` terbaru.
   *(File `monitor.ex5` di folder ini adalah hasil kompilasi lama; wajib
   dikompilasi ulang agar input Website dan fitur laporan aktif.)*
4. Kembali ke MT5, klik kanan **Navigator → Expert Advisors → Refresh**.
5. Aktifkan tombol **Algo Trading** (ikon hijau).
6. Drag EA ke chart, lalu pada tab **Input** atur:

   | Input            | Nilai default                        | Keterangan                          |
   | ---------------- | ------------------------------------ | ----------------------------------- |
   | `InpWebsiteUrl`  | `http://127.0.0.1:3000/api/reports`  | Endpoint website penerima laporan   |
   | `InpWebsiteKey`  | `1234567890`                         | Samakan dengan `API_KEY` di website |

7. Pada tab **Common**, centang:
   - **Allow Algo Trading**
   - **Allow DLL imports** *(opsional, untuk kedip taskbar)*
8. Klik **OK**.

### Jml Martingale Sama (`InpMartingaleSame`)

Input ini menentukan berapa transaksi yang memakai lot sama sebelum lot
dikalikan `InpMartingale`.

Contoh lot awal `0.01`, pengali `2.0`:

| `InpMartingaleSame` | Urutan lot |
| --- | --- |
| `1` | 0.01 → 0.02 → 0.04 → 0.08 → ... |
| `2` | 0.01 → 0.01 → 0.02 → 0.02 → 0.04 → 0.04 → ... |
| `3` | 0.01 → 0.01 → 0.01 → 0.02 → 0.02 → 0.02 → ... |

Rumus level lot:

```text
level = floor((nomor_transaksi - 1) / InpMartingaleSame)
lot   = InpLot × InpMartingale ^ level
```

Nilai default `InpMartingaleSame = 1`, sehingga perilaku martingale sama seperti
sebelumnya.

### Tutup Awal

Tiga input untuk menutup semua posisi lebih awal:

| Input | Default | Keterangan |
| --- | --- | --- |
| `InpEarlyClose` | `true` | Aktifkan fitur Tutup Awal |
| `InpEarlyTrades` | `5` | Jumlah transaksi maksimal agar Tutup Awal berlaku |
| `InpEarlyProfit` | `5000` | Total keuntungan minimal untuk memicu Tutup Awal |

Aturannya:

- Jika jumlah posisi terbuka **1 sampai `InpEarlyTrades`** dan total profit
  **≥ `InpEarlyProfit`**, semua posisi langsung ditutup.
- Jika jumlah posisi **lebih dari `InpEarlyTrades`**, fitur Tutup Awal tidak
  dipakai dan EA kembali memakai teknik auto close lama (target TP /
  `InpAutoCloseProfit`).

Contoh dengan default: 1–5 posisi dan total profit mencapai 5000 → close all.
Jika sudah 6 posisi atau lebih, target auto close lama yang berlaku.

### Izinkan WebRequest

EA mengirim data melalui `WebRequest`, sehingga URL harus diizinkan:

1. **Tools → Options → Expert Advisors**.
2. Centang **Allow WebRequest for listed URL**.
3. Tambahkan:
   - `http://127.0.0.1:3000` jika website dan MT5 di komputer yang sama
   - `http://localhost:3000` sebagai alternatif localhost
   - `http://192.168.x.x:3000` jika website di komputer lain dalam jaringan
   - `https://domain-anda.com` jika website online

Tanpa langkah ini, log EA akan menampilkan error WebRequest (err=4014) dan
data tidak terkirim.

---

## 5. Kapan Data Dikirim?

Laporan dikirim otomatis ketika proses **menutup semua posisi** berhasil
menutup minimal satu posisi, yaitu saat:

- Tombol **CLOSE ALL** ditekan
- **Auto close profit** tercapai
- **Auto close loss** tercapai

Yang dikirim adalah posisi yang **berhasil ditutup** pada proses tersebut,
beserta total lot-nya dan saldo terakhir setelah penutupan. EA juga mengirim
`max_loss` dan `margin_used` dari grup transaksi yang ditutup. Grup dimulai
dari keadaan tanpa posisi setelah penutupan semua transaksi sebelumnya.
Kerugian terbesar tetap dicatat walaupun P/L kemudian menjadi untung, lalu
statistik grup diatur ulang setelah semua posisi selesai ditutup.

Tombol **CLOSE BUY**, **CLOSE SELL**, dan **CLOSE PROFIT** tidak mengirim
laporan karena bukan penutupan semua posisi.

---

## 6. Melihat Data di Website

Halaman utama `http://localhost:3000` menampilkan:

- **Kartu ringkasan**: total laporan, total transaksi, total lot, **Total
  Keuntungan** (saldo terakhir − `InpModal`), **Keuntungan Nyata** (Total
  Keuntungan × `InpProfitMultiplier`), dan saldo terakhir
- **Panel waktu real-time**: hari, tanggal, jam:menit:detik, dan **Waktu Data**
  (waktu sekarang − waktu data baris No. 1 / data pertama, dalam format
  hari/jam/menit/detik) yang diperbarui setiap detik
- **Grafik saldo + batang keuntungan** setelah close all
- **Grafik total lot & jumlah transaksi** per laporan
- **Tabel laporan** lengkap dengan akun, simbol, margin digunakan, kerugian
  terbesar, jarak poin berlawanan terbesar, saldo, keuntungan, dan
  keuntungan real.
  Kolom **Keuntungan** dihitung dari saldo laporan saat ini dikurangi saldo
  laporan sebelumnya. Khusus laporan paling lama (baris No. 1), keuntungannya
  memakai `close_profit` yang dihitung EA dari selisih saldo sebelum dan sesudah
  close all; jika data lama belum punya `close_profit`, dipakai fallback
  **saldo − `InpModal`**.
  **Keuntungan Real** = Keuntungan × `InpProfitMultiplier` (pengali keuntungan
  aktif di EA).
- **Pagination tabel** dengan pilihan 10, 25, 50, atau 100 baris per halaman.
- **Baris total di bawah tabel** yang menjumlahkan nilai **Keuntungan** dan
  **Keuntungan Real** dari seluruh baris tabel (semua halaman), bukan hanya
  halaman aktif. Card **Total Keuntungan** tetap memakai rumus saldo terakhir −
  `InpModal`.
- **Informasi Input** di bawah tabel: menampilkan seluruh input EA beserta
  nilainya dari laporan terbaru (status ON/OFF, dan `InpWebsiteKey` disamarkan).
- **Hapus Semua Data**: mengosongkan database setelah mengetik `HAPUS` dan
  memasukkan kunci reset (`RESET_KEY` atau `API_KEY`).

Data diperbarui otomatis saat EA mengirim laporan melalui **Server-Sent Events
(SSE)** — tanpa polling interval. Tombol **Muat Ulang** tersedia untuk memuat
data secara manual. Tema **Gelap/Terang** dapat diganti lewat tombol di bagian
atas halaman.

---

## 7. API Website

### Menerima laporan

```http
POST /api/reports
Content-Type: application/json
X-API-Key: opsional
```

Contoh body:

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
  "closed_at": "2026.12.11 18:30:00"
}
```

### Membaca laporan

```http
GET /api/reports?limit=200
```

Mengembalikan daftar laporan terbaru dan ringkasan total.

### Tes cepat dengan curl

```bash
curl -X POST http://localhost:3000/api/reports \
  -H "Content-Type: application/json" \
  -d "{\"account\":12345678,\"symbol\":\"XAUUSD\",\"closed_count\":3,\"total_lot\":0.03,\"balance\":1000.5}"
```

---

## 8. Troubleshooting

| Masalah | Penyebab dan solusi |
| --- | --- |
| EA log `WebRequest` error / `err=4014` | URL belum diizinkan. Tambahkan `http://localhost:3000` di **Allow WebRequest for listed URL**. |
| Website membalas HTTP 401 | `API_KEY` di `.env` tidak sama dengan `InpWebsiteKey` di EA. |
| Website membalas HTTP 400 | Body tidak lengkap. Pastikan `closed_count`, `total_lot`, dan `balance` berupa angka. |
| Data tidak muncul setelah CLOSE ALL | Pastikan close all benar-benar berhasil menutup minimal satu posisi, EA dalam keadaan Algo Trading, dan URL website benar. |
| Website tidak bisa dibuka | Pastikan `npm run dev` masih berjalan dan port 3000 tidak dipakai aplikasi lain. |
| Database tidak terbentuk | Pastikan folder `website` dapat ditulis, atau atur `DATABASE_PATH` ke lokasi yang valid. |
| Website diakses dari HP/VPS | Jalankan `npm run build && npm start`, buka port 3000, lalu gunakan IP/domain yang dapat diakses MT5. |
| Data lama Python tidak update | Normal. Integrasi Python lama sudah tidak dipakai; gunakan website di folder `website/`. |

---

## 9. Ringkasan Alur

```text
EA menutup semua posisi
        │
        ├─ hitung jumlah transaksi & total lot yang berhasil ditutup
        ├─ ambil saldo terakhir
        ├─ ambil semua nilai input EA
        │
        ▼
POST http://localhost:3000/api/reports
        │
        ▼
SQLite: website/data/reports.db
        │
        ▼
Website: kartu ringkasan + grafik + tabel + informasi input
```

---

## 10. Menerapkan ke Hosting

Panduan lengkap deploy ke VPS/hosting tersedia di:

```text
website/PANDUAN-HOSTING.md
```

Ringkasnya:

- Gunakan **VPS** atau hosting Node.js dengan **disk permanen**.
- Jalankan `npm ci && npm run build`, lalu proses produksi dengan **PM2**.
- Pasang **Nginx** sebagai reverse proxy dan **HTTPS** (Let's Encrypt).
- Arahkan `InpWebsiteUrl` EA ke `https://domain-anda.com/api/reports`.
- **Vercel/Netlify tidak cocok** untuk SQLite lokal karena filesystem sementara.
