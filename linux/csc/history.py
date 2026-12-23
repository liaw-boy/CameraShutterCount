"""Detection history: capped, de-duplicated, stored privately, exportable."""
from __future__ import annotations

import csv
import io
import glob
import json
import os
import shutil
import tempfile
from datetime import datetime, timezone
from typing import List, Optional

from .models import Report

LIMIT = 500
CSV_HEADER = ["timestamp", "brand", "camera", "serial", "shutter_count", "rated_life", "wear_percent",
              "health", "method", "source_file"]


def default_path() -> str:
    base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return os.path.join(base, "camera-shutter-count", "history.json")


def csv_escape(value: str) -> str:
    """Neutralise spreadsheet formulas (also after leading spaces); quoting is left to the csv module."""
    stripped = value.lstrip(" ")
    if stripped and stripped[0] in "=+-@\t\r":
        return "'" + value
    return value


def to_csv(reports: List[Report]) -> str:
    buf = io.StringIO()
    writer = csv.writer(buf, lineterminator="\n")
    writer.writerow(CSV_HEADER)
    for r in reports:
        stamp = datetime.fromtimestamp(r.timestamp, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        wear = f"{r.life_fraction * 100:.1f}" if r.has_rated_life else ""
        writer.writerow([csv_escape(str(v)) for v in (
            stamp, r.brand.value, r.camera_name, r.serial, r.shutter_count, r.rated_life or "", wear,
            r.health, r.method.value, r.source_file or "")])
    return buf.getvalue()


def to_json(reports: List[Report]) -> str:
    return json.dumps([r.to_dict() for r in reports], ensure_ascii=False, indent=2, sort_keys=True) + "\n"


class History:
    def __init__(self, path: Optional[str] = None):
        self.path = path or default_path()
        self.items: List[Report] = []
        self.saved = True                       # False when the last change did not reach the disk
        self._backup_failed = False
        self._load()

    def _load(self) -> None:
        try:
            with open(self.path, encoding="utf-8") as f:
                raw = json.load(f)
        except FileNotFoundError:
            return
        except (OSError, ValueError, RecursionError):
            self._keep_backup()                 # never silently overwrite a file we could not read
            return
        if not isinstance(raw, list):
            self._keep_backup()
            return
        damaged = False
        for entry in raw[:LIMIT]:
            try:
                self.items.append(Report.from_dict(entry))
            except (KeyError, ValueError, TypeError, OverflowError, OSError, AttributeError):
                damaged = True   # skip damaged entries, keep the rest
        if damaged:
            self._keep_backup(copy=True)        # the readable entries stay in place until the save succeeds
            self._save()

    def _keep_backup(self, copy: bool = False) -> None:
        backup, n = self.path + ".bak", 1
        while os.path.lexists(backup):
            n += 1
            backup = f"{self.path}.bak{n}"
        try:
            if copy:
                shutil.copyfile(self.path, backup)
            else:
                os.replace(self.path, backup)
            os.chmod(backup, 0o600)
        except OSError:
            self._backup_failed = os.path.lexists(self.path)   # the original is still there: do not save over it
            self.saved = not self._backup_failed
            if copy:
                try:
                    os.unlink(backup)                          # half a copy is no backup
                except OSError:
                    pass

    def _save(self) -> None:
        directory = os.path.dirname(self.path)
        self.saved = False
        if self._backup_failed:
            return
        tmp = None
        try:
            os.makedirs(directory, mode=0o700, exist_ok=True)
            fd, tmp = tempfile.mkstemp(dir=directory, prefix=".history-")
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump([r.to_dict() for r in self.items], f, ensure_ascii=False)
            os.chmod(tmp, 0o600)
            os.replace(tmp, self.path)
            self.saved = True
        except (OSError, ValueError):
            if tmp:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass

    def record(self, report: Report) -> None:
        # Bodies without a serial are told apart by model; with one, USB and files may spell the model differently.
        no_serial = report.serial.strip() in ("", "N/A")
        self.items = [r for r in self.items if not (r.serial == report.serial and r.shutter_count == report.shutter_count
                                                    and (not no_serial or r.camera_name == report.camera_name))]
        self.items.insert(0, report)
        del self.items[LIMIT:]
        self._save()

    def delete(self, report_id: str) -> None:
        self.items = [r for r in self.items if r.id != report_id]
        self._save()

    def clear(self) -> None:
        self.items = []
        self._backup_failed = False             # asked to delete everything, the unreadable file included
        self._save()
        for backup in glob.glob(glob.escape(self.path) + ".bak*"):   # they hold serial numbers and file names too
            try:
                os.unlink(backup)
            except OSError:
                self.saved = False

    def trend(self, serial: str) -> List[Report]:
        key = serial.strip()
        if not key or key == "N/A":
            return []
        return sorted((r for r in self.items if r.serial == key), key=lambda r: r.timestamp)
