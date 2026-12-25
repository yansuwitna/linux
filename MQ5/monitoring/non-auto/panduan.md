# Panduan Lengkap Sistem Semi-Otomatis MT5 (`non-auto`)

Dokumen ini menjelaskan cara memasang, menghubungkan, mengkalibrasi, dan menjalankan sistem semi-otomatis MetaTrader 5 pada folder `non-auto`.

Sistem ini terdiri dari dua komponen utama:
1. **EA Analisa (`NonAuto_Akun2.mq5`)** — mengadopsi penuh logika analisa dan proses transaksi dari `akun2.mq5`, berjalan di MT5 **meskipun tombol Algo Trading NONAKTIF**, dan tidak memanggil `OrderSend()`. Sebagai gantinya, EA menulis sinyal ke file `MQL5\Files\sinyal.txt`.
2. **Aplikasi Python GUI Automation (`python_executor`)** — jendela mini mengambang (*Always on Top* & semi-transparan) yang memantau `sinyal.txt` setiap `200ms`, langsung menghapus file sebelum eksekusi agar tidak terjadi order ganda, lalu menggerakkan kursor secara halus ke koordinat `(X, Y)` tetap untuk mengklik panel **One Click Trading** atau tombol **Close** di MT5.

---

## 1. Isi Folder `non-auto`

| File / Folder | Keterangan |
| --- | --- |
| `ea/NonAuto_Akun2.mq5` | Kode sumber EA analisa (adopsi `akun2.mq5`) |
| `ea/NonAuto_Akun2.ex5` | File EA siap pakai hasil kompilasi MetaEditor 64-bit |
| `python_executor/main.py` | Entry point aplikasi GUI (mengaktifkan DPI awareness Windows) |
| `python_executor/gui_app.py` | Antarmuka jendela mini mengambang, kalibrasi 3 detik, kontrol & log |
| `python_executor/monitor.py` | Pemantau `sinyal.txt` di background thread (`200ms`) |
| `python_executor/executor.py` | Penggerak mouse halus (`easeOutQuad`) & klik di koordinat tetap |
| `python_executor/config_manager.py` | Pembaca/penyimpan `config.json` & auto-deteksi folder MT5 |
| `MT5_NonAuto_Executor.exe` | Aplikasi standalone Windows siap jalan (tanpa perlu membuka terminal/Python) |
| `config.json` | Menyimpan path `sinyal.txt`, pengaturan jeda/tampilan, dan koordinat `(X, Y)` |
| `requirements.txt` | Daftar paket Python (`pyautogui>=0.9.54`) |
| `start_executor.bat` | Launcher klik ganda untuk menjalankan aplikasi di Windows |
| `start_linux.sh` | Launcher bash untuk menjalankan aplikasi di Linux VPS (X11 / Wine) |
| `panduan.md` | Panduan lengkap ini |
| `README.md` | Ringkasan teknis proyek |

---

## 2. Alur Kerja Sistem

```text
[MT5 Chart + NonAuto_Akun2.ex5]  (Algo Trading = OFF)
        │
        │  Analisa BB + Williams' %R / Martingale / Target Profit %
        │  Panggil KirimSinyal("BUY" | "SELL" | "CLOSE_START" | "CLOSE_STOP", ...)
        ▼
[MQL5\Files\sinyal.txt]  ── contoh isi: BUY,0.05  |  SELL,0.02  |  CLOSE_START,0
        │
        │  Dipantau tiap 200ms oleh Python background thread
        │  (tangani PermissionError jika file sedang ditulis MT5)
        ▼
[Eksekusi Mouse + Tunggu Konfirmasi]
  ├── BUY / SELL  : File DITAHAN (EA terkunci tidak bisa menulis sinyal ganda)
  │                 -> Gerak ke LOT -> ketik lot -> klik BUY/SELL
  │                 -> tunggu konfirmasi (post_entry_wait_sec = 0.8s) -> BARU hapus sinyal.txt
  └── CLOSE_START : Hapus file -> klik CLOSE beruntun tiap 0.35s sampai menerima CLOSE_STOP
```

---

## 3. Menjalankan Aplikasi Eksekutor (Windows)

### Opsi A — File `.exe` Standalone (Paling Mudah)
Klik ganda langsung:
```text
non-auto\MT5_NonAuto_Executor.exe
```
File `.exe` ini langsung membaca dan menyimpan pengaturan ke `config.json` yang berada di folder yang sama (tidak memerlukan jendela terminal hitam).

### Opsi B — Via Batch Launcher (`start_executor.bat`)
Klik ganda `non-auto\start_executor.bat` (memakai `.venv` lokal atau Python sistem).

### Opsi C — Menjalankan Manual via Terminal / PowerShell
1. Buka PowerShell atau Command Prompt di dalam folder `non-auto`.
2. Pasang dependensi (cukup sekali):
   ```bat
   pip install -r requirements.txt
   ```
3. Jalankan aplikasi GUI:
   ```bat
   python python_executor\main.py
   ```

---

## 4. Memasang EA di MetaTrader 5

1. Buka **MetaTrader 5** → klik menu **File → Open Data Folder**.
2. Buka folder **`MQL5\Experts\`**.
3. Salin file `non-auto\ea\NonAuto_Akun2.ex5` (dan/atau `NonAuto_Akun2.mq5`) ke dalam `MQL5\Experts\`.
   - Jika Anda mengedit `NonAuto_Akun2.mq5`, buka file tersebut di **MetaEditor** lalu klik **Compile** agar file `.ex5` ikut terbarui.
4. Kembali ke MT5, buka panel **Navigator** (`Ctrl + N`), klik kanan **Expert Advisors → Refresh**.
5. Pastikan tombol **Algo Trading** di toolbar atas tetap **NONAKTIF (ikon merah / stop)**.
6. Drag **`NonAuto_Akun2`** ke chart simbol yang ingin dianalisa.
7. Aktifkan panel **One Click Trading** di chart dengan menekan **`Alt + T`**.
   - Jika baru pertama kali memakai One Click Trading di MT5 tersebut, klik kanan chart → **One Click Trading**, centang persetujuan (*I Accept these Terms and Conditions*), lalu klik **OK** agar klik mouse langsung mengeksekusi order tanpa pop-up konfirmasi.
8. Pastikan panel **Toolbox** (`Ctrl + T`) tab **Trade** terlihat jika Anda akan mengkalibrasi tombol **CLOSE** dari baris posisi.

### Daftar Input EA (`NonAuto_Akun2.mq5`)

#### Pengaturan Transaksi (Adopsi `akun2.mq5`)
| Input | Default | Keterangan |
| --- | --- | --- |
| `InpLot` | `0.01` | Lot awal untuk entry pertama |
| `InpJarakTransaksi` | `100.0` | Jarak minimal antar posisi averaging/martingale (Points) |
| `InpModal` | `1000.0` | Modal acuan (sesuai mata uang akun MT5, mis. USD/USC/IDR/EUR) untuk menghitung target profit % & panel info |
| `InpPersentaseKeuntungan` | `1.0` | Target profit berjalan dalam % modal untuk Close All (`0` = nonaktif) |
| `InpTungguCandleBaru` | `true` | Menunggu candle baru terbentuk setelah Close All % sebelum entry ulang |
| `InpMartingale` | `1.5` | Pengali lot untuk posisi averaging berikutnya |
| `InpPengaliJarak` | `1.2` | Pengali jarak poin untuk level averaging berikutnya |
| `InpReverseSignal` | `false` | Membalik arah sinyal entry (`BUY` ↔ `SELL`) |

#### Pengaturan Indikator (Adopsi `akun2.mq5`)
| Input | Default | Keterangan |
| --- | --- | --- |
| `InpBBPeriod` | `20` | Periode Bollinger Bands |
| `InpBBDeviation` | `2.0` | Deviasi Bollinger Bands |
| `InpWPRPeriod` | `14` | Periode Williams' %R |
| `InpWPRUpper` | `-20.0` | Batas atas Williams' %R |
| `InpWPRLower` | `-80.0` | Batas bawah Williams' %R |

#### Pengaturan Sinyal File (Non-Auto)
| Input | Default | Keterangan |
| --- | --- | --- |
| `InpSignalFile` | `sinyal.txt` | Nama file sinyal yang ditulis di folder `MQL5\Files\` |
| `InpSatuSinyalPerCandle` | `true` | Membatasi sinyal **Entry Awal** maksimal 1x per candle |
| `InpMartingaleSatuPerCandle` | `false` | Jika `false`, **Martingale** langsung berjalan begitu jarak poin & cooldown terpenuhi tanpa menunggu candle baru |
| `InpSatuClosePerCandle` | `false` | Jika `false`, sinyal `CLOSE` boleh diulang setelah cooldown bila posisi Martingale masih tersisa |
| `InpCooldownDetik` | `3` | Jeda minimal antar penulisan sinyal (detik, disarankan minimal `3` detik agar Python selesai mengklik & order masuk di MT5) |
| `InpCloseModeStartStop` | `true` | `true` = kirim `CLOSE_START,0` → Python klik `×` beruntun cepat tiap `0.35s` → EA aktifkan timer `100ms` & kirim `CLOSE_STOP,0` begitu posisi `0` |
| `InpCloseBeruntun` | `true` | Jika `InpCloseModeStartStop = false`, kirim jumlah posisi (`CLOSE,3`) agar Python mengklik `×` beruntun |

#### Pengaturan Lainnya
| Input | Default | Keterangan |
| --- | --- | --- |
| `InpPantauSemuaPosisi` | `true` | `true` = pantau semua posisi pada simbol chart ini (wajib `true` agar order One Click Trading selalu terbaca); `false` = hanya sesuai `InpMagicNumber` |
| `InpMagicNumber` | `0` | Magic Number untuk order One Click Trading (`0`), hanya dipakai jika `InpPantauSemuaPosisi = false` |
| `InpMataUang` | `MATA_UANG_OTOMATIS` | Deteksi mata uang otomatis dari akun MT5 (`ACCOUNT_CURRENCY`), atau pilih manual (`USD`/`IDR`/`USC`/`EUR`/`GBP`/`JPY`) |
| `InpShowDecimals` | `true` | Tampilkan digit desimal sesuai mata uang akun (`0` untuk JPY, `2` untuk USD/USC/EUR, dll.) |
| `InpPengaliKeuntungan` | `1.0` | Pengali tampilan `Keuntungan Real` pada panel informasi chart |

#### Pengaturan Tampilan Grafik & Posisi Info
| Input | Default | Keterangan |
| --- | --- | --- |
| `InpAturWarnaChart` | `true` | Otomatis mengubah background grafik putih dan candle hijau/merah saat EA dipasang |
| `InpBgColor` | `clrWhite` | Warna background grafik |
| `InpBullColor` | `clrGreen` | Warna candle naik (bull) |
| `InpBearColor` | `clrRed` | Warna candle turun (bear) |
| `InpTampilkanIndikator` | `true` | Otomatis menambahkan Bollinger Bands & Williams' %R ke grafik (dan membersihkannya saat EA dilepas) |
| `InpPanelCorner` | `CORNER_LEFT_UPPER` | Sudut acuan panel informasi (`LEFT_UPPER`, `RIGHT_UPPER`, `LEFT_LOWER`, `RIGHT_LOWER`) |
| `InpPanelX` | `10` | Geser posisi horizontal panel informasi dalam pixel dari sudut acuan |
| `InpPanelY` | `95` | Geser posisi vertikal panel informasi dalam pixel dari sudut acuan (default `95` agar berada di bawah panel One Click Trading) |

> **Penting:** Order yang dibuka melalui klik tombol One Click Trading MT5 selalu memiliki **Magic Number = `0`**. Karena itu, biarkan `InpMagicNumber = 0` agar EA dapat membaca posisi terbuka, menghitung total lot/profit, serta memicu Martingale dan Close dengan akurat.

---

## 5. Cara Menghubungkan Path `MQL5\Files\sinyal.txt`

Karena setiap instalasi MT5 memiliki folder Data ID masing-masing di Windows, hubungkan aplikasi Python ke folder `MQL5\Files` milik MT5 yang sedang Anda gunakan.

### Metode 1 — Otomatis (`Auto MT5`)
1. Di jendela **MT5 Non-Auto Executor**, klik tombol **`Auto MT5`**.
2. Aplikasi otomatis memindai folder `%APPDATA%\MetaQuotes\Terminal\*\MQL5\Files`.
3. Jika hanya ada 1 terminal MT5, path langsung terisi dan tersimpan ke `config.json`.
4. Jika ada lebih dari 1 terminal MT5, pilih path terminal yang sedang aktif lalu klik **Gunakan Path Ini** (atau klik ganda barisnya).

### Metode 2 — Pilih Folder (`Pilih Folder`)
1. Di MT5, klik **File → Open Data Folder**, buka folder **`MQL5\Files`**, lalu lihat lokasinya.
   *(Cara cepat lain: lihat tab **Experts** pada Toolbox MT5 — saat EA dipasang, EA langsung mencetak baris `Path File Sinyal: ...`).*
2. Di aplikasi Python, klik **`Pilih Folder`**.
3. Pilih folder **`MQL5\Files`** tersebut. Aplikasi otomatis menambahkan nama file `sinyal.txt` di belakangnya dan menyimpannya ke `config.json`.

### Metode 3 — Tempel Manual
Tempel path lengkap (misalnya `C:\Users\Nama\AppData\Roaming\MetaQuotes\Terminal\<ID>\MQL5\Files\sinyal.txt`) ke kolom input path lalu klik **`Simpan`** (atau tekan `Enter`).

### Opsi Lokasi File Fleksibel (Misal Ingin Memakai `D:\MT5\sinyal.txt`)
Secara default, MetaTrader 5 membatasi (*sandbox*) fungsi `FileOpen()` sehingga EA hanya boleh menulis ke dalam `<Data Folder MT5>\MQL5\Files\`. Jika Anda mengisi `InpSignalFile = "D:\MT5\sinyal.txt"` secara langsung, MT5 akan menolaknya.

Jika Anda ingin lokasi file sinyal lebih fleksibel (atau diletakkan di `D:\MT5\`), tersedia opsi berikut:

1. **Windows Directory Junction (`mklink /J`) — Langsung Bisa Dipakai Tanpa Ubah Kode EA:**
   - Buat folder target, misalnya `D:\MT5`.
   - Buka Command Prompt dan buat tautan folder dari dalam `MQL5\Files\` ke `D:\MT5`:
     ```bat
     mklink /J "<Data Folder MT5>\MQL5\Files\ext" "D:\MT5"
     ```
     *(Ganti `<Data Folder MT5>` dengan path dari **File → Open Data Folder** di MT5).*
   - Pada input EA `NonAuto_Akun2`, isi `InpSignalFile = "ext\sinyal.txt"`.
   - Pada aplikasi Python Executor, isi path menjadi `D:\MT5\sinyal.txt` lalu klik **`Simpan`**.
   - *(Catatan: pastikan izin NTFS/antivirus di Windows Anda mengizinkan MT5 menulis melalui folder junction).*

2. **Mode Portable MT5 (`/portable`) — Tanpa Ubah Kode EA:**
   - Jika folder instalasi MT5 berada di `D:\MT5` dan dijalankan dengan shortcut berargumen `/portable`, maka folder datanya ikut berpindah ke `D:\MT5\MQL5\Files\`.
   - File sinyal otomatis dibuat di `D:\MT5\MQL5\Files\sinyal.txt`, lalu cukup arahkan aplikasi Python ke path tersebut.

3. **Modifikasi Kode EA dengan `FILE_COMMON` — Tanpa DLL:**
   - Jika menginginkan satu lokasi tetap untuk semua terminal MT5 di PC yang sama (tanpa mencari ID terminal), `FileOpen()` di `NonAuto_Akun2.mq5` dapat ditambah flag `FILE_COMMON` agar selalu menulis ke:
     `%APPDATA%\MetaQuotes\Terminal\Common\Files\sinyal.txt`

4. **Modifikasi Kode EA dengan Windows API (`kernel32.dll`) — Path Bebas Penuh:**
   - Untuk menulis langsung ke path drive mana pun (mis. `D:\MT5\sinyal.txt`) tanpa folder junction, `NonAuto_Akun2.mq5` dapat dimodifikasi untuk memanggil `CreateFileW`, `WriteFile`, dan `CloseHandle` dari `kernel32.dll`.
   - Wajib mengaktifkan **Allow DLL imports** pada `Tools → Options → Expert Advisors` dan pada properti EA. Izin DLL ini terpisah dari tombol **Algo Trading**, sehingga tetap bekerja meskipun Algo Trading **NONAKTIF**.

---

## 6. Kalibrasi Koordinat Tetap (`LOT`, `BUY`, `SELL`, `CLOSE`)

Sebelum kalibrasi, **atur posisi dan ukuran jendela MT5 terlebih dahulu** (sebaiknya dalam kondisi *Maximize* atau tata letak tetap yang tidak akan Anda geser lagi).

1. Pastikan panel **One Click Trading** (`Alt + T`) terlihat jelas pada chart.
2. Untuk setiap titik berikut di Python Executor, klik tombol **`Set Koordinat`**, lalu segera arahkan ujung kursor mouse tepat ke tengah tombol target di MT5 selama hitung mundur **3 detik**:
   - **`LOT`** → arahkan ke **kotak angka input Lot** di tengah panel One Click Trading.
   - **`BUY`** → arahkan ke **tombol BUY** pada panel One Click Trading.
   - **`SELL`** → arahkan ke **tombol SELL** pada panel One Click Trading.
   - **`CLOSE`** → arahkan ke **tombol `×` (tutup posisi)** pada baris posisi paling atas di tab **Toolbox → Trade** (`Ctrl + T`), atau tombol *Close All* pada panel utilitas chart jika Anda memakainya.
3. Saat hitung mundur selesai, koordinat `(X, Y)` otomatis disimpan ke `config.json`.

> **Catatan tentang tombol `CLOSE` saat ada beberapa posisi Martingale (Mode `CLOSE_START` / `CLOSE_STOP`):**
> Dengan `InpCloseModeStartStop = true` (default):
> 1. Begitu syarat tutup terpenuhi, EA mengirim **`CLOSE_START,0`**, menahan entry/martingale baru, dan mengaktifkan timer `100ms`.
> 2. Python mengklik titik `×` pada baris posisi ke-1 tab Trade berulang kali dengan jeda `close_click_interval_sec` (`0.35` detik di `config.json`) sampai menerima **`CLOSE_STOP,0`** (dengan batas pengaman `max_close_clicks = 20` atau `max_close_duration_sec = 15.0` detik).
> 3. Begitu seluruh posisi di MT5 kosong (`totalPositions == 0`), timer `100ms` EA langsung menulis **`CLOSE_STOP,0`** dan baru mengizinkan transaksi berikutnya setelah `CLOSE_STOP` selesai diproses.
> *(Jika Anda memakai tombol Close All 1-klik di chart, ubah `InpCloseModeStartStop = false` dan `InpCloseBeruntun = false`, atau set `max_close_clicks = 1`).*

---

## 7. Uji Coba & Menjalankan Eksekutor

### Tahap 1 — Uji Gerak Tanpa Klik (Aman)
1. Centang **`Mode Aman (Hover)`**.
2. Klik **`Uji`** pada tiap baris (`LOT`, `BUY`, `SELL`, `CLOSE`) atau klik **`Uji BUY (Lot+Buy)`**, **`Uji SELL (Lot+Sell)`**, dan **`Uji CLOSE`** (kolom `Close:` dapat diisi `1`, `3`, dst. untuk menguji jumlah klik beruntun).
3. Pastikan kursor mouse bergerak halus tepat ke masing-masing tombol di MT5 tanpa salah posisi.

### Tahap 2 — Uji Klik di Akun Demo
1. Pastikan Anda berada di **Akun Demo**.
2. Hapus centang **`Mode Aman (Hover)`**, isi `Lot Uji` misalnya `0.01` dan `Close:` misalnya `1` (atau `2` jika ingin uji klik beruntun).
3. Klik **`Uji BUY (Lot+Buy)`** dan periksa apakah kolom lot MT5 terisi `0.01` dan order BUY terbuka.
4. Klik **`Uji CLOSE`** untuk memastikan posisi di tab Trade berhasil tertutup.

### Tahap 3 — Mulai Pemantauan Otomatis
1. Klik tombol **`START PEMANTAUAN (200ms)`**.
2. Status di kanan atas berubah menjadi hijau **`RUNNING`**.
3. Atur posisi jendela mini executor di sudut layar yang tidak menutupi panel One Click Trading maupun tombol Close MT5. Anda dapat mengatur checkbox **`Always on Top`** dan slider **`Transparansi`** sesuai kenyamanan.

---

## 8. Pengaman Darurat (`FAILSAFE`) & Hal Penting

- **`pyautogui.FAILSAFE = True` selalu aktif**: Jika suatu saat mouse bergerak tidak sesuai keinginan, **geser kursor mouse secepatnya ke pojok kiri-atas layar `(0, 0)`**. Eksekusi klik akan dibatalkan seketika dan pemantauan otomatis berubah menjadi **`PAUSED`**.
- **Jangan geser/ubah ukuran jendela MT5** setelah kalibrasi. Jika terpaksa mengubah tata letak MT5, lakukan kalibrasi ulang sebelum klik `START`.
- **Jangan tutup jendela MT5 dengan aplikasi lain** di area tombol `LOT`, `BUY`, `SELL`, atau `CLOSE`.
- **Jika menjalankan lebih dari 1 chart**, bedakan `InpSignalFile` pada masing-masing chart (atau jalankan 1 instance executor per chart/folder) agar sinyal antar simbol tidak tertukar.

---

## 9. Mengganti Logika Analisa Sinyal

Jika suatu saat Anda ingin mengganti strategi analisa (misalnya menjadi persilangan 2 Moving Average, RSI, atau strategi lain):
1. Buka `ea/NonAuto_Akun2.mq5`.
2. Ubah logika di fungsi **`EvaluasiAnalisaEntry(...)`** (atau di dalam `OnTick()`).
3. Tetap panggil **`KirimSinyal("BUY", lot)`**, **`KirimSinyal("SELL", lot)`**, atau **`KirimSinyal("CLOSE", 0)`** — seluruh mekanisme penulisan file, anti-spam per candle, dan eksekutor klik Python akan langsung bekerja tanpa perlu diubah.
4. Compile ulang di MetaEditor.

---

## 10. Menjalankan di Linux VPS + GUI (Wine + X11 / TigerVNC)

Sistem ini juga dapat dijalankan di **Linux VPS** asalkan memakai sesi **X11 (Xorg / TigerVNC / Xvfb)** — **bukan Wayland**, karena Wayland memblokir pembacaan posisi kursor dan klik mouse dari aplikasi lain.

1. **Siapkan Desktop Ringan X11 & VNC (Ubuntu/Debian):**
   ```bash
   sudo apt update
   sudo apt install -y xfce4 xfce4-goodies tigervnc-standalone-server \
     wine winetricks python3 python3-venv python3-tk python3-dev python3-xlib scrot xclip
   winetricks corefonts
   ```
   - Jalankan sesi VNC beresolusi tetap (mis. `1600x900`) agar koordinat tidak berubah saat Anda menutup VNC viewer.
   - Matikan *screensaver* & *power sleep* (`xset s off -dpms`) agar layar tidak pernah terkunci.
2. **Pasang MT5 di Wine:**
   - Install MT5 (`wine mt5setup.exe`), salin `NonAuto_Akun2.ex5` ke folder `MQL5/Experts/` di dalam Wine prefix, aktifkan **One Click Trading** (`Alt + T`), dan **Maximize** jendela MT5.
3. **Jalankan Python Executor:**
   ```bash
   chmod +x start_linux.sh
   ./start_linux.sh
   ```
   - Klik **`Auto MT5`**: pada Linux, aplikasi otomatis memindai folder Wine (`~/.wine`, `~/.mt5`, Bottles, PlayOnLinux, dan `WINEPREFIX`).
   - Lakukan **kalibrasi ulang koordinat** (`LOT`, `BUY`, `SELL`, `CLOSE`) di layar VNC Linux (jangan memakai `config.json` koordinat Windows).
   - Jika fokus kotak Lot di Wine terasa lambat, naikkan `click_delay_sec` di `config.json` menjadi `0.15`.

---

## 11. Troubleshooting

| Gejala | Penyebab & Solusi |
| --- | --- |
| Log menampilkan `PermissionError` | Terjadi saat Python membaca tepat di milidetik MT5 sedang menulis `sinyal.txt`. Kondisi ini normal; aplikasi otomatis mencoba ulang `200ms` berikutnya. |
| Klik mouse meleset beberapa puluh pixel | Pastikan skala tampilan Windows tidak berubah setelah kalibrasi dan MT5 tidak digeser. `main.py` sudah mengaktifkan Per-Monitor DPI Awareness agar koordinat selalu 1:1. |
| Lot di MT5 berubah menjadi angka aneh (mis. `0.010.05`) | Pastikan titik koordinat `LOT` tepat di dalam kotak angka input One Click Trading agar fokus dan `Ctrl+A` → `Backspace` membersihkan nilai lama sebelum mengetik nilai baru. |
| EA tidak memicu Martingale / Close dan terus mengirim `SELL,0.01` / `BUY,0.01` | EA tidak membaca posisi terbuka karena filter Magic Number aktif (`InpPantauSemuaPosisi = false` atau versi lama masih memakai `InpFilterMagic = true` dengan `InpMagicNumber != 0` yang tersimpan di chart). Pastikan **`InpPantauSemuaPosisi = true`** dan cek panel info grafik memastikan `Jml Transaksi` terbaca `> 0`. Catatan tambahan: Close WPR hanya aktif jika grup posisi sedang dalam keadaan **profit > 0** dan `InpMartingale` × `InpLot` ≥ `lotStep`. |
| Tombol `START` memunculkan peringatan *Path Sinyal Kosong* | Hubungkan path `MQL5\Files\sinyal.txt` terlebih dahulu lewat **`Auto MT5`** atau **`Pilih Folder`**. |
| Aplikasi ditutup paksa / PC sleep | Nonaktifkan *Sleep/Screen Lock* pada Windows VPS/PC saat sistem dijalankan agar MT5 dan area layar tetap aktif. |
