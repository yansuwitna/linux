# Sistem Semi-Otomatis MT5 Non-Auto (Adopsi `akun2.mq5`)

Proyek ini memisahkan **analisa sinyal** di MetaTrader 5 (tanpa mengaktifkan **Algo Trading** dan tanpa memanggil `OrderSend()`) dari **eksekusi transaksi** yang dijalankan oleh aplikasi Python GUI Automation berbasis klik mouse di koordinat tetap `(X, Y)` (tanpa deteksi gambar / `locateOnScreen`).

---

## Struktur Proyek

```text
non-auto/
├── ea/
│   ├── NonAuto_Akun2.mq5       # EA analisa (adopsi logika & proses akun2.mq5)
│   └── NonAuto_Akun2.ex5       # Hasil kompilasi MetaEditor64 (siap pakai)
├── python_executor/
│   ├── __init__.py
│   ├── main.py                 # Entry point + Windows DPI awareness
│   ├── gui_app.py              # GUI mengambang (Always on Top & transparan)
│   ├── monitor.py              # Thread pemantau sinyal.txt tiap 200ms
│   ├── executor.py             # Penggerak kursor halus (easeOutQuad) & klik
│   └── config_manager.py       # Baca/tulis config.json & auto-deteksi MT5
├── config.json                 # Koordinat (LOT, BUY, SELL, CLOSE) & path sinyal
├── requirements.txt            # Dependensi Python (pyautogui)
├── start_executor.bat          # Shortcut klik ganda di Windows
└── README.md                   # Panduan ini
```

---

## 1. Cara Kerja Analisa EA (`NonAuto_Akun2.mq5`)

EA ini mengadopsi penuh logika analisa dan alur proses dari `akun2.mq5`, tetapi mengganti seluruh panggilan `OrderSend()` / `CTrade` dengan fungsi `KirimSinyal(string aksi, double lot)` yang menulis ke file `MQL5\Files\sinyal.txt`.

### Alur Analisa & Proses yang Diadopsi
1. **Indikator**:
   - **Bollinger Bands** (`InpBBPeriod = 20`, `InpBBDeviation = 2.0`).
   - **Williams' %R** (`InpWPRPeriod = 14`, batas atas `-20.0`, batas bawah `-80.0`).
2. **Entry Awal** (saat belum ada posisi terbuka):
   - Ambang 3/4 band dari garis tengah (`middleBB`) ke garis atas/bawah.
   - `SELL` jika `Bid > sellThreshold && WPR > InpWPRUpper`.
   - `BUY` jika `Ask < buyThreshold && WPR < InpWPRLower`.
   - Mendukung `InpReverseSignal` untuk membalik arah sinyal.
   - Anda dapat mengganti logika ini dengan mudah di fungsi `EvaluasiAnalisaEntry()` pada `NonAuto_Akun2.mq5`.
3. **Averaging / Martingale**:
   - Mengukur jarak poin dari posisi open terakhir (`InpJarakTransaksi * InpPengaliJarak^(jumlah-1)`).
   - Menghitung lot berikutnya (`InpLot * InpMartingale^jumlah`), dinormalisasi ke aturan broker.
4. **Penutupan (Close)**:
   - **Close All % Modal**: jika total profit berjalan >= `InpModal * InpPersentaseKeuntungan / 100`, mengirim sinyal `CLOSE,0` dan menunggu candle baru (`InpTungguCandleBaru`) sebelum entry ulang.
   - **Close WPR**: jika grup `BUY`/`SELL` dalam keadaan profit dan WPR menyentuh batas berlawanan, mengirim `CLOSE,0`.
5. **Tracking Posisi One Click Trading**:
   - Order yang dibuka lewat klik mouse One Click Trading MT5 memiliki **Magic Number = `0`**.
   - Secara default `InpFilterMagic = true` dan `InpMagicNumber = 0`, sehingga EA otomatis membaca posisi yang dibuka oleh eksekutor Python tanpa bentrok dengan EA lain.
6. **Proteksi Anti-Spam di `KirimSinyal(string aksi, double lot)`**:
   - Format penulisan: `AKSI,LOT` (contoh: `BUY,0.05`, `SELL,0.02`, `CLOSE,0`).
   - Ditulis dengan flag `FILE_ANSI` agar bersih tanpa karakter BOM UTF-16.
   - Proteksi **1x per candle** untuk entry/martingale (`InpSatuSinyalPerCandle = true`), cooldown waktu (`InpCooldownDetik = 5`), serta tidak menimpa sinyal entry yang belum sempat dibaca Python.

---

## 2. Instalasi Python Executor (Windows)

Pastikan Python 3.10+ (disarankan 3.12 / 3.14) sudah terpasang dengan dukungan `tkinter`.

### Opsi A — Menggunakan `.venv` yang sudah disiapkan (jika tersedia)
Klik ganda **`start_executor.bat`**.

### Opsi B — Instalasi manual
Buka Command Prompt / PowerShell di folder `non-auto`:
```bat
pip install -r requirements.txt
python python_executor\main.py
```

---

## 3. Memasang EA di MetaTrader 5 (Algo Trading Tetap OFF)

1. Buka MetaTrader 5 → klik **File → Open Data Folder**.
2. Masuk ke folder **`MQL5\Experts\`**.
3. Salin `ea\NonAuto_Akun2.mq5` (dan/atau `ea\NonAuto_Akun2.ex5`) ke `MQL5\Experts\`.
4. Jika menyalin `.mq5`, buka di **MetaEditor** lalu klik **Compile** (hasilnya 0 errors, 0 warnings).
5. Di MT5, klik kanan **Navigator → Expert Advisors → Refresh**.
6. Biarkan tombol **Algo Trading** dalam keadaan **NONAKTIF (Merah)**.
7. Drag `NonAuto_Akun2` ke chart yang diinginkan.
8. Aktifkan panel **One Click Trading** di chart dengan menekan **`Alt + T`** (pastikan Anda sudah menyetujui disclaimer One Click Trading MT5 terlebih dahulu).

---

## 4. Cara Menghubungkan Path `MQL5\Files\sinyal.txt`

EA menulis file ke folder `MQL5\Files\` milik masing-masing terminal MT5. Agar Python membaca file yang tepat:

### Cara Termudah (Otomatis)
1. Jalankan aplikasi Python (`start_executor.bat`).
2. Klik tombol **`Auto MT5`** pada bagian *Lokasi File Sinyal*.
3. Jika Anda memiliki lebih dari 1 instalasi MT5, pilih folder terminal yang sedang aktif lalu klik **Gunakan Path Ini**.

### Cara Manual (Jika Auto MT5 Tidak Menemukan / Portable Mode)
1. Di MetaTrader 5, cek tab **Experts** pada jendela **Toolbox** (`Ctrl + T`). Saat EA dipasang, EA langsung mencetak baris:
   ```text
   Path File Sinyal: C:\Users\<NamaUser>\AppData\Roaming\MetaQuotes\Terminal\<ID_TERMINAL>\MQL5\Files\sinyal.txt
   ```
   *(Atau di MT5 klik **File → Open Data Folder**, buka folder `MQL5\Files`, lalu salin alamat folder dari Address Bar Windows Explorer).*
2. Di aplikasi Python Executor, klik **`Pilih Folder`**, arahkan ke folder `MQL5\Files` tersebut (aplikasi otomatis menambahkan `\sinyal.txt`), atau tempel path lengkapnya ke kolom input lalu klik **`Simpan`**.

---

## 5. Kalibrasi Koordinat & Uji Coba

> **Penting**: Pastikan jendela MT5 tidak dipindahkan/di-resize setelah kalibrasi karena eksekutor menggunakan koordinat layar `(X, Y)` tetap.

1. Atur tampilan MT5 sehingga terlihat jelas:
   - Panel **One Click Trading** (`Alt + T`): kotak **LOT**, tombol **BUY**, dan tombol **SELL**.
   - Tombol **CLOSE**: arahkan ke tombol **`×` (Close)** pada baris posisi pertama di tab **Toolbox → Trade** (`Ctrl + T`), atau tombol *Close All* pada panel chart Anda.
     *(Catatan: pada baris pertama tab Trade, jika posisi ke-1 ditutup, posisi ke-2 otomatis naik ke koordinat yang sama, dan EA akan mengirim ulang `CLOSE,0` setelah cooldown jika masih ada sisa posisi Martingale).*
2. Di Python Executor, klik **`Set Koordinat`** pada baris **`LOT`**, lalu segera arahkan kursor mouse tepat ke tengah kotak input Lot di MT5 selama hitung mundur **3 detik**. Koordinat otomatis tersimpan ke `config.json`.
3. Ulangi langkah yang sama untuk **`BUY`**, **`SELL`**, dan **`CLOSE`**.
4. **Uji Aman Terlebih Dahulu**:
   - Centang **`Mode Aman (Hover saja)`**.
   - Klik **`Uji BUY (Lot+Buy)`**, **`Uji SELL (Lot+Sell)`**, dan **`Uji CLOSE`** untuk memastikan kursor bergerak halus menuju titik yang tepat tanpa melakukan klik sungguhan.
5. Jika posisi kursor sudah akurat, hapus centang *Mode Aman* bila ingin uji klik asli (sebaiknya di **Akun Demo** terlebih dahulu), lalu klik **`START PEMANTAUAN (200ms)`**.

---

## 6. Pengaman Darurat (FAILSAFE)

- `pyautogui.FAILSAFE = True` selalu aktif.
- Jika mouse bergerak tidak terkendali atau ingin menghentikan eksekusi seketika, **geser kursor mouse secepatnya ke pojok kiri-atas layar `(0, 0)`**.
- Eksekutor akan langsung berhenti dan pemantauan sinyal otomatis berubah menjadi **PAUSED**.
