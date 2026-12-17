#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# RESET TOTAL + INSTALASI LXDE + TIGERVNC + NOVNC + CHROME
# Debian LXC (Reboot-Safe)
#
# User       : pesan
# Desktop    : LXDE
# VNC        : 5901
# noVNC      : 6081
#
# Jalankan:
# chmod +x script.sh
# ./script.sh
# ==========================================================

USER_NAME="pesan"
HOME_DIR="/home/${USER_NAME}"

VNC_PORT="5901"
NOVNC_PORT="6081"
VNC_DISPLAY=":1"

CHROME_DEB="/tmp/google-chrome-stable_current_amd64.deb"
CHROME_URL="https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"

# ----------------------------------------------------------
# ERROR & CLEANUP HANDLER
# ----------------------------------------------------------

cleanup_fd() {
    exec 3>&- 2>/dev/null || true
    rm -f "$CHROME_DEB" 2>/dev/null || true
}

trap '
EXIT_CODE=$?
cleanup_fd
if [[ "$EXIT_CODE" -ne 0 ]]; then
    echo
    echo "[ERROR] Instalasi gagal pada baris ${LINENO}."
    echo "Silakan periksa pesan error di atas."
fi
exit "$EXIT_CODE"
' EXIT

# ----------------------------------------------------------
# CEK ROOT
# ----------------------------------------------------------

if [[ "$EUID" -ne 0 ]]; then
    echo "Jalankan sebagai root:"
    echo "bash script.sh"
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

if ! exec 3<>/dev/tty; then
    echo "[ERROR] Tidak dapat membuka /dev/tty."
    exit 1
fi

# ----------------------------------------------------------
# HEADER
# ----------------------------------------------------------

echo
echo "=================================================="
echo " RESET TOTAL LXDE + TIGERVNC + NOVNC + CHROME"
echo "=================================================="
echo
echo "Informasi jaringan:"
ip -brief address || true

echo
echo "Konfigurasi:"
echo "User       : ${USER_NAME}"
echo "Desktop    : LXDE"
echo "VNC Port   : ${VNC_PORT} (${VNC_DISPLAY})"
echo "noVNC Port : ${NOVNC_PORT}"
echo "Browser    : Google Chrome"
echo

# ----------------------------------------------------------
# INPUT PASSWORD
# ----------------------------------------------------------

echo "Masukkan password baru akun Linux dan VNC ${USER_NAME}."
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
echo "Akun ${USER_NAME} akan dihapus dan dibuat ulang."
echo "Seluruh isi ${HOME_DIR} akan dihapus."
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
echo "[2/9] Menginstal paket kebutuhan dan Google Chrome..."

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
    psmisc \
    fonts-liberation \
    xdg-utils \
    desktop-file-utils

ARCH="$(dpkg --print-architecture)"
if [[ "$ARCH" != "amd64" ]]; then
    echo "[ERROR] Google Chrome resmi hanya mendukung amd64 (arsitektur saat ini: ${ARCH})."
    exit 1
fi

rm -f "$CHROME_DEB"
wget -q --show-progress -O "$CHROME_DEB" "$CHROME_URL"
apt-get install -y "$CHROME_DEB"
rm -f "$CHROME_DEB"

# ----------------------------------------------------------
# [3/9] STOP SERVICE LAMA
# ----------------------------------------------------------

echo
echo "[3/9] Menghentikan service lama..."

systemctl disable --now novnc-pesan.service 2>/dev/null || true
systemctl disable --now vncserver-pesan.service 2>/dev/null || true

if id "$USER_NAME" >/dev/null 2>&1; then
    loginctl terminate-user "$USER_NAME" 2>/dev/null || true
    pkill -KILL -u "$USER_NAME" 2>/dev/null || true
fi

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

if id "$USER_NAME" >/dev/null 2>&1; then
    userdel -r -f "$USER_NAME"
fi

rm -rf "$HOME_DIR"
rm -f /tmp/.X1-lock
rm -f /tmp/.X11-unix/X1

# ----------------------------------------------------------
# [5/9] MEMBUAT USER BARU & RUNTIME DIR
# ----------------------------------------------------------

echo
echo "[5/9] Membuat akun Linux ${USER_NAME}..."

useradd --create-home --shell /bin/bash "$USER_NAME"

printf '%s:%s\n' "$USER_NAME" "$PASSWORD1" | chpasswd

usermod -aG sudo "$USER_NAME"

USER_UID="$(id -u "$USER_NAME")"
mkdir -p "${HOME_DIR}/.config/tigervnc"
mkdir -p "/run/user/${USER_UID}"
chown -R "${USER_NAME}:${USER_NAME}" "$HOME_DIR" "/run/user/${USER_UID}"
chmod 700 "$HOME_DIR" "/run/user/${USER_UID}"

# ----------------------------------------------------------
# [6/9] KONFIGURASI TIGERVNC, ANTI-IDLE LXDE & CHROME
# ----------------------------------------------------------

echo
echo "[6/9] Membuat konfigurasi TigerVNC..."

printf '%s\n' "$PASSWORD1" | vncpasswd -f \
    > "${HOME_DIR}/.config/tigervnc/passwd"

chmod 600 "${HOME_DIR}/.config/tigervnc/passwd"

cat > "${HOME_DIR}/.config/tigervnc/config" <<'EOF'
geometry=1366x768
depth=24
localhost=yes
alwaysshared=yes
EOF

chmod 600 "${HOME_DIR}/.config/tigervnc/config"

cat > "${HOME_DIR}/.config/tigervnc/xstartup" <<'EOF'
#!/bin/sh

unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS

export XKL_XMODMAP_DISABLE=1

if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
    UID_VAL="$(id -u)"
    export XDG_RUNTIME_DIR="/run/user/${UID_VAL}"
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
fi

# Bersihkan sisa lock profil Chrome jika sempat terpotong saat restart
rm -f "$HOME/.config/google-chrome/SingletonLock" \
      "$HOME/.config/google-chrome/SingletonCookie" \
      "$HOME/.config/google-chrome/SingletonSocket" 2>/dev/null || true

if command -v xset >/dev/null 2>&1; then
    xset s off || true
    xset -dpms || true
    xset s noblank || true
fi

exec dbus-launch --exit-with-session startlxde
EOF

chmod 755 "${HOME_DIR}/.config/tigervnc/xstartup"

mkdir -p "${HOME_DIR}/.local/share/applications"

cat > "${HOME_DIR}/.local/share/applications/google-chrome.desktop" <<'EOF'
[Desktop Entry]
Version=1.0
Name=Google Chrome
GenericName=Web Browser
Comment=Access the Internet (LXC/VNC Safe Mode)
Exec=/usr/bin/google-chrome-stable --disable-gpu --disable-dev-shm-usage %U
StartupNotify=true
Terminal=false
Icon=google-chrome
Type=Application
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;application/xml;application/rss+xml;application/rdf+xml;image/gif;image/jpeg;image/png;x-scheme-handler/http;x-scheme-handler/https;x-scheme-handler/ftp;x-scheme-handler/chrome;video/webm;image/webp;
Actions=new-window;new-private-window;

[Desktop Action new-window]
Name=New Window
Exec=/usr/bin/google-chrome-stable --disable-gpu --disable-dev-shm-usage %U

[Desktop Action new-private-window]
Name=New Incognito Window
Exec=/usr/bin/google-chrome-stable --disable-gpu --disable-dev-shm-usage --incognito %U
EOF

chmod 644 "${HOME_DIR}/.local/share/applications/google-chrome.desktop"

cat > "${HOME_DIR}/chrome-lxc.sh" <<'EOF'
#!/usr/bin/env bash
rm -f "${HOME}/.config/google-chrome/SingletonLock" \
      "${HOME}/.config/google-chrome/SingletonCookie" \
      "${HOME}/.config/google-chrome/SingletonSocket" 2>/dev/null || true

exec google-chrome \
    --disable-gpu \
    --disable-dev-shm-usage \
    --no-sandbox \
    "$@"
EOF

chmod 755 "${HOME_DIR}/chrome-lxc.sh"

chown -R "${USER_NAME}:${USER_NAME}" "$HOME_DIR"

if command -v update-desktop-database >/dev/null 2>&1; then
    su - "$USER_NAME" -c "update-desktop-database '${HOME_DIR}/.local/share/applications' >/dev/null 2>&1 || true"
fi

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

cat > /etc/systemd/system/vncserver-pesan.service <<EOF
[Unit]
Description=TigerVNC Server untuk ${USER_NAME} (${VNC_DISPLAY})
After=network.target local-fs.target

[Service]
Type=simple
User=${USER_NAME}
Group=${USER_NAME}
WorkingDirectory=${HOME_DIR}

Environment=HOME=${HOME_DIR}
Environment=USER=${USER_NAME}
Environment=XDG_RUNTIME_DIR=/run/user/${USER_UID}

ExecStartPre=/bin/sh -c 'mkdir -p /run/user/${USER_UID} && chown ${USER_NAME}:${USER_NAME} /run/user/${USER_UID} && chmod 700 /run/user/${USER_UID} && /usr/bin/vncserver -kill ${VNC_DISPLAY} >/dev/null 2>&1 || true'
ExecStart=/usr/bin/vncserver ${VNC_DISPLAY} -fg -localhost yes -geometry 1366x768 -depth 24
ExecStop=-/usr/bin/vncserver -kill ${VNC_DISPLAY}

Restart=on-failure
RestartSec=5
KillMode=control-group
TimeoutStopSec=15

[Install]
WantedBy=multi-user.target
EOF

echo
echo "Membuat service noVNC..."

cat > /etc/systemd/system/novnc-pesan.service <<EOF
[Unit]
Description=noVNC Service untuk ${USER_NAME} (Port ${NOVNC_PORT})
After=network.target vncserver-pesan.service
Requires=vncserver-pesan.service

[Service]
Type=simple
User=${USER_NAME}
Group=${USER_NAME}
WorkingDirectory=${HOME_DIR}

ExecStart=/usr/bin/websockify --web=/usr/share/novnc/ 0.0.0.0:${NOVNC_PORT} 127.0.0.1:${VNC_PORT}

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

systemctl restart vncserver-pesan.service

echo
echo "Menunggu TigerVNC aktif..."

VNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -Eq ":${VNC_PORT}([[:space:]]|$)"; then
        VNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$VNC_READY" -ne 1 ]]; then
    echo
    echo "[ERROR] TigerVNC gagal membuka port ${VNC_PORT}."
    systemctl status vncserver-pesan.service --no-pager || true
    journalctl -u vncserver-pesan.service -n 40 --no-pager || true
    exit 1
fi

systemctl restart novnc-pesan.service

echo
echo "Menunggu noVNC aktif..."

NOVNC_READY=0

for i in {1..30}; do
    if ss -ltn | grep -Eq ":${NOVNC_PORT}([[:space:]]|$)"; then
        NOVNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$NOVNC_READY" -ne 1 ]]; then
    echo
    echo "[ERROR] noVNC gagal membuka port ${NOVNC_PORT}."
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
echo "User Linux : ${USER_NAME}"
echo "Desktop    : LXDE"
echo "Browser    : Google Chrome"
echo "VNC Port   : ${VNC_PORT}"
echo "noVNC Port : ${NOVNC_PORT}"
echo
echo "Akses browser:"
echo "http://IP-LXC:${NOVNC_PORT}/"
echo
echo "Status layanan:"

systemctl is-active vncserver-pesan.service
systemctl is-active novnc-pesan.service

echo
echo "Port aktif:"
ss -ltnp | grep -E ":${VNC_PORT}([[:space:]]|$)|:${NOVNC_PORT}([[:space:]]|$)" || true

echo
echo "=================================================="
echo " RESET DAN INSTALASI SELESAI"
echo "=================================================="
