"""Eksekutor gerakan mouse dan klik berbasis koordinat tetap (tanpa deteksi gambar)."""

from __future__ import annotations

import threading
import time
from typing import Any

import pyautogui

# Pengaman darurat: geser mouse ke pojok kiri-atas (0, 0) untuk menghentikan eksekusi
pyautogui.FAILSAFE = True
pyautogui.PAUSE = 0.04

VALID_ACTIONS = ("BUY", "SELL", "CLOSE", "CLOSE_START", "CLOSE_STOP")


def format_lot(lot: float) -> str:
    """Format angka lot dengan rapi untuk kotak input One Click Trading MT5."""
    if abs(lot - round(lot, 2)) < 1e-6:
        return f"{lot:.2f}"
    return f"{lot:.3f}".rstrip("0").rstrip(".")


def parse_signal_line(raw_text: str) -> tuple[str, float]:
    """Parse isi file sinyal.txt berformat AKSI,LOT (mis. BUY,0.05 atau CLOSE,0)."""
    cleaned = raw_text.replace("\ufeff", "").replace("\x00", "").strip()
    if not cleaned:
        raise ValueError("Isi file sinyal kosong.")

    first_line = cleaned.splitlines()[0].strip()
    parts = [part.strip() for part in first_line.split(",")]
    action = parts[0].upper()

    if action not in VALID_ACTIONS:
        raise ValueError(f"Aksi sinyal tidak dikenali: '{action}'.")

    if action in ("CLOSE_START", "CLOSE_STOP"):
        return action, 0.0

    if action == "CLOSE":
        lot_val = 0.0
        if len(parts) > 1 and parts[1]:
            try:
                lot_val = float(parts[1])
            except ValueError as exc:
                raise ValueError(f"Jumlah klik CLOSE tidak valid: '{parts[1]}'.") from exc
            if lot_val < 0.0:
                raise ValueError(f"Jumlah klik CLOSE tidak boleh negatif (diterima: {lot_val}).")
        return action, lot_val

    if len(parts) < 2 or not parts[1]:
        raise ValueError(f"Format sinyal {action} harus menyertakan lot (contoh: {action},0.01).")

    try:
        lot_val = float(parts[1])
    except ValueError as exc:
        raise ValueError(f"Nilai lot tidak valid: '{parts[1]}'.") from exc

    if lot_val <= 0.0:
        raise ValueError(f"Nilai lot harus lebih besar dari 0 (diterima: {lot_val}).")

    return action, lot_val


class MouseExecutor:
    """Menjalankan klik mouse halus dengan pyautogui di koordinat (X, Y) tetap."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        pyautogui.FAILSAFE = True

    @staticmethod
    def _validate_coord(coords: dict[str, Any], key: str) -> tuple[int, int]:
        point = coords.get(key)
        if not isinstance(point, dict) or "x" not in point or "y" not in point:
            raise ValueError(f"Koordinat '{key}' belum dikalibrasi.")
        return int(point["x"]), int(point["y"])

    @staticmethod
    def _move_smooth(x: int, y: int, duration: float) -> None:
        pyautogui.moveTo(x, y, duration=duration, tween=pyautogui.easeOutQuad)

    def _fill_lot(
        self,
        lot_coord: tuple[int, int],
        lot_str: str,
        move_duration: float,
        click_delay: float,
        type_interval: float,
        hover_only: bool = False,
    ) -> None:
        self._move_smooth(lot_coord[0], lot_coord[1], move_duration)
        if hover_only:
            return
        pyautogui.click()
        time.sleep(click_delay)
        pyautogui.hotkey("ctrl", "a")
        time.sleep(0.04)
        pyautogui.press("backspace")
        time.sleep(0.04)
        pyautogui.write(lot_str, interval=type_interval)

    def _click_point(
        self,
        coord: tuple[int, int],
        move_duration: float,
        hover_only: bool = False,
    ) -> None:
        self._move_smooth(coord[0], coord[1], move_duration)
        if hover_only:
            return
        pyautogui.click()

    def click_close_once(
        self,
        config: dict[str, Any],
        smooth: bool = True,
        hover_only: bool = False,
    ) -> str:
        """Lakukan satu kali klik pada koordinat CLOSE (dipakai dalam loop CLOSE_START)."""
        coords = config.get("coordinates", {})
        move_duration = float(config.get("mouse_move_duration", 0.28))
        duration = move_duration if smooth else min(0.05, move_duration)

        with self._lock:
            pyautogui.FAILSAFE = True
            close_xy = self._validate_coord(coords, "CLOSE")
            self._click_point(close_xy, duration, hover_only=hover_only)
            mode_tag = "HOVER" if hover_only else "KLIK"
            return f"{mode_tag} CLOSE di {close_xy}"

    def execute_signal(
        self,
        action: str,
        lot: float,
        config: dict[str, Any],
        hover_only: bool = False,
    ) -> str:
        """Jalankan urutan gerakan mouse & klik berdasarkan sinyal yang diterima."""
        coords = config.get("coordinates", {})
        move_duration = float(config.get("mouse_move_duration", 0.28))
        click_delay = float(config.get("click_delay_sec", 0.08))
        type_interval = float(config.get("type_interval_sec", 0.03))

        with self._lock:
            pyautogui.FAILSAFE = True
            action_upper = action.upper()

            if action_upper in ("BUY", "SELL"):
                lot_xy = self._validate_coord(coords, "LOT")
                btn_xy = self._validate_coord(coords, action_upper)
                lot_str = format_lot(lot)

                self._fill_lot(
                    lot_xy,
                    lot_str,
                    move_duration,
                    click_delay,
                    type_interval,
                    hover_only=hover_only,
                )
                time.sleep(click_delay)
                self._click_point(btn_xy, move_duration, hover_only=hover_only)
                mode_tag = "HOVER" if hover_only else "KLIK"
                return f"{mode_tag} {action_upper} lot {lot_str} di {btn_xy}"

            if action_upper == "CLOSE":
                close_xy = self._validate_coord(coords, "CLOSE")
                requested_clicks = int(round(lot))
                clicks = 1 if requested_clicks <= 0 else requested_clicks
                max_clicks = max(1, int(config.get("max_close_clicks", 20)))
                clicks = min(clicks, max_clicks)
                close_interval = max(0.05, float(config.get("close_click_interval_sec", 0.35)))

                self._move_smooth(close_xy[0], close_xy[1], move_duration)
                if hover_only:
                    return f"HOVER CLOSE ({clicks}x) di {close_xy}"

                for idx in range(clicks):
                    if idx > 0:
                        time.sleep(close_interval)
                        self._move_smooth(close_xy[0], close_xy[1], min(0.05, move_duration))
                    pyautogui.click()

                return f"KLIK CLOSE {clicks}x di {close_xy}"

            raise ValueError(f"Aksi tidak didukung: {action}")

    def test_single_point(
        self,
        point_name: str,
        config: dict[str, Any],
        test_lot: float = 0.01,
        hover_only: bool = False,
    ) -> str:
        """Uji coba koordinat tunggal (LOT, BUY, SELL, atau CLOSE)."""
        coords = config.get("coordinates", {})
        move_duration = float(config.get("mouse_move_duration", 0.28))
        click_delay = float(config.get("click_delay_sec", 0.08))
        type_interval = float(config.get("type_interval_sec", 0.03))
        point_key = point_name.upper()

        with self._lock:
            pyautogui.FAILSAFE = True
            xy = self._validate_coord(coords, point_key)
            if point_key == "LOT":
                lot_str = format_lot(test_lot)
                self._fill_lot(
                    xy,
                    lot_str,
                    move_duration,
                    click_delay,
                    type_interval,
                    hover_only=hover_only,
                )
                mode_tag = "HOVER" if hover_only else "ISI LOT"
                return f"Uji {mode_tag} ({lot_str}) di {xy}"

            self._click_point(xy, move_duration, hover_only=hover_only)
            mode_tag = "HOVER" if hover_only else "KLIK"
            return f"Uji {mode_tag} {point_key} di {xy}"
