"""Small per-user settings file."""
from __future__ import annotations

import json
import os
import tempfile
from typing import Any


def default_path() -> str:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "camera-shutter-count", "config.json")


class Config:
    DEFAULTS = {"exiftool_path": "", "check_updates": False}

    def __init__(self, path: str | None = None):
        self.path = path or default_path()
        self.data: dict[str, Any] = dict(self.DEFAULTS)
        try:
            with open(self.path, encoding="utf-8") as f:
                raw = json.load(f)
            if isinstance(raw, dict):
                if isinstance(raw.get("exiftool_path"), str):
                    self.data["exiftool_path"] = raw["exiftool_path"]
                if isinstance(raw.get("check_updates"), bool):
                    self.data["check_updates"] = raw["check_updates"]
        except (OSError, ValueError):
            pass

    def get(self, key: str):
        return self.data[key]

    def set(self, key: str, value) -> None:
        if key not in self.DEFAULTS:
            raise KeyError(key)
        self.data[key] = value
        directory = os.path.dirname(self.path)
        tmp = None
        try:
            os.makedirs(directory, mode=0o700, exist_ok=True)
            fd, tmp = tempfile.mkstemp(dir=directory, prefix=".config-")
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(self.data, f)
            os.chmod(tmp, 0o600)
            os.replace(tmp, self.path)
        except OSError:
            if tmp:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
