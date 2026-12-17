```bash
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# RESET TOTAL + INSTALASI LXDE + TIGERVNC + NOVNC
# User      : pesan
# VNC       : 5901
# noVNC     : 6081
# Desktop   : LXDE
# OS        : Debian LXC
# Jalankan  : bash pesan-lxc-vnc.sh
# ==========================================================

trap 'echo; echo "[ERROR] Gagal pada baris $LINENO."; exit 1' ERR

if [[ $EUID -ne 0 ]]; then
    echo "Jalankan sebagai root: bash $0"
    exit 1
fi

USER_NAME="pesan"
HOME_DIR="/home/pesan"
VNC_DISPLAY=":1"
VNC_PORT="5901"
NOVNC_PORT="6081"

echo "=================================================="
echo " RESET TOTAL DAN INSTALASI LXDE + VNC + NOVNC"
echo "=================================================="
echo

ip -brief address || true
echo

# ----------------------------------------------------------
# PASSWORD
# ----------------------------------------------------------

while true; do
    read -r -s -p "Masukkan password baru user/VNC pesan: " PASSWORD1
    echo
    read -r -s -p "Ulangi password: " PASSWORD2
    echo

    if [[ -z "$PASSWORD1" ]]; then
        echo "Password tidak boleh kosong."
    elif [[ ${#PASSWORD1} -lt 6 ]]; then
        echo "Password minimal 6 karakter."
    elif [[ "$PASSWORD1" != "$PASSWORD2" ]]; then
        echo "Password tidak sama."
    else
        break
    fi
done

echo
echo "PERINGATAN:"
echo "Akun pesan dan seluruh isi /home/pesan akan dihapus."
read -r -p "Ketik RESET untuk melanjutkan: " CONFIRM

if [[ "$CONFIRM" != "RESET" ]]; then
    echo "Dibatalkan."
    unset PASSWORD1 PASSWORD2
    exit 0
fi

# ----------------------------------------------------------
# [1/8] STOP SERVICE LAMA
# ----------------------------------------------------------

echo
echo "[1/8] Menghentikan service lama..."

systemctl disable --now novnc-pesan.service 2>/dev/null || true
systemctl disable --now vncserver-pesan.service 2>/dev/null || true

# Hentikan proses milik user lama
if id "$USER_NAME" >/dev/null 2>&1; then
    loginctl terminate-user "$USER_NAME" 2>/dev/null || true
    pkill -KILL -u "$USER_NAME" 2>/dev/null || true
fi

# Hentikan proses yang menggunakan port lama
fuser -k "${VNC_PORT}/tcp" 2>/dev/null || true
fuser -k "${NOVNC_PORT}/tcp" 2>/dev/null || true

sleep 2

# ----------------------------------------------------------
# [2/8] RESET TOTAL KONFIGURASI LAMA
# ----------------------------------------------------------

echo
echo "[2/8] Menghapus konfigurasi lama..."

rm -f /etc/systemd/system/vncserver-pesan.service
rm -f /etc/systemd/system/novnc-pesan.service

systemctl daemon-reload
systemctl reset-failed 2>/dev/null || true

# Hapus akun dan home directory
if id "$USER_NAME" >/dev/null 2>&1; then
    userdel -r -f "$USER_NAME" || true
fi

# Bersihkan sisa konfigurasi akun
rm -rf "$HOME_DIR"
rm -f /tmp/.X1-lock
rm -f /tmp/.X11-unix/X1

# ----------------------------------------------------------
# [3/8] UPDATE DAN INSTALL PAKET
# ----------------------------------------------------------

echo
echo "[3/8] Menginstal paket..."

export DEBIAN_FRONTEND=noninteractive

apt-get update

apt-get install --no-install-recommends -y \
    sudo \
    curl \
    wget \
    ca-certificates \
    dbus-x11 \
    xauth \
    x11-xserver-utils \
    lxde-core \
    lxterminal \
    tigervnc-standalone-server \
    tigervnc-tools \
    novnc \
    websockify \
    haveged \
    psmisc

# ----------------------------------------------------------
# [4/8] MEMBUAT USER BARU
# ----------------------------------------------------------

echo
echo "[4/8] Membuat akun pesan..."

useradd --create-home --shell /bin/bash "$USER_NAME"

printf '%s:%s\n' "$USER_NAME" "$PASSWORD1" | chpasswd

usermod -aG sudo "$USER_NAME"

mkdir -p "$HOME_DIR/.config/tigervnc"

chown -R pesan:pesan "$HOME_DIR"
chmod 700 "$HOME_DIR"

# ----------------------------------------------------------
# [5/8] KONFIGURASI TIGERVNC
# ----------------------------------------------------------

echo
echo "[5/8] Membuat konfigurasi TigerVNC..."

# Password VNC
printf '%s\n' "$PASSWORD1" | vncpasswd -f \
    > "$HOME_DIR/.config/tigervnc/passwd"

chmod 600 "$HOME_DIR/.config/tigervnc/passwd"

# Startup LXDE
cat > "$HOME_DIR/.config/tigervnc/xstartup" <<'EOF'
#!/bin/sh

unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS

export XKL_XMODMAP_DISABLE=1

exec dbus-launch --exit-with-session startlxde
EOF

chmod 755 "$HOME_DIR/.config/tigervnc/xstartup"

chown -R pesan:pesan "$HOME_DIR"

# Hapus variabel password dari environment
unset PASSWORD1 PASSWORD2

# ----------------------------------------------------------
# [6/8] KONFIGURASI NOVNC
# ----------------------------------------------------------

echo
echo "[6/8] Menyiapkan noVNC..."

ln -sfn /usr/share/novnc/vnc.html /usr/share/novnc/index.html

systemctl enable haveged
systemctl restart haveged

# ----------------------------------------------------------
# [7/8] MEMBUAT SYSTEMD SERVICE
# ----------------------------------------------------------

echo
echo "[7/8] Membuat service TigerVNC dan noVNC..."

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
# [8/8] AKTIFKAN DAN UJI SERVICE
# ----------------------------------------------------------

echo
echo "[8/8] Mengaktifkan service..."

systemctl daemon-reload

systemctl enable vncserver-pesan.service
systemctl enable novnc-pesan.service

systemctl restart vncserver-pesan.service

echo "Menunggu TigerVNC aktif..."

VNC_READY=0

for i in {1..20}; do
    if ss -ltn | grep -q ':5901'; then
        VNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$VNC_READY" -ne 1 ]]; then
    echo "[ERROR] TigerVNC gagal membuka port 5901."
    systemctl status vncserver-pesan.service --no-pager || true
    journalctl -u vncserver-pesan.service -n 30 --no-pager || true
    exit 1
fi

systemctl restart novnc-pesan.service

echo "Menunggu noVNC aktif..."

NOVNC_READY=0

for i in {1..20}; do
    if ss -ltn | grep -q ':6081'; then
        NOVNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$NOVNC_READY" -ne 1 ]]; then
    echo "[ERROR] noVNC gagal membuka port 6081."
    systemctl status novnc-pesan.service --no-pager || true
    journalctl -u novnc-pesan.service -n 30 --no-pager || true
    exit 1
fi

echo
echo "=================================================="
echo " INSTALASI SELESAI"
echo "=================================================="
echo
echo "User Linux : pesan"
echo "Desktop    : LXDE"
echo "VNC        : 127.0.0.1:5901"
echo "noVNC      : Port 6081"
echo
echo "Akses browser:"
echo "http://IP-LXC:6081/vnc.html"
echo
echo "Status service:"
systemctl --no-pager --full status \
    vncserver-pesan.service novnc-pesan.service || true

echo
echo "Port aktif:"
ss -ltnp | grep -E ':5901|:6081' || true

echo
echo "=================================================="
echo " SELESAI"
echo "=================================================="
```
