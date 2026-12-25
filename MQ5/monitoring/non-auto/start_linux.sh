#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

if [[ -z "${DISPLAY:-}" ]]; then
  echo "[ERROR] Variabel DISPLAY belum diatur."
  echo "Jalankan dari dalam sesi GUI X11 / VNC (contoh: export DISPLAY=:1)."
  exit 1
fi

if [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]]; then
  echo "[PERINGATAN] Sesi Wayland terdeteksi. PyAutoGUI membutuhkan X11 (Xorg / Xvfb / VNC) agar klik mouse berfungsi."
fi

if ! python3 -c "import tkinter" >/dev/null 2>&1; then
  echo "[ERROR] tkinter belum terpasang."
  echo "Jalankan: sudo apt update && sudo apt install -y python3-tk python3-dev python3-xlib scrot xclip"
  exit 1
fi

if [[ ! -x "$SCRIPT_DIR/.venv/bin/python" ]]; then
  echo "Membuat virtual environment .venv..."
  python3 -m venv "$SCRIPT_DIR/.venv"
  "$SCRIPT_DIR/.venv/bin/pip" install --upgrade pip
  "$SCRIPT_DIR/.venv/bin/pip" install -r "$SCRIPT_DIR/requirements.txt"
fi

exec "$SCRIPT_DIR/.venv/bin/python" "$SCRIPT_DIR/python_executor/main.py"
