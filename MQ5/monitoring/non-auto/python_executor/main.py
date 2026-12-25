"""Entry point aplikasi Python GUI Automation untuk MT5 Non-Auto."""

from __future__ import annotations

import ctypes
import sys
from pathlib import Path


def _enable_windows_dpi_awareness() -> None:
    """Samakan koordinat pixel fisik antara Tk dan PyAutoGUI sebelum modul GUI di-import."""
    if sys.platform != "win32":
        return
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)  # Per-Monitor DPI Aware
    except Exception:
        try:
            ctypes.windll.user32.SetProcessDPIAware()
        except Exception:
            pass


_enable_windows_dpi_awareness()

ROOT_DIR = Path(__file__).resolve().parent.parent
if str(ROOT_DIR) not in sys.path:
    sys.path.insert(0, str(ROOT_DIR))

import tkinter as tk  # noqa: E402
import pyautogui  # noqa: E402

from python_executor.gui_app import NonAutoExecutorApp  # noqa: E402


def main() -> None:
    pyautogui.FAILSAFE = True
    root = tk.Tk()
    NonAutoExecutorApp(root)
    root.mainloop()


if __name__ == "__main__":
    main()
