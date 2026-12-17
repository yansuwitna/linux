```bash
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# RESET TOTAL + INSTALL LXDE + TIGERVNC + NOVNC
# User       : pesan
# VNC Port   : 5901
# noVNC Port : 6081
# Desktop    : LXDE
# OS         : Debian LXC
# ==========================================================

export TERM="${TERM:-xterm}"
export DEBIAN_FRONTEND=noninteractive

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
echo "Periksa pesan error di atas."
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
# HEADER
# ----------------------------------------------------------

clear || true

echo "=================================================="
echo " RESET TOTAL LXDE + TIGERVNC + NOVNC"
echo "=================================================="
echo

echo "Informasi jaringan:"
ip -brief address || true

echo
echo "Konfigurasi:"
echo "User Linux : pesan"
echo "VNC        : ${VNC_PORT}"
echo "noVNC      : ${NOVNC_PORT}"
echo

# ----------------------------------------------------------
# INPUT PASSWORD
# ----------------------------------------------------------

echo "Masukkan password baru akun pesan."
echo "Password minimal 6 karakter."
echo

while true; do

    printf "Password baru: "
    IFS= read -r -s PASSWORD1
    echo

    printf "Ulangi password: "
    IFS= read -r -s PASSWORD2
    echo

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
echo "Akun pesan akan dihapus dan dibuat ulang."
echo "Seluruh isi /home/pesan akan dihapus."
echo "Service VNC dan noVNC lama akan dihapus."
echo

printf "Ketik RESET untuk melanjutkan: "
IFS= read -r CONFIRM

if [[ "$CONFIRM" != "RESET" ]]; then
    echo "Instalasi dibatalkan."
    unset PASSWORD1 PASSWORD2
    exit 0
fi

# ----------------------------------------------------------
# [1/9] STOP SERVICE LAMA
# ----------------------------------------------------------

echo
echo "[1/9] Menghentikan service lama..."

systemctl disable --now novnc-pesan.service 2>/dev/null || true
systemctl disable --now vncserver-pesan.service 2>/dev/null || true

# Hentikan sesi user lama
if id "$USER_NAME" >/dev/null 2>&1; then
    loginctl terminate-user "$USER_NAME" 2>/dev/null || true
    pkill -KILL -u "$USER_NAME" 2>/dev/null || true
fi

# Hentikan proses lama pada port
if command -v fuser >/dev/null 2>&1; then
    fuser -k "${VNC_PORT}/tcp" 2>/dev/null || true
    fuser -k "${NOVNC_PORT}/tcp" 2>/dev/null || true
fi

sleep 2

# ----------------------------------------------------------
# [2/9] HAPUS KONFIGURASI LAMA
# ----------------------------------------------------------

echo
echo "[2/9] Membersihkan konfigurasi lama..."

rm -f /etc/systemd/system/vncserver-pesan.service
rm -f /etc/systemd/system/novnc-pesan.service

systemctl daemon-reload
systemctl reset-failed 2>/dev/null || true

# Hapus user dan home
if id "$USER_NAME" >/dev/null 2>&1; then
    userdel -r -f "$USER_NAME" || true
fi

rm -rf "$HOME_DIR"

# Bersihkan display lama
rm -f /tmp/.X1-lock
rm -f /tmp/.X11-unix/X1

# ----------------------------------------------------------
# [3/9] UPDATE SISTEM
# ----------------------------------------------------------

echo
echo "[3/9] Memperbarui daftar paket..."

apt-get update

# ----------------------------------------------------------
# [4/9] INSTALL PAKET
# ----------------------------------------------------------

echo
echo "[4/9] Menginstal LXDE, TigerVNC, dan noVNC..."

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
# [5/9] BUAT USER BARU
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
echo "[6/9] Mengatur TigerVNC..."

# Password VNC
printf '%s\n' "$PASSWORD1" | vncpasswd -f \
    > "$HOME_DIR/.config/tigervnc/passwd"

chmod 600 "$HOME_DIR/.config/tigervnc/passwd"

# Konfigurasi startup LXDE
cat > "$HOME_DIR/.config/tigervnc/xstartup" <<'EOF'
#!/bin/sh

unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS

export XKL_XMODMAP_DISABLE=1

exec dbus-launch --exit-with-session startlxde
EOF

chmod 755 "$HOME_DIR/.config/tigervnc/xstartup"

chown -R pesan:pesan "$HOME_DIR"

# Hapus password dari variabel
unset PASSWORD1 PASSWORD2

# ----------------------------------------------------------
# [7/9] KONFIGURASI NOVNC
# ----------------------------------------------------------

echo
echo "[7/9] Mengatur noVNC..."

ln -sfn /usr/share/novnc/vnc.html /usr/share/novnc/index.html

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

ExecStart=/usr/bin/websockify --foreground --web=/usr/share/novnc/ 0.0.0.0:6081 127.0.0.1:5901

Restart=always
RestartSec=3
KillMode=control-group
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
EOF

# ----------------------------------------------------------
# [9/9] START SERVICE DAN VERIFIKASI
# ----------------------------------------------------------

echo
echo "[9/9] Menjalankan service..."

systemctl daemon-reload

systemctl enable vncserver-pesan.service
systemctl enable novnc-pesan.service

systemctl restart vncserver-pesan.service

echo
echo "Menunggu TigerVNC..."

VNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -q ':5901'; then
        VNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$VNC_READY" -ne 1 ]]; then
    echo "[ERROR] TigerVNC gagal aktif."
    systemctl status vncserver-pesan.service --no-pager || true
    journalctl -u vncserver-pesan.service -n 40 --no-pager || true
    exit 1
fi

systemctl restart novnc-pesan.service

echo
echo "Menunggu noVNC..."

NOVNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -q ':6081'; then
        NOVNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$NOVNC_READY" -ne 1 ]]; then
    echo "[ERROR] noVNC gagal aktif."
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

echo "Akun Linux : pesan"
echo "Desktop    : LXDE"
echo "VNC Port   : 5901"
echo "noVNC Port : 6081"
echo

echo "Alamat akses:"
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
echo " SELESAI"
echo "=================================================="
```
