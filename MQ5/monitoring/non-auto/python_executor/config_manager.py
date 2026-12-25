"""Manajemen konfigurasi JSON dan deteksi path MQL5\\Files\\sinyal.txt."""

from __future__ import annotations

import copy
import json
import os
import sys
from pathlib import Path
from typing import Any

COORDINATE_KEYS = ("LOT", "BUY", "SELL", "CLOSE")


def _resolve_base_dir() -> Path:
    """Lokasi folder kerja agar config.json tetap berada di sebelah .exe atau root proyek."""
    if getattr(sys, "frozen", False):
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parent.parent


DEFAULT_CONFIG_PATH = _resolve_base_dir() / "config.json"

DEFAULT_CONFIG: dict[str, Any] = {
    "signal_file_path": "",
    "poll_interval_ms": 200,
    "mouse_move_duration": 0.28,
    "click_delay_sec": 0.08,
    "type_interval_sec": 0.03,
    "post_entry_wait_sec": 0.8,
    "close_click_interval_sec": 0.35,
    "max_close_clicks": 20,
    "max_close_duration_sec": 15.0,
    "window_alpha": 0.92,
    "always_on_top": True,
    "coordinates": {
        "LOT": None,
        "BUY": None,
        "SELL": None,
        "CLOSE": None,
    },
}


def _normalize_coordinate(value: Any) -> dict[str, int] | None:
    """Validasi dan normalisasi format koordinat {x, y} atau None."""
    if not isinstance(value, dict):
        return None
    if "x" not in value or "y" not in value:
        return None
    try:
        return {"x": int(value["x"]), "y": int(value["y"])}
    except (TypeError, ValueError):
        return None


def load_config(config_path: Path | str = DEFAULT_CONFIG_PATH) -> dict[str, Any]:
    """Muat config.json dan gabungkan dengan nilai default jika ada field yang kurang."""
    path = Path(config_path)
    merged = copy.deepcopy(DEFAULT_CONFIG)

    if not path.exists():
        save_config(merged, path)
        return merged

    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return merged

    if not isinstance(raw, dict):
        return merged

    for key in (
        "signal_file_path",
        "poll_interval_ms",
        "mouse_move_duration",
        "click_delay_sec",
        "type_interval_sec",
        "post_entry_wait_sec",
        "close_click_interval_sec",
        "max_close_clicks",
        "max_close_duration_sec",
        "window_alpha",
        "always_on_top",
    ):
        if key in raw:
            merged[key] = raw[key]

    merged["signal_file_path"] = str(merged["signal_file_path"] or "").strip()
    merged["poll_interval_ms"] = max(50, int(merged["poll_interval_ms"]))
    merged["mouse_move_duration"] = max(0.05, float(merged["mouse_move_duration"]))
    merged["click_delay_sec"] = max(0.02, float(merged["click_delay_sec"]))
    merged["type_interval_sec"] = max(0.01, float(merged["type_interval_sec"]))
    merged["post_entry_wait_sec"] = max(0.0, float(merged["post_entry_wait_sec"]))
    merged["close_click_interval_sec"] = max(0.05, float(merged["close_click_interval_sec"]))
    merged["max_close_clicks"] = max(1, int(merged["max_close_clicks"]))
    merged["max_close_duration_sec"] = max(2.0, float(merged["max_close_duration_sec"]))
    merged["window_alpha"] = min(1.0, max(0.35, float(merged["window_alpha"])))
    merged["always_on_top"] = bool(merged["always_on_top"])

    raw_coords = raw.get("coordinates", {})
    if isinstance(raw_coords, dict):
        for name in COORDINATE_KEYS:
            merged["coordinates"][name] = _normalize_coordinate(raw_coords.get(name))

    return merged


def save_config(config: dict[str, Any], config_path: Path | str = DEFAULT_CONFIG_PATH) -> None:
    """Simpan konfigurasi ke config.json secara atomik agar file tidak korup."""
    path = Path(config_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_suffix(".json.tmp")
    tmp_path.write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    os.replace(tmp_path, path)


def _scan_terminal_roots(terminal_roots: list[Path], filename: str) -> list[str]:
    """Pindai daftar folder MetaQuotes\\Terminal dan urutkan kandidat sinyal.txt."""
    candidates: list[tuple[bool, float, str]] = []
    seen: set[str] = set()

    for terminal_root in terminal_roots:
        if not terminal_root.is_dir():
            continue
        try:
            entries = list(terminal_root.iterdir())
        except OSError:
            continue
        for entry in entries:
            if not entry.is_dir():
                continue
            files_dir = entry / "MQL5" / "Files"
            if files_dir.is_dir():
                signal_file = files_dir / filename
                resolved = str(signal_file)
                if resolved in seen:
                    continue
                seen.add(resolved)
                exists_flag = signal_file.is_file()
                try:
                    mtime = files_dir.stat().st_mtime
                except OSError:
                    mtime = 0.0
                candidates.append((exists_flag, mtime, resolved))

    # Prioritaskan folder yang sudah memiliki sinyal.txt, lalu yang paling baru diakses
    candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
    return [item[2] for item in candidates]


def _find_wine_terminal_roots(home: Path, wineprefix_env: str = "") -> list[Path]:
    """Kumpulkan folder MetaQuotes/Terminal di berbagai lokasi Wine prefix Linux."""
    prefixes: list[Path] = []
    if wineprefix_env.strip():
        prefixes.append(Path(wineprefix_env.strip()))

    prefixes.extend([
        home / ".wine",
        home / ".mt5",
    ])

    multi_prefix_parents = [
        home / ".local" / "share" / "bottles" / "bottles",
        home / ".var" / "app" / "com.usebottles.bottles" / "data" / "bottles" / "bottles",
        home / ".PlayOnLinux" / "wineprefix",
        home / "Games",
    ]
    for parent in multi_prefix_parents:
        if parent.is_dir():
            try:
                for child in parent.iterdir():
                    if child.is_dir():
                        prefixes.append(child)
            except OSError:
                pass

    roots: list[Path] = []
    for prefix in prefixes:
        users_dir = prefix / "drive_c" / "users"
        if not users_dir.is_dir():
            continue
        try:
            for user_dir in users_dir.iterdir():
                if not user_dir.is_dir():
                    continue
                term_dir = user_dir / "AppData" / "Roaming" / "MetaQuotes" / "Terminal"
                if term_dir.is_dir():
                    roots.append(term_dir)
        except OSError:
            pass
    return roots


def detect_mt5_signal_paths(filename: str = "sinyal.txt") -> list[str]:
    """Cari folder MQL5\\Files milik MT5 di AppData Windows atau Wine prefix Linux."""
    if sys.platform == "win32":
        appdata = os.environ.get("APPDATA", "")
        if not appdata:
            return []
        return _scan_terminal_roots([Path(appdata) / "MetaQuotes" / "Terminal"], filename)

    wine_roots = _find_wine_terminal_roots(Path.home(), os.environ.get("WINEPREFIX", ""))
    return _scan_terminal_roots(wine_roots, filename)
