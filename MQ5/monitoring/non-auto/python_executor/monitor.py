"""Background thread pemantau file sinyal.txt setiap 200ms."""

from __future__ import annotations

import os
import threading
import time
from typing import Any, Callable

import pyautogui

from .executor import MouseExecutor, format_lot, parse_signal_line


class SignalMonitor:
    """Memantau sinyal.txt di thread terpisah agar GUI tetap responsif."""

    def __init__(
        self,
        get_config: Callable[[], dict[str, Any]],
        executor: MouseExecutor,
        on_log: Callable[[str, str], None],
        on_signal_status: Callable[[str, str], None],
        on_failsafe: Callable[[str], None],
    ) -> None:
        self._get_config = get_config
        self._executor = executor
        self._on_log = on_log
        self._on_signal_status = on_signal_status
        self._on_failsafe = on_failsafe

        self._stop_event = threading.Event()
        self._running_event = threading.Event()
        self._thread: threading.Thread | None = None
        self._empty_reads = 0

    def start_thread(self) -> None:
        """Mulai daemon thread pemantau (kondisi awal pause sampai start() dipanggil)."""
        if self._thread is not None and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(target=self._run_loop, name="SignalMonitorThread", daemon=True)
        self._thread.start()

    def start_monitoring(self) -> None:
        """Aktifkan pemantauan sinyal."""
        self.start_thread()
        self._running_event.set()

    def pause_monitoring(self) -> None:
        """Jeda pemantauan sinyal."""
        self._running_event.clear()

    def is_running(self) -> bool:
        """Status apakah pemantauan sedang aktif."""
        return self._running_event.is_set()

    def stop(self) -> None:
        """Hentikan thread pemantau secara bersih saat aplikasi ditutup."""
        self._running_event.clear()
        self._stop_event.set()
        if self._thread is not None and self._thread.is_alive():
            self._thread.join(timeout=1.0)

    def _run_loop(self) -> None:
        while not self._stop_event.is_set():
            if not self._running_event.is_set():
                time.sleep(0.1)
                continue

            config = self._get_config()
            interval_sec = max(0.05, float(config.get("poll_interval_ms", 200)) / 1000.0)
            signal_path = str(config.get("signal_file_path", "")).strip()

            if signal_path and os.path.isfile(signal_path):
                self._process_signal_file(signal_path, config)

            # Tunggu sesuai interval (default 200ms) sambil tetap responsif terhadap stop
            self._stop_event.wait(interval_sec)

    def _process_signal_file(self, signal_path: str, config: dict[str, Any]) -> None:
        try:
            with open(signal_path, "r", encoding="utf-8-sig") as f:
                raw_content = f.read()
        except PermissionError:
            # File sedang dikunci/ditulis oleh MT5; lewati siklus ini dan coba lagi 200ms berikutnya
            self._on_log("WARN", "File sinyal sedang ditulis MT5 (PermissionError), menunggu siklus berikutnya...")
            return
        except FileNotFoundError:
            return
        except OSError as exc:
            self._on_log("ERROR", f"Gagal membaca sinyal.txt: {exc}")
            return

        stripped = raw_content.replace("\ufeff", "").replace("\x00", "").strip()
        if not stripped:
            self._empty_reads += 1
            # Jika file baru dibuat kosong oleh MT5, tunggu 1 siklus; jika masih kosong, hapus agar tidak macet
            if self._empty_reads < 2:
                return
            self._empty_reads = 0
            try:
                os.remove(signal_path)
            except OSError:
                pass
            return

        self._empty_reads = 0

        # Parse sebelum hapus? Lebih aman: parse dulu untuk validasi, lalu HAPUS file sebelum klik mouse!
        # Tetap hapus walaupun format rusak agar tidak memicu loop error terus-menerus.
        try:
            os.remove(signal_path)
        except PermissionError:
            # Jangan eksekusi sebelum file berhasil dihapus agar tidak pernah terjadi eksekusi ganda
            self._on_log("WARN", "File sinyal masih dikunci saat akan dihapus, menunda eksekusi...")
            return
        except FileNotFoundError:
            return
        except OSError as exc:
            self._on_log("ERROR", f"Gagal menghapus sinyal.txt: {exc}")
            return

        try:
            action, lot = parse_signal_line(stripped)
        except ValueError as exc:
            self._on_signal_status(stripped, f"Error: {exc}")
            self._on_log("ERROR", f"Format sinyal tidak valid ({stripped}): {exc}")
            return

        display_signal = f"CLOSE,{int(round(lot))}" if action == "CLOSE" else f"{action},{format_lot(lot)}"
        self._on_log("INFO", f"Sinyal diterima & file dihapus: {display_signal}")

        try:
            detail = self._executor.execute_signal(action, lot, config, hover_only=False)
            self._on_signal_status(display_signal, "Dieksekusi")
            self._on_log("OK", detail)
        except pyautogui.FailSafeException:
            self.pause_monitoring()
            self._on_signal_status(display_signal, "FAILSAFE STOP")
            self._on_failsafe("FAILSAFE AKTIF (mouse di pojok kiri-atas)! Pemantauan dijeda otomatis.")
        except ValueError as exc:
            self._on_signal_status(display_signal, "Koordinat Belum Siap")
            self._on_log("ERROR", str(exc))
        except Exception as exc:  # pragma: no cover - pengaman runtime Windows
            self._on_signal_status(display_signal, "Gagal Eksekusi")
            self._on_log("ERROR", f"Error saat eksekusi klik: {exc}")
