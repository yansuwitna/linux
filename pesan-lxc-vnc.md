//========================Kebutuhan Awal
Cek IP Terlebih Dahulu

dpkg --add-architecture i386
apt update && apt full-upgrade -y
apt install --no-install-recommends -y sudo curl wget ca-certificates gnupg2 dbus-x11 xauth lxde tigervnc-standalone-server tigervnc-tools novnc websockify haveged
ln -sf /usr/share/novnc/vnc.html /usr/share/novnc/index.html
systemctl enable --now haveged

//=======================Membuat Akun 
adduser pesan
usermod -aG sudo pesan

//=======================Masuk User Akun
su - pesan
vncpasswd
exit

//=======================Konfigurasi VNC Server Pesan di root
cat << 'EOF' > /etc/systemd/system/vncserver-pesan.service
[Unit]
Description=TigerVNC Server untuk pesan (:1)
After=syslog.target network.target

[Service]
Type=simple
User=pesan
Group=pesan
WorkingDirectory=/home/pesan
ExecStartPre=-/usr/bin/vncserver -kill :1 > /dev/null 2>&1
ExecStart=/usr/bin/vncserver :1 -fg -localhost yes -geometry 1366x768 -depth 24
ExecStop=/usr/bin/vncserver -kill :1
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now vncserver-pesan.service

ss -tulnp

//=======================Konfigurasi VNC Client Pesan di root
cat << 'EOF' > /etc/systemd/system/novnc-pesan.service
[Unit]
Description=noVNC Service untuk pesan (Port 6081)
After=vncserver-pesan.service

[Service]
Type=simple
User=root
ExecStart=/usr/bin/websockify --web=/usr/share/novnc/ 6081 localhost:5901
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now novnc-pesan.service
ss -tulnp

//======================Matikan Pengacau IP Address
systemctl stop connman
systemctl disable connman
systemctl mask connman
ip addr flush dev eth0
systemctl restart networking
ip a



/////=================== PENGUJIAN JIKA DI PERLUKAN======================

//=======================Uji Coba VNC Server pesan
vncserver :1 -fg -localhost yes -geometry 1366x768 -depth 24 &

//=======================Menutup Uji Coba
vncserver -kill :1

//=======================Uji Coba VNC Client pesan
websockify --web=/usr/share/novnc/ 6081 localhost:5901 &

