#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================================
# RESET TOTAL + LXDE + TIGERVNC (VNCAuth) + NOVNC + CHROME
# Debian LXC - Siap untuk Domain Cloudflare Tunnel
#
# User       : pesan
# Desktop    : LXDE
# Auth VNC   : VNCAuth (-rfbauth ~/.config/tigervnc/passwd)
# VNC        : 127.0.0.1:5901
# noVNC      : 6081 (arahkan Cloudflare Tunnel ke port ini)
#
# Jalankan:
# chmod +x pesan-lxc-vnc-vncauth-cf.sh
# ./pesan-lxc-vnc-vncauth-cf.sh
# ==========================================================

USER_NAME="pesan"
HOME_DIR="/home/${USER_NAME}"

VNC_PORT="5901"
NOVNC_PORT="6081"
VNC_DISPLAY=":1"
NOVNC_BIND="0.0.0.0"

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
# CEK ROOT & TERMINAL
# ----------------------------------------------------------

if [[ "$EUID" -ne 0 ]]; then
    echo "Jalankan sebagai root:"
    echo "bash pesan-lxc-vnc-vncauth-cf.sh"
    exit 1
fi

if [[ ! -c /dev/tty ]]; then
    echo "[ERROR] Terminal interaktif tidak ditemukan."
    exit 1
fi

if ! exec 3<>/dev/tty; then
    echo "[ERROR] Tidak dapat membuka /dev/tty."
    exit 1
fi

# ----------------------------------------------------------
# HEADER & INPUT PASSWORD
# ----------------------------------------------------------

echo
echo "=================================================="
echo " RESET TOTAL LXDE + TIGERVNC (VNCAuth) + NOVNC + CHROME"
echo "=================================================="
echo
ip -brief address || true
echo

echo "Masukkan password baru untuk akun Linux '${USER_NAME}' dan VNC."
echo "Minimal 6 karakter."
echo

while true; do
    printf "Password baru: " >&3
    IFS= read -r -s PASSWORD1 <&3 || { echo; exit 1; }
    echo >&3

    printf "Ulangi password: " >&3
    IFS= read -r -s PASSWORD2 <&3 || { echo; exit 1; }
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

echo
echo "PERINGATAN: Akun '${USER_NAME}', isi '${HOME_DIR}', dan service lama akan dihapus."
printf "Ketik RESET untuk melanjutkan: " >&3
IFS= read -r CONFIRM <&3 || { echo; exit 1; }

if [[ "$CONFIRM" != "RESET" ]]; then
    echo "Instalasi dibatalkan."
    unset PASSWORD1 PASSWORD2
    exit 0
fi

# ----------------------------------------------------------
# [1/9] UPDATE & INSTALL PAKET
# ----------------------------------------------------------

echo
echo "[1/9] Memperbarui daftar paket..."
export DEBIAN_FRONTEND=noninteractive
apt-get update

echo
echo "[2/9] Menginstal LXDE, TigerVNC, noVNC & Chrome..."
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
# [3/9] HENTIKAN SERVICE & PROSES LAMA
# ----------------------------------------------------------

echo
echo "[3/9] Menghentikan service dan proses lama..."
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
# [4/9] BERSIHKAN KONFIGURASI & AKUN LAMA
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
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1

# ----------------------------------------------------------
# [5/9] BUAT USER BARU & RUNTIME DIR
# ----------------------------------------------------------

echo
echo "[5/9] Membuat akun Linux ${USER_NAME}..."
useradd --create-home --shell /bin/bash "$USER_NAME"
printf '%s:%s\n' "$USER_NAME" "$PASSWORD1" | chpasswd
usermod -aG sudo "$USER_NAME"

USER_UID="$(id -u "$USER_NAME")"
mkdir -p "${HOME_DIR}/.config/tigervnc" "${HOME_DIR}/.local/share/applications"
ln -sfn "${HOME_DIR}/.config/tigervnc" "${HOME_DIR}/.vnc"
mkdir -p "/run/user/${USER_UID}"
chown -R "${USER_NAME}:${USER_NAME}" "$HOME_DIR" "/run/user/${USER_UID}"
chmod 700 "$HOME_DIR" "/run/user/${USER_UID}"

# ----------------------------------------------------------
# [6/9] KONFIGURASI TIGERVNC (VNCAuth), LXDE & CHROME
# ----------------------------------------------------------

echo
echo "[6/9] Mengonfigurasi TigerVNC (VNCAuth), LXDE, dan Chrome..."

# Buat file password VNC (minimal 6 karakter, dipotong/diisi sesuai aturan RFB)
printf '%s\n' "$PASSWORD1" | vncpasswd -f \
    > "${HOME_DIR}/.config/tigervnc/passwd"
chmod 600 "${HOME_DIR}/.config/tigervnc/passwd"

unset PASSWORD1 PASSWORD2

cat > "${HOME_DIR}/.config/tigervnc/config" <<EOF
geometry=1366x768
depth=24
localhost=yes
alwaysshared=yes
SecurityTypes=VNCAuth
rfbauth=${HOME_DIR}/.config/tigervnc/passwd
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

# ----------------------------------------------------------
# [7/9] KONFIGURASI NOVNC
# ----------------------------------------------------------

echo
echo "[7/9] Menyiapkan noVNC..."

if [[ -f /usr/share/novnc/vnc.html ]]; then
    ln -sfn /usr/share/novnc/vnc.html /usr/share/novnc/index.html
else
    echo "[ERROR] File noVNC vnc.html tidak ditemukan."
    exit 1
fi

systemctl enable haveged
systemctl restart haveged

# ----------------------------------------------------------
# [8/9] BUAT SYSTEMD SERVICE
# ----------------------------------------------------------

echo
echo "[8/9] Membuat systemd service TigerVNC dan noVNC..."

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
ExecStart=/usr/bin/vncserver ${VNC_DISPLAY} -fg -localhost yes -SecurityTypes VNCAuth -rfbauth ${HOME_DIR}/.config/tigervnc/passwd -geometry 1366x768 -depth 24
ExecStop=-/usr/bin/vncserver -kill ${VNC_DISPLAY}

Restart=on-failure
RestartSec=5
KillMode=control-group
TimeoutStopSec=15

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/novnc-pesan.service <<EOF
[Unit]
Description=noVNC Service untuk ${USER_NAME} (${NOVNC_BIND}:${NOVNC_PORT})
After=network.target vncserver-pesan.service
Requires=vncserver-pesan.service

[Service]
Type=simple
User=${USER_NAME}
Group=${USER_NAME}
WorkingDirectory=${HOME_DIR}

ExecStart=/usr/bin/websockify --web=/usr/share/novnc/ ${NOVNC_BIND}:${NOVNC_PORT} 127.0.0.1:${VNC_PORT}

Restart=always
RestartSec=3
KillMode=control-group
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
EOF

# ----------------------------------------------------------
# [9/9] JALANKAN & VERIFIKASI SERVICE
# ----------------------------------------------------------

echo
echo "[9/9] Mengaktifkan dan memeriksa service..."
systemctl daemon-reload
systemctl enable vncserver-pesan.service novnc-pesan.service
systemctl restart vncserver-pesan.service

VNC_READY=0
for i in {1..30}; do
    if ss -ltn | grep -Eq ":${VNC_PORT}([[:space:]]|$)"; then
        VNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$VNC_READY" -ne 1 ]]; then
    echo "[ERROR] TigerVNC gagal membuka port ${VNC_PORT}."
    systemctl status vncserver-pesan.service --no-pager || true
    journalctl -u vncserver-pesan.service -n 40 --no-pager || true
    exit 1
fi

systemctl restart novnc-pesan.service

NOVNC_READY=0
for i in {1..30}; do
    if ss -ltn | grep -Eq ":${NOVNC_PORT}([[:space:]]|$)"; then
        NOVNC_READY=1
        break
    fi
    sleep 1
done

if [[ "$NOVNC_READY" -ne 1 ]]; then
    echo "[ERROR] noVNC gagal membuka port ${NOVNC_PORT}."
    systemctl status novnc-pesan.service --no-pager || true
    journalctl -u novnc-pesan.service -n 40 --no-pager || true
    exit 1
fi

echo
echo "=================================================="
echo " INSTALASI BERHASIL (VNCAuth AKTIF)"
echo "=================================================="
echo
echo "User Linux / VNC : ${USER_NAME}"
echo "Port noVNC aktif : ${NOVNC_BIND}:${NOVNC_PORT}"
echo "Ingress CF Tunnel: http://<IP-LXC>:${NOVNC_PORT}"
echo
echo "Status layanan:"
systemctl is-active vncserver-pesan.service novnc-pesan.service
echo
echo "Port aktif:"
ss -ltnp | grep -E ":${VNC_PORT}([[:space:]]|$)|:${NOVNC_PORT}([[:space:]]|$)" || true
echo "=================================================="
