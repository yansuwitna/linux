# Panduan Menerapkan Website ke Hosting

Aplikasi ini adalah **Next.js + SQLite**, sehingga membutuhkan:

- **Node.js** yang berjalan terus (bukan hosting statis)
- **Penyimpanan permanen** untuk file database `reports.db`

Karena itu, pilihan yang disarankan adalah **VPS** (Ubuntu) atau hosting Node.js
yang mendukung proses panjang dan disk permanen.

> **Penting:** Vercel, Netlify, dan GitHub Pages **tidak cocok** untuk SQLite
> lokal karena filesystem-nya sementara/ephemeral. Database akan hilang saat
> redeploy. Jika ingin memakai Vercel, database harus dipindah ke layanan
> eksternal seperti Turso/PostgreSQL (perlu perubahan kode).

---

## 1. Pilihan Hosting

| Jenis Hosting | Cocok? | Catatan |
| --- | --- | --- |
| VPS Ubuntu (Rekomendasi) | Ya | Kontrol penuh, SQLite aman, bisa domain + HTTPS |
| cPanel/Plesk dengan Node.js | Kadang | Harus mendukung Node 20+ dan proses persisten |
| Railway / Render / Fly.io | Ya | Wajib pasang **persistent volume/disk** untuk SQLite |
| Vercel / Netlify / GitHub Pages | Tidak | Filesystem sementara, SQLite hilang |
| Shared hosting PHP murni | Tidak | Tidak bisa menjalankan Next.js |

Panduan utama di bawah memakai **VPS Ubuntu 22.04/24.04**.

---

## 2. Persiapan VPS

### 2.1 Arahkan domain

Buat DNS record di provider domain:

| Tipe | Nama | Nilai |
| --- | --- | --- |
| A | `monitor` (subdomain) | IP publik VPS |

Hasilnya: `https://monitor.domain-anda.com`.

Tunggu propagasi DNS (beberapa menit sampai 24 jam).

### 2.2 Masuk ke VPS dan instal kebutuhan

```bash
ssh user@IP_VPS

sudo apt update && sudo apt upgrade -y
sudo apt install -y curl git nginx sqlite3 build-essential python3

# Node.js 22 LTS
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs

node -v   # minimal v20
npm -v
```

---

## 3. Upload Aplikasi

### Opsi A — lewat Git (disarankan)

```bash
sudo mkdir -p /var/www/monitor-website
sudo chown -R $USER:$USER /var/www/monitor-website

git clone <URL-REPO-ANDA> /tmp/repo
cp -r /tmp/repo/MQ5/monitoring/website/* /var/www/monitor-website/
```

### Opsi B — dari Windows dengan SCP/WinSCP

Dari folder proyek di Windows:

```powershell
scp -r .\MQ5\monitoring\website\* user@IP_VPS:/var/www/monitor-website/
```

Jangan ikutkan folder `node_modules`, `.next`, `data`, dan file `.env` dari
komputer lokal.

### 3.1 Instal dependensi dan konfigurasi

```bash
cd /var/www/monitor-website
npm ci

cp .env.example .env
nano .env
```

Isi `.env`:

```env
# Gunakan API key yang kuat agar hanya EA Anda yang bisa mengirim data
API_KEY=ganti-dengan-kunci-rahasia-panjang

# Kunci tombol Hapus Semua Data (default memakai API_KEY)
RESET_KEY=ganti-dengan-kunci-reset

# Lokasi database permanen
DATABASE_PATH=/var/www/monitor-website/data/reports.db
```

> Jika `npm ci` gagal saat membangun `better-sqlite3`, jalankan:
>
> ```bash
> sudo apt install -y build-essential python3
> npm rebuild better-sqlite3
> ```

### 3.2 Build dan tes

```bash
npm run build
npm start
```

Buka dari VPS:

```bash
curl http://127.0.0.1:3000/api/reports
```

Jika muncul JSON `{"ok":true,...}`, aplikasi berjalan. Hentikan dengan
`Ctrl+C`, lalu lanjut ke PM2.

---

## 4. Jalankan Otomatis dengan PM2

```bash
sudo npm install -g pm2
```

Buat file `ecosystem.config.js` di `/var/www/monitor-website` (file ini sudah
tersedia di folder proyek, sesuaikan bila perlu):

```js
module.exports = {
  apps: [
    {
      name: 'monitor-website',
      cwd: '/var/www/monitor-website',
      script: 'node_modules/next/dist/bin/next',
      args: 'start -H 127.0.0.1 -p 3000',
      interpreter: 'node',
      env: { NODE_ENV: 'production' },
      max_memory_restart: '512M',
      autorestart: true,
    },
  ],
};
```

Jalankan:

```bash
pm2 start ecosystem.config.js
pm2 save
pm2 startup
```

Jalankan perintah `sudo` yang muncul dari `pm2 startup`, lalu cek:

```bash
pm2 status
pm2 logs monitor-website
```

Aplikasi hanya mendengarkan di `127.0.0.1:3000`, sehingga tidak bisa diakses
langsung dari internet. Akses publik lewat Nginx.

---

## 5. Nginx sebagai Reverse Proxy

Buat file `/etc/nginx/sites-available/monitor-website`:

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name monitor.domain-anda.com;

    client_max_body_size 2m;

    # SSE: update data langsung dari EA tanpa buffering proxy
    location /api/events {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Connection "";
        proxy_buffering off;
        proxy_cache off;
        proxy_read_timeout 1h;
    }

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 60s;
    }
}
```

Aktifkan:

```bash
sudo ln -s /etc/nginx/sites-available/monitor-website /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl reload nginx
```

> **SSE:** endpoint `/api/events` harus tanpa buffering Nginx (`proxy_buffering
> off`). Jika memakai Cloudflare Tunnel, tidak perlu aturan tambahan karena
> tunnel meneruskan koneksi secara langsung. Pastikan hanya ada **satu instance**
> PM2 agar event realtime sampai ke semua browser.

Tes di browser: `http://monitor.domain-anda.com`.

---

## 6. HTTPS Gratis dengan Let's Encrypt

```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d monitor.domain-anda.com
```

Pilih opsi **redirect HTTP ke HTTPS**. Perpanjangan sertifikat otomatis
diatur oleh systemd timer Certbot.

Tes:

```bash
curl https://monitor.domain-anda.com/api/reports
```

---

## 7. Firewall

```bash
sudo ufw allow OpenSSH
sudo ufw allow 'Nginx Full'
sudo ufw enable
sudo ufw status
```

Jangan buka port `3000` ke publik. Cukup port 80/443 dan SSH.

---

## 8. Hubungkan EA MetaTrader 5

1. Di MT5: **Tools → Options → Expert Advisors**.
2. Centang **Allow WebRequest for listed URL**.
3. Tambahkan:
   ```text
   https://monitor.domain-anda.com
   ```
4. Pada input EA:
   ```text
   InpWebsiteUrl = https://monitor.domain-anda.com/api/reports
   InpWebsiteKey = API_KEY yang sama dengan file .env
   ```
5. Aktifkan **Algo Trading**, lalu lakukan **CLOSE ALL** untuk tes.

Jika berhasil, log EA menampilkan:

```text
Website: laporan close all terkirim (...)
```

Data akan muncul di website, termasuk tabel **Informasi Input** yang berisi
semua nilai input EA saat laporan dikirim.

> **Catatan HTTPS:** Sertifikat Let's Encrypt harus valid dan tidak kedaluwarsa.
> WebRequest MT5 akan menolak sertifikat yang tidak valid.

---

## 9. Backup Database SQLite

Database berada di:

```text
/var/www/monitor-website/data/reports.db
```

Backup aman menggunakan perintah `.backup` (tidak perlu mematikan aplikasi):

```bash
mkdir -p /var/www/monitor-website/backups

sqlite3 /var/www/monitor-website/data/reports.db \
  ".backup '/var/www/monitor-website/backups/reports-$(date +%F-%H%M).db'"
```

Jadwalkan setiap hari pukul 02:00:

```bash
crontab -e
```

Tambahkan:

```cron
0 2 * * * sqlite3 /var/www/monitor-website/data/reports.db ".backup '/var/www/monitor-website/backups/reports-$(date +\%F).db'" >/dev/null 2>&1
```

Simpan backup juga ke komputer lain / object storage secara berkala.

---

## 10. Update Aplikasi

```bash
cd /var/www/monitor-website
git pull                # atau upload ulang file terbaru
npm ci
npm run build
pm2 restart monitor-website
pm2 save
```

Jika ada perubahan skema database, aplikasi menambahkan kolom yang belum ada
secara otomatis saat start (migrasi idempoten).

---

## 11. Alternatif: Railway / Render / Fly.io

Langkah umum:

1. Hubungkan repository ke platform.
2. Build command: `npm ci && npm run build`
3. Start command: `npm start`
4. Tambahkan **persistent volume/disk** dan mount, misalnya di `/data`.
5. Set environment variable:
   ```env
   API_KEY=kunci-rahasia
   DATABASE_PATH=/data/reports.db
   ```
6. Pastikan platform meneruskan `PORT` atau set port aplikasi sesuai kebutuhan.
7. Tambahkan domain dan HTTPS dari dashboard platform.
8. Whitelist domain HTTPS tersebut di MT5.

> Tanpa persistent volume, database SQLite akan hilang setiap redeploy/restart.
> Ini penyebab paling umum data "hilang" di platform PaaS.

---

## 12. Alternatif: cPanel dengan Node.js

Gunakan hanya jika hosting menyediakan menu **Setup Node.js App** (biasanya
CloudLinux) dengan Node.js 20+.

1. Upload aplikasi ke folder domain/subdomain.
2. Buat aplikasi Node.js dari cPanel, pilih Node.js 20+.
3. Set application root ke folder website.
4. Jalankan `npm ci` dan `npm run build` lewat Terminal cPanel.
5. Start command: `npm start` (atau sesuai dokumentasi hosting).
6. Pastikan proses Node berjalan terus dan folder `data` dapat ditulis.
7. Arahkan subdomain ke aplikasi Node tersebut.

Jika hosting tidak menyediakan proses Node persisten, gunakan VPS.

---

## 13. Troubleshooting Hosting

| Gejala | Penyebab dan solusi |
| --- | --- |
| Halaman 502 Bad Gateway | Aplikasi Next mati. Cek `pm2 status` dan `pm2 logs monitor-website`; pastikan port 3000 benar. |
| `SQLITE_CANTOPEN` | Folder `data` tidak ada/tidak bisa ditulis. Cek permission dan `DATABASE_PATH`. |
| `SQLITE_BUSY` | Ada lebih dari satu proses memakai database yang sama. Jalankan satu instance PM2 saja. |
| Data hilang setelah deploy | SQLite disimpan di filesystem sementara. Gunakan volume permanen. |
| EA `err=4014` | URL belum di-whitelist di **Allow WebRequest for listed URL**. |
| HTTP 401 | `InpWebsiteKey` di EA tidak sama dengan `API_KEY` di `.env`. |
| HTTP 400 | Body laporan tidak lengkap/angka tidak valid. |
| Build gagal mengambil font Poppins | Build `next/font/google` butuh akses internet ke Google Fonts. Pastikan VPS bisa mengakses internet saat build. |
| HTTPS error di EA | Sertifikat SSL tidak valid/kedaluwarsa. Perbarui dengan `sudo certbot renew`. |
| Website lambat / memory naik | Cek `pm2 monit`; atur `max_memory_restart` di PM2. |
| Database membesar | Backup lalu bersihkan data lama: `sqlite3 data/reports.db "DELETE FROM close_reports WHERE received_at < date('now','-1 year');"` lalu `VACUUM;`. |

---

## 14. Checklist Go-Live

- [ ] Domain/subdomain mengarah ke VPS
- [ ] `npm ci` dan `npm run build` berhasil
- [ ] `DATABASE_PATH` menunjuk ke folder permanen
- [ ] `API_KEY` diisi dan kuat
- [ ] `RESET_KEY` diisi dan disimpan di tempat aman
- [ ] Backup database dibuat sebelum memakai tombol reset
- [ ] PM2 berjalan dan `pm2 save` + `pm2 startup` aktif
- [ ] Nginx reverse proxy berfungsi
- [ ] HTTPS Let's Encrypt aktif
- [ ] Firewall hanya membuka 22, 80, 443
- [ ] URL HTTPS di-whitelist di MT5
- [ ] `InpWebsiteUrl` dan `InpWebsiteKey` benar
- [ ] Tes CLOSE ALL berhasil dan data muncul
- [ ] Backup database terjadwal
