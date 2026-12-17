```bash
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# RESET TOTAL + INSTALASI LXDE + TIGERVNC + NOVNC
# Debian LXC
#
# User       : pesan
# Desktop    : LXDE
# VNC        : 5901
# noVNC      : 6081
#
# Jalankan:
# chmod +x pesan-lxc-vnc.sh
# ./pesan-lxc-vnc.sh
# ==========================================================

USER_NAME="pesan"
HOME_DIR="/home/pesan"

VNC_PORT="5901"
NOVNC_PORT="6081"

# ----------------------------------------------------------
# ERROR HANDLER
# ----------------------------------------------------------

trap '
echo
echo "[ERROR] Instalasi gagal pada baris ${LINENO}."
echo "Silakan periksa pesan error di atas."
exit 1
' ERR

# ----------------------------------------------------------
# CEK ROOT
# ----------------------------------------------------------

if [[ "$EUID" -ne 0 ]]; then
    echo "Jalankan sebagai root:"
    echo "bash pesan-lxc-vnc.sh"
    exit 1
fi

# ----------------------------------------------------------
# CEK TERMINAL
# ----------------------------------------------------------

if [[ ! -c /dev/tty ]]; then
    echo "[ERROR] Terminal interaktif tidak ditemukan."
    echo "Jalankan script langsung dari terminal SSH atau console LXC."
    exit 1
fi

# Buka terminal khusus untuk seluruh input pengguna.
# Tidak bergantung pada stdin script.
if ! exec 3<>/dev/tty; then
    echo "[ERROR] Tidak dapat membuka /dev/tty."
    exit 1
fi

# ----------------------------------------------------------
# HEADER
# ----------------------------------------------------------

echo
echo "=================================================="
echo " RESET TOTAL LXDE + TIGERVNC + NOVNC"
echo "=================================================="
echo
echo "Informasi jaringan:"
ip -brief address || true

echo
echo "Konfigurasi:"
echo "User       : pesan"
echo "Desktop    : LXDE"
echo "VNC Port   : 5901"
echo "noVNC Port : 6081"
echo

# ----------------------------------------------------------
# INPUT PASSWORD
# ----------------------------------------------------------

echo "Masukkan password baru akun Linux dan VNC pesan."
echo "Minimal 6 karakter."
echo

while true; do

    printf "Password baru: " >&3
    IFS= read -r -s PASSWORD1 <&3 || {
        echo
        echo "[ERROR] Gagal membaca password dari terminal."
        exit 1
    }
    echo >&3

    printf "Ulangi password: " >&3
    IFS= read -r -s PASSWORD2 <&3 || {
        echo
        echo "[ERROR] Gagal membaca konfirmasi password."
        exit 1
    }
    echo >&3

    if [[ -z "$PASSWORD1" ]]; then
        echo "Password tidak boleh kosong."

    elif [[ ${#PASSWORD1} -lt 6 ]]; then
        echo "Password minimal 6 karakter."

    elif [[ "$PASSWORD1" != "$PASSWORD2" ]]; then
        echo "Password tidak sama."

    else
        echo "Password berhasil diterima."
        break
    fi
done

# ----------------------------------------------------------
# KONFIRMASI RESET
# ----------------------------------------------------------

echo
echo "=================================================="
echo " PERINGATAN RESET TOTAL"
echo "=================================================="
echo
echo "Akun pesan akan dihapus dan dibuat ulang."
echo "Seluruh isi /home/pesan akan dihapus."
echo "Service VNC dan noVNC lama akan dihapus."
echo
echo "Pastikan tidak ada data penting."
echo

printf "Ketik RESET untuk melanjutkan: " >&3
IFS= read -r CONFIRM <&3 || {
    echo
    echo "[ERROR] Konfirmasi tidak terbaca."
    exit 1
}

if [[ "$CONFIRM" != "RESET" ]]; then
    echo "Instalasi dibatalkan."
    unset PASSWORD1 PASSWORD2
    exit 0
fi

# ----------------------------------------------------------
# [1/9] UPDATE DAN INSTALL PAKET
# ----------------------------------------------------------

echo
echo "[1/9] Memperbarui daftar paket..."

export DEBIAN_FRONTEND=noninteractive

apt-get update

echo
echo "[2/9] Menginstal paket kebutuhan..."

apt-get install --no-install-recommends -y \
    sudo \
    curl \
    wget \
    ca-certificates \
    dbus-x11 \
    xauth \
    x11-xserver-utils \
    lxterminal \
    lxde-core \
    tigervnc-standalone-server \
    tigervnc-tools \
    novnc \
    websockify \
    haveged \
    psmisc

# ----------------------------------------------------------
# [3/9] STOP SERVICE LAMA
# ----------------------------------------------------------

echo
echo "[3/9] Menghentikan service lama..."

systemctl disable --now novnc-pesan.service 2>/dev/null || true
systemctl disable --now vncserver-pesan.service 2>/dev/null || true

# Hentikan proses milik user lama.
if id "$USER_NAME" >/dev/null 2>&1; then
    loginctl terminate-user "$USER_NAME" 2>/dev/null || true
    pkill -KILL -u "$USER_NAME" 2>/dev/null || true
fi

# Hentikan proses yang menggunakan port khusus ini.
fuser -k "${VNC_PORT}/tcp" 2>/dev/null || true
fuser -k "${NOVNC_PORT}/tcp" 2>/dev/null || true

sleep 2

# ----------------------------------------------------------
# [4/9] HAPUS KONFIGURASI LAMA
# ----------------------------------------------------------

echo
echo "[4/9] Menghapus konfigurasi dan akun lama..."

rm -f /etc/systemd/system/vncserver-pesan.service
rm -f /etc/systemd/system/novnc-pesan.service

systemctl daemon-reload
systemctl reset-failed 2>/dev/null || true

# Hapus akun lama beserta home directory.
if id "$USER_NAME" >/dev/null 2>&1; then
    userdel -r -f "$USER_NAME"
fi

# Pastikan sisa direktori terhapus.
rm -rf "$HOME_DIR"

# Bersihkan display X lama.
rm -f /tmp/.X1-lock
rm -f /tmp/.X11-unix/X1

# ----------------------------------------------------------
# [5/9] MEMBUAT USER BARU
# ----------------------------------------------------------

echo
echo "[5/9] Membuat akun Linux pesan..."

useradd --create-home --shell /bin/bash "$USER_NAME"

printf '%s:%s\n' "$USER_NAME" "$PASSWORD1" | chpasswd

usermod -aG sudo "$USER_NAME"

mkdir -p "$HOME_DIR/.config/tigervnc"

chown -R pesan:pesan "$HOME_DIR"
chmod 700 "$HOME_DIR"

# ----------------------------------------------------------
# [6/9] KONFIGURASI TIGERVNC
# ----------------------------------------------------------

echo
echo "[6/9] Membuat konfigurasi TigerVNC..."

# Membuat password VNC.
printf '%s\n' "$PASSWORD1" | vncpasswd -f \
    > "$HOME_DIR/.config/tigervnc/passwd"

chmod 600 "$HOME_DIR/.config/tigervnc/passwd"

# Membuat startup LXDE.
cat > "$HOME_DIR/.config/tigervnc/xstartup" <<'EOF'
#!/bin/sh

unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS

export XKL_XMODMAP_DISABLE=1

exec dbus-launch --exit-with-session startlxde
EOF

chmod 755 "$HOME_DIR/.config/tigervnc/xstartup"

chown -R pesan:pesan "$HOME_DIR"

# Hapus password dari variabel.
unset PASSWORD1 PASSWORD2

# ----------------------------------------------------------
# [7/9] KONFIGURASI NOVNC
# ----------------------------------------------------------

echo
echo "[7/9] Menyiapkan noVNC..."

if [[ -f /usr/share/novnc/vnc.html ]]; then
    ln -sfn /usr/share/novnc/vnc.html \
        /usr/share/novnc/index.html
else
    echo "[ERROR] File noVNC vnc.html tidak ditemukan."
    exit 1
fi

systemctl enable haveged
systemctl restart haveged

# ----------------------------------------------------------
# [8/9] MEMBUAT SYSTEMD SERVICE
# ----------------------------------------------------------

echo
echo "[8/9] Membuat service TigerVNC..."

cat > /etc/systemd/system/vncserver-pesan.service <<'EOF'
[Unit]
Description=TigerVNC Server untuk pesan (:1)
After=network.target

[Service]
Type=simple
User=pesan
Group=pesan
WorkingDirectory=/home/pesan

Environment=HOME=/home/pesan
Environment=USER=pesan

ExecStartPre=/bin/sh -c '/usr/bin/vncserver -kill :1 >/dev/null 2>&1 || true'
ExecStart=/usr/bin/vncserver :1 -fg -localhost yes -geometry 1366x768 -depth 24
ExecStop=-/usr/bin/vncserver -kill :1

Restart=on-failure
RestartSec=5
KillMode=control-group
TimeoutStopSec=15

[Install]
WantedBy=multi-user.target
EOF

echo
echo "Membuat service noVNC..."

cat > /etc/systemd/system/novnc-pesan.service <<'EOF'
[Unit]
Description=noVNC Service untuk pesan (Port 6081)
After=network.target vncserver-pesan.service
Requires=vncserver-pesan.service

[Service]
Type=simple
User=pesan
Group=pesan
WorkingDirectory=/home/pesan

ExecStart=/usr/bin/websockify --web=/usr/share/novnc/ 0.0.0.0:6081 127.0.0.1:5901

Restart=always
RestartSec=3
KillMode=control-group
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
EOF

# ----------------------------------------------------------
# [9/9] AKTIFKAN DAN PERIKSA SERVICE
# ----------------------------------------------------------

echo
echo "[9/9] Mengaktifkan service..."

systemctl daemon-reload

systemctl enable vncserver-pesan.service
systemctl enable novnc-pesan.service

# Jalankan TigerVNC.
systemctl restart vncserver-pesan.service

echo
echo "Menunggu TigerVNC aktif..."

VNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -q ':5901'; then
        VNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$VNC_READY" -ne 1 ]]; then
    echo
    echo "[ERROR] TigerVNC gagal membuka port 5901."
    systemctl status vncserver-pesan.service --no-pager || true
    journalctl -u vncserver-pesan.service -n 40 --no-pager || true
    exit 1
fi

# Jalankan noVNC.
systemctl restart novnc-pesan.service

echo
echo "Menunggu noVNC aktif..."

NOVNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -q ':6081'; then
        NOVNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$NOVNC_READY" -ne 1 ]]; then
    echo
    echo "[ERROR] noVNC gagal membuka port 6081."
    systemctl status novnc-pesan.service --no-pager || true
    journalctl -u novnc-pesan.service -n 40 --no-pager || true
    exit 1
fi

# ----------------------------------------------------------
# HASIL INSTALASI
# ----------------------------------------------------------

echo
echo "=================================================="
echo " INSTALASI BERHASIL"
echo "=================================================="
echo
echo "User Linux : pesan"
echo "Desktop    : LXDE"
echo "VNC Port   : 5901"
echo "noVNC Port : 6081"
echo
echo "Akses browser:"
echo "http://IP-LXC:6081/"
echo
echo "Status layanan:"

systemctl is-active vncserver-pesan.service
systemctl is-active novnc-pesan.service

echo
echo "Port aktif:"
ss -ltnp | grep -E ':5901|:6081' || true

echo
echo "=================================================="
echo " RESET DAN INSTALASI SELESAI"
echo "=================================================="

exec 3>&-
```
