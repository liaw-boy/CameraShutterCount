"""Update notice: asks GitHub for the latest release and tells the user. Never downloads or installs."""
from __future__ import annotations

import json
import re
import urllib.request
from dataclasses import dataclass
from typing import Callable, Optional, Tuple

from . import REPO

API_URL = f"https://api.github.com/repos/{REPO}/releases/latest"
ALLOWED_URL_PREFIX = f"https://github.com/{REPO}/"
MAX_BYTES = 200_000


@dataclass(frozen=True)
class UpdateInfo:
    version: str
    url: str
    notes: str


def parse_version(text: str) -> Optional[Tuple[int, int, int]]:
    m = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)", text.strip())
    return tuple(int(g) for g in m.groups()) if m else None


def _fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "camera-shutter-count"})
    with urllib.request.urlopen(req, timeout=5) as resp:           # https only, fixed URL
        return resp.read(MAX_BYTES)


def check_latest(current: str, fetch: Callable[[str], bytes] = _fetch) -> Optional[UpdateInfo]:
    """UpdateInfo when a newer release exists, else None. Any network or format problem is treated as no update."""
    have = parse_version(current)
    if have is None:
        return None
    try:
        data = json.loads(fetch(API_URL).decode("utf-8", "replace"))
        latest = parse_version(str(data["tag_name"]))
        url = str(data["html_url"])
        notes = str(data.get("body") or "")[:2000]
    except Exception:
        return None
    if latest is None or latest <= have or not url.startswith(ALLOWED_URL_PREFIX):
        return None
    return UpdateInfo(".".join(map(str, latest)), url, notes)
