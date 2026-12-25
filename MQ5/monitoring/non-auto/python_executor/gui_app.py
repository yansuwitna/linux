"""GUI Mengambang (Always on Top) untuk eksekutor semi-otomatis MT5 Non-Auto."""

from __future__ import annotations

import copy
import os
import queue
import sys
import threading
import tkinter as tk
from datetime import datetime
from pathlib import Path
from tkinter import filedialog, messagebox
from typing import Any

import pyautogui

from .config_manager import (
    COORDINATE_KEYS,
    DEFAULT_CONFIG_PATH,
    detect_mt5_signal_paths,
    load_config,
    save_config,
)
from .executor import MouseExecutor
from .monitor import SignalMonitor

BG_MAIN = "#141720"
BG_CARD = "#1c2130"
BG_INPUT = "#10131c"
BORDER_CLR = "#2e3750"
TEXT_PRIMARY = "#e6ebf5"
TEXT_MUTED = "#8f9bb3"
ACCENT_GREEN = "#22c55e"
ACCENT_RED = "#ef4444"
ACCENT_AMBER = "#f59e0b"
ACCENT_BLUE = "#38bdf8"


class NonAutoExecutorApp:
    """Aplikasi GUI Tkinter mini untuk memantau sinyal.txt dan mengklik koordinat MT5."""

    def __init__(self, root: tk.Tk, config_path: Path | str = DEFAULT_CONFIG_PATH) -> None:
        self.root = root
        self.config_path = Path(config_path)
        self._config_lock = threading.Lock()
        self.config = load_config(self.config_path)

        self.executor = MouseExecutor()
        self._ui_queue: queue.Queue[tuple[str, Any]] = queue.Queue()

        self._calibrating_key: str | None = None
        self._calibration_remaining_ms = 0

        self.monitor = SignalMonitor(
            get_config=self.get_config_snapshot,
            executor=self.executor,
            on_log=lambda level, msg: self._ui_queue.put(("log", (level, msg))),
            on_signal_status=lambda sig, st: self._ui_queue.put(("signal", (sig, st))),
            on_failsafe=lambda msg: self._ui_queue.put(("failsafe", msg)),
        )

        self._setup_window()
        self._build_ui()
        self._refresh_ui_from_config()

        self.monitor.start_thread()
        self._drain_ui_queue()
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)

        self._append_log("INFO", f"Aplikasi siap. Config: {self.config_path}")
        self._append_log("INFO", "FAILSAFE aktif: geser mouse ke pojok kiri-atas layar untuk darurat.")
        if sys.platform.startswith("linux"):
            session_type = os.environ.get("XDG_SESSION_TYPE", "").strip().lower()
            wayland_disp = os.environ.get("WAYLAND_DISPLAY", "").strip()
            x11_disp = os.environ.get("DISPLAY", "").strip()
            if session_type == "wayland" or (wayland_disp and not x11_disp):
                self._append_log(
                    "WARN",
                    "Sesi Wayland terdeteksi! Gunakan sesi X11/Xorg atau VNC/Xvfb agar PyAutoGUI berfungsi.",
                )
            else:
                self._append_log("INFO", f"Lingkungan Linux X11 aktif (DISPLAY={x11_disp or '-'}).")

    def get_config_snapshot(self) -> dict[str, Any]:
        """Ambil salinan konfigurasi secara thread-safe."""
        with self._config_lock:
            return copy.deepcopy(self.config)

    def _save_current_config(self) -> None:
        with self._config_lock:
            save_config(self.config, self.config_path)

    def _setup_window(self) -> None:
        self.root.title("MT5 Non-Auto Executor")
        self.root.configure(bg=BG_MAIN)
        self.root.geometry("405x680+30+30")
        self.root.minsize(375, 600)

        self.always_on_top_var = tk.BooleanVar(value=bool(self.config.get("always_on_top", True)))
        self.alpha_var = tk.DoubleVar(value=float(self.config.get("window_alpha", 0.92)))

        self._apply_window_attributes()

    def _apply_window_attributes(self) -> None:
        topmost = bool(self.always_on_top_var.get())
        alpha = min(1.0, max(0.35, float(self.alpha_var.get())))
        try:
            self.root.attributes("-topmost", topmost)
        except tk.TclError:
            pass
        try:
            self.root.attributes("-alpha", alpha)
        except tk.TclError:
            pass

    def _build_ui(self) -> None:
        container = tk.Frame(self.root, bg=BG_MAIN, padx=10, pady=10)
        container.pack(fill=tk.BOTH, expand=True)

        # --- 1. Header & Window Controls ---
        header = tk.Frame(container, bg=BG_CARD, highlightbackground=BORDER_CLR, highlightthickness=1, padx=10, pady=8)
        header.pack(fill=tk.X, pady=(0, 8))

        top_row = tk.Frame(header, bg=BG_CARD)
        top_row.pack(fill=tk.X)

        tk.Label(
            top_row,
            text="MT5 NON-AUTO EXECUTOR",
            bg=BG_CARD,
            fg=ACCENT_BLUE,
            font=("Segoe UI", 10, "bold"),
        ).pack(side=tk.LEFT)

        self.status_badge = tk.Label(
            top_row,
            text="PAUSED",
            bg="#3b2f13",
            fg=ACCENT_AMBER,
            font=("Segoe UI", 8, "bold"),
            padx=8,
            pady=2,
        )
        self.status_badge.pack(side=tk.RIGHT)

        opt_row = tk.Frame(header, bg=BG_CARD)
        opt_row.pack(fill=tk.X, pady=(6, 0))

        tk.Checkbutton(
            opt_row,
            text="Always on Top",
            variable=self.always_on_top_var,
            command=self._on_toggle_topmost,
            bg=BG_CARD,
            fg=TEXT_PRIMARY,
            selectcolor=BG_INPUT,
            activebackground=BG_CARD,
            activeforeground=TEXT_PRIMARY,
            font=("Segoe UI", 8),
        ).pack(side=tk.LEFT)

        tk.Label(
            opt_row,
            text="Transparansi:",
            bg=BG_CARD,
            fg=TEXT_MUTED,
            font=("Segoe UI", 8),
        ).pack(side=tk.LEFT, padx=(10, 4))

        alpha_scale = tk.Scale(
            opt_row,
            from_=0.55,
            to=1.00,
            resolution=0.05,
            orient=tk.HORIZONTAL,
            variable=self.alpha_var,
            command=self._on_alpha_change,
            showvalue=False,
            length=75,
            bg=BG_CARD,
            fg=TEXT_PRIMARY,
            troughcolor=BG_INPUT,
            highlightthickness=0,
            bd=0,
        )
        alpha_scale.pack(side=tk.LEFT)

        self.alpha_label = tk.Label(
            opt_row,
            text="92%",
            bg=BG_CARD,
            fg=TEXT_MUTED,
            font=("Consolas", 8),
            width=4,
        )
        self.alpha_label.pack(side=tk.LEFT)

        # --- 2. Pengaturan Path sinyal.txt ---
        path_card = tk.Frame(container, bg=BG_CARD, highlightbackground=BORDER_CLR, highlightthickness=1, padx=10, pady=8)
        path_card.pack(fill=tk.X, pady=(0, 8))

        tk.Label(
            path_card,
            text="Lokasi File Sinyal (MQL5\\Files\\sinyal.txt)",
            bg=BG_CARD,
            fg=TEXT_PRIMARY,
            font=("Segoe UI", 9, "bold"),
        ).pack(anchor=tk.W)

        self.path_var = tk.StringVar()
        path_entry = tk.Entry(
            path_card,
            textvariable=self.path_var,
            bg=BG_INPUT,
            fg=TEXT_PRIMARY,
            insertbackground=TEXT_PRIMARY,
            relief=tk.FLAT,
            font=("Consolas", 8),
            highlightbackground=BORDER_CLR,
            highlightthickness=1,
        )
        path_entry.pack(fill=tk.X, pady=(5, 6), ipady=4)
        path_entry.bind("<Return>", lambda _e: self._save_path_from_entry())

        path_btn_row = tk.Frame(path_card, bg=BG_CARD)
        path_btn_row.pack(fill=tk.X)

        self._make_btn(path_btn_row, "Pilih Folder", self._browse_folder, "#25304a").pack(side=tk.LEFT, padx=(0, 4))
        self._make_btn(path_btn_row, "Pilih File", self._browse_file, "#25304a").pack(side=tk.LEFT, padx=(0, 4))
        self._make_btn(path_btn_row, "Auto MT5", self._auto_detect_mt5, "#1f3a52").pack(side=tk.LEFT, padx=(0, 4))
        self._make_btn(path_btn_row, "Simpan", self._save_path_from_entry, "#1e4631").pack(side=tk.RIGHT)

        # --- 3. Kalibrasi Koordinat ---
        coord_card = tk.Frame(container, bg=BG_CARD, highlightbackground=BORDER_CLR, highlightthickness=1, padx=10, pady=8)
        coord_card.pack(fill=tk.X, pady=(0, 8))

        coord_head = tk.Frame(coord_card, bg=BG_CARD)
        coord_head.pack(fill=tk.X)
        tk.Label(
            coord_head,
            text="Kalibrasi Koordinat Tetap (X, Y)",
            bg=BG_CARD,
            fg=TEXT_PRIMARY,
            font=("Segoe UI", 9, "bold"),
        ).pack(side=tk.LEFT)

        self.calib_banner = tk.Label(
            coord_card,
            text="Klik 'Set Koordinat' lalu arahkan mouse ke tombol MT5 (3 detik).",
            bg="#151926",
            fg=TEXT_MUTED,
            font=("Consolas", 8),
            anchor=tk.W,
            padx=6,
            pady=4,
        )
        self.calib_banner.pack(fill=tk.X, pady=(5, 6))

        self.coord_labels: dict[str, tk.Label] = {}
        self.set_buttons: dict[str, tk.Button] = {}
        self.test_point_buttons: dict[str, tk.Button] = {}

        for key in COORDINATE_KEYS:
            row = tk.Frame(coord_card, bg=BG_CARD)
            row.pack(fill=tk.X, pady=2)

            badge_fg = ACCENT_BLUE if key == "LOT" else (
                ACCENT_GREEN if key == "BUY" else (ACCENT_RED if key == "SELL" else ACCENT_AMBER)
            )
            tk.Label(
                row,
                text=key,
                bg="#131722",
                fg=badge_fg,
                font=("Consolas", 9, "bold"),
                width=6,
                pady=3,
            ).pack(side=tk.LEFT)

            coord_lbl = tk.Label(
                row,
                text="Belum diatur",
                bg=BG_CARD,
                fg=TEXT_MUTED,
                font=("Consolas", 8),
                anchor=tk.W,
                padx=8,
            )
            coord_lbl.pack(side=tk.LEFT, fill=tk.X, expand=True)
            self.coord_labels[key] = coord_lbl

            test_btn = self._make_btn(
                row,
                "Uji",
                lambda k=key: self._run_test_point(k),
                "#29324a",
                width=5,
            )
            test_btn.pack(side=tk.RIGHT, padx=(4, 0))
            self.test_point_buttons[key] = test_btn

            set_btn = self._make_btn(
                row,
                "Set Koordinat",
                lambda k=key: self._start_calibration(k),
                "#243b55",
                width=13,
            )
            set_btn.pack(side=tk.RIGHT)
            self.set_buttons[key] = set_btn

        # --- 4. Kontrol Pemantauan & Uji Coba Manual ---
        ctrl_card = tk.Frame(container, bg=BG_CARD, highlightbackground=BORDER_CLR, highlightthickness=1, padx=10, pady=8)
        ctrl_card.pack(fill=tk.X, pady=(0, 8))

        self.toggle_btn = tk.Button(
            ctrl_card,
            text="START PEMANTAUAN (200ms)",
            command=self._toggle_monitoring,
            bg="#15803d",
            fg="#ffffff",
            activebackground="#166534",
            activeforeground="#ffffff",
            relief=tk.FLAT,
            font=("Segoe UI", 9, "bold"),
            cursor="hand2",
            pady=6,
        )
        self.toggle_btn.pack(fill=tk.X)

        test_row = tk.Frame(ctrl_card, bg=BG_CARD)
        test_row.pack(fill=tk.X, pady=(7, 0))

        tk.Label(test_row, text="Lot Uji:", bg=BG_CARD, fg=TEXT_MUTED, font=("Segoe UI", 8)).pack(side=tk.LEFT)
        self.test_lot_var = tk.StringVar(value="0.01")
        tk.Entry(
            test_row,
            textvariable=self.test_lot_var,
            width=5,
            bg=BG_INPUT,
            fg=TEXT_PRIMARY,
            insertbackground=TEXT_PRIMARY,
            relief=tk.FLAT,
            font=("Consolas", 8),
            highlightbackground=BORDER_CLR,
            highlightthickness=1,
        ).pack(side=tk.LEFT, padx=(4, 6), ipady=2)

        tk.Label(test_row, text="Close:", bg=BG_CARD, fg=TEXT_MUTED, font=("Segoe UI", 8)).pack(side=tk.LEFT)
        self.test_close_count_var = tk.StringVar(value="1")
        tk.Entry(
            test_row,
            textvariable=self.test_close_count_var,
            width=3,
            bg=BG_INPUT,
            fg=TEXT_PRIMARY,
            insertbackground=TEXT_PRIMARY,
            relief=tk.FLAT,
            font=("Consolas", 8),
            highlightbackground=BORDER_CLR,
            highlightthickness=1,
        ).pack(side=tk.LEFT, padx=(3, 6), ipady=2)

        self.hover_only_var = tk.BooleanVar(value=False)
        tk.Checkbutton(
            test_row,
            text="Mode Aman (Hover)",
            variable=self.hover_only_var,
            bg=BG_CARD,
            fg=TEXT_PRIMARY,
            selectcolor=BG_INPUT,
            activebackground=BG_CARD,
            activeforeground=TEXT_PRIMARY,
            font=("Segoe UI", 8),
        ).pack(side=tk.LEFT)

        manual_row = tk.Frame(ctrl_card, bg=BG_CARD)
        manual_row.pack(fill=tk.X, pady=(6, 0))

        self._make_btn(
            manual_row,
            "Uji BUY (Lot+Buy)",
            lambda: self._run_test_sequence("BUY"),
            "#14532d",
        ).pack(side=tk.LEFT, fill=tk.X, expand=True, padx=(0, 4))
        self._make_btn(
            manual_row,
            "Uji SELL (Lot+Sell)",
            lambda: self._run_test_sequence("SELL"),
            "#7f1d1d",
        ).pack(side=tk.LEFT, fill=tk.X, expand=True, padx=(0, 4))
        self._make_btn(
            manual_row,
            "Uji CLOSE",
            lambda: self._run_test_sequence("CLOSE"),
            "#78350f",
        ).pack(side=tk.LEFT, fill=tk.X, expand=True)

        # --- 5. Sinyal Terakhir & Log Mini ---
        log_card = tk.Frame(container, bg=BG_CARD, highlightbackground=BORDER_CLR, highlightthickness=1, padx=10, pady=8)
        log_card.pack(fill=tk.BOTH, expand=True)

        sig_box = tk.Frame(log_card, bg="#131722", padx=8, pady=5)
        sig_box.pack(fill=tk.X, pady=(0, 6))

        tk.Label(
            sig_box,
            text="Sinyal Terakhir:",
            bg="#131722",
            fg=TEXT_MUTED,
            font=("Segoe UI", 8),
        ).pack(side=tk.LEFT)

        self.last_signal_label = tk.Label(
            sig_box,
            text="Belum ada sinyal",
            bg="#131722",
            fg=ACCENT_BLUE,
            font=("Consolas", 8, "bold"),
            anchor=tk.W,
            padx=6,
        )
        self.last_signal_label.pack(side=tk.LEFT, fill=tk.X, expand=True)

        log_head = tk.Frame(log_card, bg=BG_CARD)
        log_head.pack(fill=tk.X)

        tk.Label(
            log_head,
            text="Log Mini & Pengaman (FailSafe: Pojok Kiri-Atas)",
            bg=BG_CARD,
            fg=TEXT_MUTED,
            font=("Segoe UI", 8),
        ).pack(side=tk.LEFT)

        self._make_btn(log_head, "Clear", self._clear_log, "#25304a", width=6).pack(side=tk.RIGHT)

        log_frame = tk.Frame(log_card, bg=BG_INPUT, highlightbackground=BORDER_CLR, highlightthickness=1)
        log_frame.pack(fill=tk.BOTH, expand=True, pady=(5, 0))

        scrollbar = tk.Scrollbar(log_frame)
        scrollbar.pack(side=tk.RIGHT, fill=tk.Y)

        self.log_text = tk.Text(
            log_frame,
            height=8,
            bg=BG_INPUT,
            fg=TEXT_PRIMARY,
            font=("Consolas", 8),
            relief=tk.FLAT,
            wrap=tk.WORD,
            state=tk.DISABLED,
            yscrollcommand=scrollbar.set,
        )
        self.log_text.pack(side=tk.LEFT, fill=tk.BOTH, expand=True, padx=4, pady=4)
        scrollbar.config(command=self.log_text.yview)

        self.log_text.tag_configure("INFO", foreground=TEXT_PRIMARY)
        self.log_text.tag_configure("OK", foreground=ACCENT_GREEN)
        self.log_text.tag_configure("WARN", foreground=ACCENT_AMBER)
        self.log_text.tag_configure("ERROR", foreground=ACCENT_RED)

    @staticmethod
    def _make_btn(parent: tk.Widget, text: str, cmd: Any, bg: str, width: int | None = None) -> tk.Button:
        kwargs: dict[str, Any] = {
            "text": text,
            "command": cmd,
            "bg": bg,
            "fg": "#ffffff",
            "activebackground": "#334155",
            "activeforeground": "#ffffff",
            "relief": tk.FLAT,
            "font": ("Segoe UI", 8, "bold"),
            "cursor": "hand2",
            "padx": 6,
            "pady": 3,
        }
        if width is not None:
            kwargs["width"] = width
        return tk.Button(parent, **kwargs)

    def _refresh_ui_from_config(self) -> None:
        self.path_var.set(self.config.get("signal_file_path", ""))
        self.alpha_label.config(text=f"{int(round(self.alpha_var.get() * 100))}%")
        coords = self.config.get("coordinates", {})
        for key in COORDINATE_KEYS:
            pt = coords.get(key)
            if isinstance(pt, dict) and "x" in pt and "y" in pt:
                self.coord_labels[key].config(text=f"X: {pt['x']}, Y: {pt['y']}", fg=TEXT_PRIMARY)
            else:
                self.coord_labels[key].config(text="Belum diatur", fg=TEXT_MUTED)

    def _on_toggle_topmost(self) -> None:
        with self._config_lock:
            self.config["always_on_top"] = bool(self.always_on_top_var.get())
        self._save_current_config()
        self._apply_window_attributes()

    def _on_alpha_change(self, _value: str) -> None:
        alpha = round(float(self.alpha_var.get()), 2)
        self.alpha_label.config(text=f"{int(round(alpha * 100))}%")
        with self._config_lock:
            self.config["window_alpha"] = alpha
        self._save_current_config()
        self._apply_window_attributes()

    def _set_signal_path(self, new_path: str) -> None:
        cleaned = new_path.strip()
        self.path_var.set(cleaned)
        with self._config_lock:
            self.config["signal_file_path"] = cleaned
        self._save_current_config()
        self._append_log("OK", f"Path sinyal disimpan: {cleaned or '(kosong)'}")

    def _save_path_from_entry(self) -> None:
        self._set_signal_path(self.path_var.get())

    def _browse_folder(self) -> None:
        initial = None
        current = self.path_var.get().strip()
        if current:
            parent = Path(current).parent
            if parent.is_dir():
                initial = str(parent)

        folder = filedialog.askdirectory(title="Pilih Folder MQL5\\Files", initialdir=initial)
        if folder:
            target = str(Path(folder) / "sinyal.txt")
            self._set_signal_path(target)

    def _browse_file(self) -> None:
        selected = filedialog.askopenfilename(
            title="Pilih File sinyal.txt",
            filetypes=[("Text Files", "*.txt"), ("All Files", "*.*")],
        )
        if selected:
            self._set_signal_path(selected)

    def _auto_detect_mt5(self) -> None:
        candidates = detect_mt5_signal_paths()
        if not candidates:
            messagebox.showinfo(
                "Auto-Deteksi MT5",
                "Folder MQL5\\Files tidak ditemukan otomatis (AppData Windows / Wine prefix Linux).\n"
                "Silakan gunakan tombol 'Pilih Folder' secara manual.",
                parent=self.root,
            )
            return

        if len(candidates) == 1:
            self._set_signal_path(candidates[0])
            return

        # Jika ada lebih dari 1 terminal MT5, tampilkan dialog pemilihan singkat
        picker = tk.Toplevel(self.root)
        picker.title("Pilih Terminal MT5")
        picker.configure(bg=BG_MAIN)
        picker.geometry("460x220")
        try:
            picker.attributes("-topmost", True)
        except tk.TclError:
            pass
        picker.transient(self.root)
        picker.grab_set()

        tk.Label(
            picker,
            text="Ditemukan beberapa folder MT5. Pilih yang sedang Anda pakai:",
            bg=BG_MAIN,
            fg=TEXT_PRIMARY,
            font=("Segoe UI", 9, "bold"),
            pady=8,
            padx=10,
        ).pack(anchor=tk.W)

        listbox = tk.Listbox(
            picker,
            bg=BG_INPUT,
            fg=TEXT_PRIMARY,
            font=("Consolas", 8),
            selectbackground="#243b55",
            relief=tk.FLAT,
        )
        listbox.pack(fill=tk.BOTH, expand=True, padx=10, pady=(0, 8))
        for item in candidates:
            listbox.insert(tk.END, item)
        listbox.selection_set(0)

        def _confirm(_event: Any = None) -> None:
            sel = listbox.curselection()
            if sel:
                self._set_signal_path(candidates[sel[0]])
            picker.destroy()

        listbox.bind("<Double-Button-1>", _confirm)

        self._make_btn(picker, "Gunakan Path Ini", _confirm, "#15803d").pack(pady=(0, 10))

    def _start_calibration(self, key: str) -> None:
        if self._calibrating_key is not None:
            self._append_log("WARN", f"Kalibrasi {self._calibrating_key} masih berjalan.")
            return

        self._calibrating_key = key
        self._calibration_remaining_ms = 3000
        for btn in self.set_buttons.values():
            btn.config(state=tk.DISABLED)

        self._append_log("INFO", f"Kalibrasi {key}: arahkan kursor ke tombol {key} MT5 dalam 3 detik...")
        self._tick_calibration()

    def _tick_calibration(self) -> None:
        key = self._calibrating_key
        if key is None:
            return

        pos = pyautogui.position()
        if self._calibration_remaining_ms > 0:
            sec_left = (self._calibration_remaining_ms + 999) // 1000
            self.calib_banner.config(
                text=f"Arahkan mouse ke [{key}] sekarang: {sec_left}s  (X:{pos.x}, Y:{pos.y})",
                fg=ACCENT_AMBER,
            )
            self._calibration_remaining_ms -= 100
            self.root.after(100, self._tick_calibration)
            return

        # Hitung mundur selesai -> simpan koordinat
        with self._config_lock:
            self.config["coordinates"][key] = {"x": int(pos.x), "y": int(pos.y)}
        self._save_current_config()

        self._calibrating_key = None
        for btn in self.set_buttons.values():
            btn.config(state=tk.NORMAL)

        self._refresh_ui_from_config()
        self.calib_banner.config(
            text=f"Tersimpan [{key}] -> X: {pos.x}, Y: {pos.y}",
            fg=ACCENT_GREEN,
        )
        self._append_log("OK", f"Koordinat {key} disimpan: ({pos.x}, {pos.y})")

    def _get_test_lot(self) -> float | None:
        raw = self.test_lot_var.get().strip().replace(",", ".")
        try:
            val = float(raw)
        except ValueError:
            messagebox.showwarning("Lot Uji Tidak Valid", "Masukkan angka lot uji yang valid (mis. 0.01).", parent=self.root)
            return None
        if val <= 0:
            messagebox.showwarning("Lot Uji Tidak Valid", "Lot uji harus lebih besar dari 0.", parent=self.root)
            return None
        return val

    def _run_test_point(self, key: str) -> None:
        test_lot = 0.01
        if key == "LOT":
            parsed = self._get_test_lot()
            if parsed is None:
                return
            test_lot = parsed

        hover_only = bool(self.hover_only_var.get())
        snapshot = self.get_config_snapshot()

        def _worker() -> None:
            try:
                msg = self.executor.test_single_point(key, snapshot, test_lot=test_lot, hover_only=hover_only)
                self._ui_queue.put(("log", ("OK", msg)))
            except pyautogui.FailSafeException:
                self._ui_queue.put(("failsafe", "FAILSAFE aktif saat uji koordinat!"))
            except ValueError as exc:
                self._ui_queue.put(("log", ("ERROR", str(exc))))
            except Exception as exc:
                self._ui_queue.put(("log", ("ERROR", f"Gagal uji {key}: {exc}")))

        threading.Thread(target=_worker, daemon=True).start()

    def _get_test_close_count(self) -> int | None:
        raw = self.test_close_count_var.get().strip()
        try:
            val = int(raw)
        except ValueError:
            messagebox.showwarning("Jumlah Close Tidak Valid", "Masukkan angka bulat >= 1 (mis. 1 atau 3).", parent=self.root)
            return None
        if val < 1:
            messagebox.showwarning("Jumlah Close Tidak Valid", "Jumlah klik Close minimal 1.", parent=self.root)
            return None
        return val

    def _run_test_sequence(self, action: str) -> None:
        test_lot = 0.0
        if action in ("BUY", "SELL"):
            parsed = self._get_test_lot()
            if parsed is None:
                return
            test_lot = parsed
        elif action == "CLOSE":
            parsed_count = self._get_test_close_count()
            if parsed_count is None:
                return
            test_lot = float(parsed_count)

        hover_only = bool(self.hover_only_var.get())
        snapshot = self.get_config_snapshot()

        def _worker() -> None:
            try:
                msg = self.executor.execute_signal(action, test_lot, snapshot, hover_only=hover_only)
                self._ui_queue.put(("log", ("OK", f"Uji manual: {msg}")))
            except pyautogui.FailSafeException:
                self._ui_queue.put(("failsafe", "FAILSAFE aktif saat uji manual!"))
            except ValueError as exc:
                self._ui_queue.put(("log", ("ERROR", str(exc))))
            except Exception as exc:
                self._ui_queue.put(("log", ("ERROR", f"Gagal uji {action}: {exc}")))

        threading.Thread(target=_worker, daemon=True).start()

    def _toggle_monitoring(self) -> None:
        if self.monitor.is_running():
            self.monitor.pause_monitoring()
            self._update_running_ui(False)
            self._append_log("WARN", "Pemantauan dijeda (PAUSED).")
            return

        # Simpan entry path terbaru sebelum mulai
        current_path = self.path_var.get().strip()
        with self._config_lock:
            self.config["signal_file_path"] = current_path
        self._save_current_config()

        if not current_path:
            messagebox.showwarning(
                "Path Sinyal Kosong",
                "Atur lokasi file sinyal.txt terlebih dahulu (gunakan 'Pilih Folder' atau 'Auto MT5').",
                parent=self.root,
            )
            return

        parent_dir = os.path.dirname(current_path)
        if parent_dir and not os.path.isdir(parent_dir):
            messagebox.showwarning(
                "Folder Tidak Ditemukan",
                f"Folder target belum ada:\n{parent_dir}",
                parent=self.root,
            )
            return

        coords = self.config.get("coordinates", {})
        missing = [k for k in COORDINATE_KEYS if not coords.get(k)]
        if missing:
            self._append_log("WARN", f"Koordinat belum lengkap: {', '.join(missing)}.")

        self.monitor.start_monitoring()
        self._update_running_ui(True)
        self._append_log("OK", f"Pemantauan dimulai (interval {self.config.get('poll_interval_ms', 200)}ms): {current_path}")

    def _update_running_ui(self, running: bool) -> None:
        if running:
            self.status_badge.config(text="RUNNING", bg="#14532d", fg=ACCENT_GREEN)
            self.toggle_btn.config(text="PAUSE PEMANTAUAN", bg="#b45309", activebackground="#92400e")
        else:
            self.status_badge.config(text="PAUSED", bg="#3b2f13", fg=ACCENT_AMBER)
            self.toggle_btn.config(text="START PEMANTAUAN (200ms)", bg="#15803d", activebackground="#166534")

    def _append_log(self, level: str, message: str) -> None:
        timestamp = datetime.now().strftime("%H:%M:%S")
        line = f"[{timestamp}] [{level}] {message}\n"
        self.log_text.config(state=tk.NORMAL)
        self.log_text.insert(tk.END, line, level if level in ("INFO", "OK", "WARN", "ERROR") else "INFO")

        # Batasi maksimal 150 baris agar memori tetap ringan
        line_count = int(self.log_text.index("end-1c").split(".")[0])
        if line_count > 150:
            self.log_text.delete("1.0", f"{line_count - 150}.0")

        self.log_text.see(tk.END)
        self.log_text.config(state=tk.DISABLED)

    def _clear_log(self) -> None:
        self.log_text.config(state=tk.NORMAL)
        self.log_text.delete("1.0", tk.END)
        self.log_text.config(state=tk.DISABLED)

    def _drain_ui_queue(self) -> None:
        try:
            while True:
                event_type, payload = self._ui_queue.get_nowait()
                if event_type == "log":
                    level, msg = payload
                    self._append_log(level, msg)
                elif event_type == "signal":
                    sig, status = payload
                    now_str = datetime.now().strftime("%H:%M:%S")
                    self.last_signal_label.config(text=f"{sig} -> {status} ({now_str})")
                elif event_type == "failsafe":
                    self._update_running_ui(False)
                    self._append_log("ERROR", str(payload))
        except queue.Empty:
            pass

        self.root.after(80, self._drain_ui_queue)

    def _on_close(self) -> None:
        self.monitor.stop()
        self.root.destroy()
