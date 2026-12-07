# Panduan Penerapan Account Monitor MT5 & Web Monitor

Folder ini berisi semua file yang dibutuhkan untuk menjalankan panel **Account Monitor** di MetaTrader 5 beserta tampilan **Web Monitor (Interaktif)** berbasis Python.

## Isi Folder
- `monitor.mq5` — Kode sumber Expert Advisor (EA) MetaTrader 5.
- `monitor.ex5` — File EA hasil kompilasi yang siap dipasang di MetaTrader 5.
- `web_monitor.py` — Server web Python (tanpa library tambahan) yang membaca data live dan mengirim perintah tombol ke EA.
- `start_web_monitor.bat` — Shortcut untuk menjalankan server web dengan klik ganda.
- `panduan.md` — Panduan ini.

---

## 1. Cara Memasang EA di MetaTrader 5

1. Buka MetaTrader 5, klik menu **File -> Open Data Folder**.
2. Masuk ke folder `MQL5\Experts\`.
3. Salin file `monitor.ex5` (dan `monitor.mq5` jika ingin diedit) ke dalam folder `MQL5\Experts\` tersebut.
   *(Catatan: jika di MT5 Anda sebelumnya memakai nama `Monitoring.ex5`, ganti/timpa file `Monitoring.ex5` dengan `monitor.ex5` ini).*
4. Kembali ke MetaTrader 5, di panel **Navigator** klik kanan **Expert Advisors -> Refresh**.
5. Pastikan tombol **Algo Trading** di toolbar atas MT5 dalam keadaan aktif (ikon hijau).
6. Drag EA ke chart yang diinginkan, lalu pada tab **Common** centang:
   - **Allow Algo Trading**
   - **Allow DLL imports** *(opsional, agar taskbar MT5 ikut berkedip saat profit)*
7. Klik **OK**.

### Apa yang Otomatis Terjadi Saat EA Dipasang
- **Tampilan grafik** otomatis diubah menjadi background **putih**, candle **hijau** (bullish) & **merah** (bearish).
- Indikator **Bollinger Bands** dan **Williams' Percent Range (%R)** otomatis ditambahkan ke chart.
- Panel muncul di chart berisi:
  - Informasi Saldo, Ekuiti, Total P/L, Lot & P/L Buy/Sell.
  - 10 tombol **BUY**, 10 tombol **SELL** (lot martingale), dan 10 tombol **TP** (target Auto Close).
  - Tombol **CLOSE ALL**, **CLOSE BUY**, **CLOSE SELL**, **CLOSE PROFIT**, **AUTO CLOSE ON/OFF**, **BUNYI ON/OFF**, **KEDIP ON/OFF**.
  - Kotak **Analisa Bollinger Bands & Williams %R** di bawah tombol dengan sinyal tulisan besar (`STRONG BUY`, `STRONG SELL`, `ANALISA: BUY`, `ANALISA: SELL`, `WAIT / NETRAL`).
  - Daftar **Transaksi Berjalan** dan **10 Transaksi Terakhir**.
- Setiap **1 detik**, EA menulis data terbaru ke file `monitor_web_state.json` di folder `Common\Files` MetaTrader 5 untuk dibaca oleh Web Monitor.

---

## 2. Cara Menjalankan Web Monitor

1. Klik ganda file **`start_web_monitor.bat`** di folder ini.
2. Akan muncul jendela terminal yang menampilkan alamat akses, contoh:
   - Dari PC ini: `http://localhost:8080`
   - Dari HP / perangkat lain di Wi-Fi yang sama: `http://<IP-PC>:8080`
3. Buka alamat tersebut di browser.
4. Halaman web akan otomatis memperbarui data setiap **1 detik**, dan semua tombol (`BUY`/`SELL` 10 level, `TP`, `CLOSE ALL`, `CLOSE BUY`, `CLOSE SELL`, `CLOSE PROFIT`, `AUTO CLOSE`, `BUNYI`, `KEDIP`) dapat diklik dan langsung dieksekusi oleh EA di MetaTrader 5.

---

## 3. Troubleshooting Singkat

- **Web menampilkan status `Menunggu EA MT5...` / data tidak muncul:**
  - Pastikan EA sudah terpasang di chart MT5 dengan versi terbaru (jika sebelumnya sudah terpasang, klik kanan chart -> **Expert List** -> **Remove**, lalu pasang ulang EA ke chart).
  - Pastikan MetaTrader 5 dalam keadaan berjalan.
- **Tidak bisa diakses dari HP:**
  - Pastikan HP dan PC berada di jaringan Wi-Fi yang sama.
  - Jika terblokir Windows Firewall, izinkan akses Python di port `8080` (Private Network).
