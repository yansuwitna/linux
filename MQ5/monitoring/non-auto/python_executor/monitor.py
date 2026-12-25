"""Background thread pemantau file sinyal.txt setiap 200ms dan loop CLOSE_START/CLOSE_STOP."""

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

        # State untuk mode CLOSE_START -> klik beruntun -> CLOSE_STOP
        self._closing_active = False
        self._closing_started_at = 0.0
        self._closing_clicks_done = 0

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
        """Jeda pemantauan sinyal dan hentikan loop close jika sedang berjalan."""
        self._closing_active = False
        self._closing_clicks_done = 0
        self._running_event.clear()

    def is_running(self) -> bool:
        """Status apakah pemantauan sedang aktif."""
        return self._running_event.is_set()

    def stop(self) -> None:
        """Hentikan thread pemantau secara bersih saat aplikasi ditutup."""
        self._closing_active = False
        self._closing_clicks_done = 0
        self._running_event.clear()
        self._stop_event.set()
        if self._thread is not None and self._thread.is_alive():
            self._thread.join(timeout=1.0)

    def _run_loop(self) -> None:
        while not self._stop_event.is_set():
            if not self._running_event.is_set():
                self._closing_active = False
                time.sleep(0.1)
                continue

            config = self._get_config()
            interval_sec = max(0.05, float(config.get("poll_interval_ms", 200)) / 1000.0)
            signal_path = str(config.get("signal_file_path", "")).strip()

            if signal_path and os.path.isfile(signal_path):
                self._process_signal_file(signal_path, config)

            if not self._running_event.is_set() or self._stop_event.is_set():
                continue

            if self._closing_active:
                self._step_continuous_close(config)
                close_interval = max(0.08, float(config.get("close_click_interval_sec", 0.35)))
                self._stop_event.wait(close_interval)
            else:
                self._stop_event.wait(interval_sec)

    def _step_continuous_close(self, config: dict[str, Any]) -> None:
        max_clicks = max(1, int(config.get("max_close_clicks", 20)))
        max_duration = max(2.0, float(config.get("max_close_duration_sec", 15.0)))

        if self._closing_clicks_done >= max_clicks or (time.monotonic() - self._closing_started_at) >= max_duration:
            clicks_total = self._closing_clicks_done
            self._closing_active = False
            self._closing_clicks_done = 0
            self._on_signal_status("CLOSE_START,0", f"Batas Pengaman ({clicks_total}x)")
            self._on_log(
                "WARN",
                f"Batas pengaman penutupan tercapai ({clicks_total} klik / {max_duration:.1f}s); menunggu konfirmasi EA.",
            )
            return

        try:
            is_first = self._closing_clicks_done == 0
            detail = self._executor.click_close_once(config, smooth=is_first, hover_only=False)
            self._closing_clicks_done += 1
            self._on_signal_status("CLOSE_START,0", f"Menutup ({self._closing_clicks_done}x)")
            self._on_log("OK", f"{detail} [#{self._closing_clicks_done}]")
        except pyautogui.FailSafeException:
            self._closing_active = False
            self._closing_clicks_done = 0
            self.pause_monitoring()
            self._on_signal_status("CLOSE_START,0", "FAILSAFE STOP")
            self._on_failsafe("FAILSAFE AKTIF (mouse di pojok kiri-atas)! Pemantauan dijeda otomatis.")
        except ValueError as exc:
            self._closing_active = False
            self._closing_clicks_done = 0
            self._on_signal_status("CLOSE_START,0", "Koordinat Belum Siap")
            self._on_log("ERROR", str(exc))
        except Exception as exc:  # pragma: no cover - pengaman runtime Windows
            self._closing_active = False
            self._closing_clicks_done = 0
            self._on_signal_status("CLOSE_START,0", "Gagal Eksekusi")
            self._on_log("ERROR", f"Error saat eksekusi CLOSE beruntun: {exc}")

    def _remove_immediate(self, signal_path: str) -> bool:
        """Hapus file sinyal segera (untuk CLOSE_START/CLOSE_STOP atau teks rusak)."""
        try:
            os.remove(signal_path)
            return True
        except PermissionError:
            self._on_log("WARN", "File sinyal masih dikunci saat akan dihapus, menunda siklus...")
            return False
        except FileNotFoundError:
            return False
        except OSError as exc:
            self._on_log("ERROR", f"Gagal menghapus sinyal.txt: {exc}")
            return False

    def _remove_after_transaction(self, signal_path: str, expected_stripped: str) -> None:
        """Hapus file sinyal SETELAH transaksi selesai, tanpa menghapus sinyal CLOSE baru yang menimpa."""
        for _ in range(3):
            try:
                with open(signal_path, "r", encoding="utf-8-sig") as f:
                    current = f.read().replace("\ufeff", "").replace("\x00", "").strip()
            except FileNotFoundError:
                return
            except PermissionError:
                time.sleep(0.05)
                continue
            except OSError:
                break

            if current and current != expected_stripped:
                try:
                    new_action, _ = parse_signal_line(current)
                    if new_action in ("CLOSE_START", "CLOSE_STOP", "CLOSE"):
                        self._on_log("INFO", f"File sinyal sudah berganti ke {current}; tidak dihapus.")
                        return
                except ValueError:
                    pass
            break

        for _ in range(3):
            try:
                os.remove(signal_path)
                return
            except FileNotFoundError:
                return
            except PermissionError:
                time.sleep(0.05)
            except OSError as exc:
                self._on_log("ERROR", f"Gagal menghapus sinyal.txt setelah selesai: {exc}")
                return

    def _process_signal_file(self, signal_path: str, config: dict[str, Any]) -> None:
        try:
            with open(signal_path, "r", encoding="utf-8-sig") as f:
                raw_content = f.read()
        except PermissionError:
            # File sedang dikunci/ditulis oleh MT5; lewati siklus ini dan coba lagi siklus berikutnya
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
            if self._empty_reads < 2:
                return
            self._empty_reads = 0
            try:
                os.remove(signal_path)
            except OSError:
                pass
            return

        self._empty_reads = 0

        try:
            action, lot = parse_signal_line(stripped)
        except ValueError as exc:
            self._remove_immediate(signal_path)
            self._on_signal_status(stripped, f"Error: {exc}")
            self._on_log("ERROR", f"Format sinyal tidak valid ({stripped}): {exc}")
            return

        # Untuk CLOSE_START & CLOSE_STOP, file harus segera dikosongkan agar siap menerima sinyal berikutnya
        if action in ("CLOSE_START", "CLOSE_STOP"):
            if not self._remove_immediate(signal_path):
                return

            if action == "CLOSE_START":
                self._closing_active = True
                self._closing_started_at = time.monotonic()
                self._closing_clicks_done = 0
                self._on_signal_status("CLOSE_START,0", "Menutup Beruntun...")
                self._on_log("INFO", "CLOSE_START diterima: mulai klik beruntun hingga CLOSE_STOP.")
                return

            clicks_total = self._closing_clicks_done
            was_closing = self._closing_active
            self._closing_active = False
            self._closing_clicks_done = 0
            status_msg = f"Selesai ({clicks_total}x klik)" if was_closing else "Dihentikan"
            self._on_signal_status("CLOSE_STOP,0", status_msg)
            self._on_log("OK", f"CLOSE_STOP diterima: penutupan berhenti ({clicks_total}x klik).")
            return

        # Untuk BUY / SELL / CLOSE biasa: JANGAN hapus file sebelum transaksi selesai agar EA tidak mengubah/mengirim ulang sinyal!
        self._closing_active = False
        self._closing_clicks_done = 0

        display_signal = f"CLOSE,{int(round(lot))}" if action == "CLOSE" else f"{action},{format_lot(lot)}"
        self._on_log("INFO", f"Sinyal diterima (file ditahan sampai eksekusi selesai): {display_signal}")

        try:
            detail = self._executor.execute_signal(action, lot, config, hover_only=False)
            if action in ("BUY", "SELL"):
                post_wait = max(0.0, float(config.get("post_entry_wait_sec", 0.8)))
                if post_wait > 0.0:
                    self._stop_event.wait(post_wait)
            else:
                self._stop_event.wait(0.25)

            self._on_signal_status(display_signal, "Dieksekusi")
            self._on_log("OK", f"{detail} | File sinyal dihapus.")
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
        finally:
            self._remove_after_transaction(signal_path, stripped)
