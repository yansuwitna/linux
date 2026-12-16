#!/usr/bin/env bash
set -Eeuo pipefail

# Instalasi LXDE + TigerVNC + noVNC untuk akun "pesan" pada Debian LXC.
# Jalankan sebagai root: bash pesan-lxc-vnc.sh

trap 'echo; echo "[ERROR] Instalasi gagal pada baris $LINENO. Periksa pesan di atas."; exit 1' ERR

if [[ "${EUID}" -ne 0 ]]; then
  echo "Jalankan sebagai root: sudo bash $0"
  exit 1
fi

echo "=============================================="
echo " Instalasi LXDE + TigerVNC + noVNC (pesan)"
echo "=============================================="
echo
echo "Alamat IP saat ini:"
ip -brief address || true
echo

# Password diminta paling awal, tanpa ditampilkan di layar.
while true; do
  read -r -s -p "Masukkan password untuk akun Linux & VNC 'pesan': " PASSWORD1
  echo
  read -r -s -p "Ulangi password: " PASSWORD2
  echo
  if [[ -z "$PASSWORD1" ]]; then
    echo "Password tidak boleh kosong."
  elif [[ ${#PASSWORD1} -lt 6 ]]; then
    echo "Password minimal 6 karakter (syarat TigerVNC)."
  elif [[ "$PASSWORD1" != "$PASSWORD2" ]]; then
    echo "Password tidak sama. Silakan ulangi."
  else
    break
  fi
done

echo
echo "[1/7] Memeriksa sistem dan memperbarui paket..."
export DEBIAN_FRONTEND=noninteractive
dpkg --add-architecture i386
apt-get update
apt-get full-upgrade -y

echo
echo "[2/7] Menginstal paket yang diperlukan..."
apt-get install --no-install-recommends -y \
  sudo curl wget ca-certificates gnupg2 dbus-x11 xauth \
  lxde-core lxterminal tigervnc-standalone-server tigervnc-tools \
  novnc websockify haveged

echo
echo "[3/7] Menyiapkan akun Linux & konfigurasi VNC 'pesan'..."
if id pesan >/dev/null 2>&1; then
  echo "Akun 'pesan' sudah ada; memperbarui password dan grup sudo."
  printf '%s:%s\n' "pesan" "$PASSWORD1" | chpasswd
else
  useradd --create-home --shell /bin/bash pesan
  printf '%s:%s\n' "pesan" "$PASSWORD1" | chpasswd
fi
usermod -aG sudo pesan

# Menyiapkan direktori .vnc, file password VNC, dan xstartup untuk LXDE
mkdir -p /home/pesan/.vnc
printf '%s\n' "$PASSWORD1" | vncpasswd -f > /home/pesan/.vnc/passwd
chmod 600 /home/pesan/.vnc/passwd

cat > /home/pesan/.vnc/xstartup <<'EOF'
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
export XKL_XMODMAP_DISABLE=1
exec dbus-launch --exit-with-session startlxde
EOF

chmod 755 /home/pesan/.vnc/xstartup
chown -R pesan:pesan /home/pesan/.vnc

unset PASSWORD1 PASSWORD2

echo
echo "[4/7] Menyiapkan noVNC dan haveged..."
ln -sfn /usr/share/novnc/vnc.html /usr/share/novnc/index.html
systemctl enable --now haveged

echo
echo "[5/7] Membuat layanan TigerVNC..."
cat > /etc/systemd/system/vncserver-pesan.service <<'EOF'
[Unit]
Description=TigerVNC Server untuk pesan (:1)
After=syslog.target network.target

[Service]
Type=simple
User=pesan
Group=pesan
WorkingDirectory=/home/pesan
Environment=HOME=/home/pesan
Environment=USER=pesan
ExecStartPre=-/usr/bin/vncserver -kill :1
ExecStart=/usr/bin/vncserver :1 -fg -localhost yes -geometry 1366x768 -depth 24
ExecStop=/usr/bin/vncserver -kill :1
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

echo
echo "[6/7] Membuat layanan noVNC (port 6081)..."
cat > /etc/systemd/system/novnc-pesan.service <<'EOF'
[Unit]
Description=noVNC Service untuk pesan (Port 6081)
After=network.target vncserver-pesan.service
Requires=vncserver-pesan.service

[Service]
Type=simple
User=pesan
Group=pesan
ExecStart=/usr/bin/websockify --web=/usr/share/novnc/ 6081 localhost:5901
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

echo
echo "[7/7] Mengaktifkan dan menjalankan layanan..."
systemctl daemon-reload
systemctl enable --now vncserver-pesan.service
systemctl enable --now novnc-pesan.service

echo
echo "=============================================="
echo " Instalasi Selesai!"
echo " Akses melalui browser di:"
echo " http://<IP-LXC-ANDA>:6081/vnc.html"
echo "=============================================="
