"""Runs the user-installed exiftool safely and turns its JSON into a Report."""
from __future__ import annotations

import json
import os
import re
import signal
import stat
import subprocess
import tempfile
import time
from dataclasses import dataclass
from typing import Optional, Sequence, Union

from .database import lookup
from .models import Method, Report, clean_text, detect_brand

KNOWN_PATHS = ("/usr/bin/exiftool", "/usr/local/bin/exiftool", "/opt/homebrew/bin/exiftool",
               "/home/linuxbrew/.linuxbrew/bin/exiftool")
INSTALL_COMMAND = "sudo apt install libimage-exiftool-perl"
DOWNLOAD_PAGE = "https://exiftool.org"
SUPPORTED_EXTENSIONS = {"cr3", "cr2", "nef", "arw", "raf", "dng", "jpg", "jpeg"}
MAX_OUTPUT_BYTES = 1_000_000
MIN_VERSION = (12, 38)   # older releases have known code-execution flaws (e.g. CVE-2021-22204, CVE-2022-23935)
_ENV = {"PATH": "/usr/local/bin:/usr/bin:/bin"}


@dataclass(frozen=True)
class ParseError:
    kind: str            # unsupported_format | exiftool_missing | no_shutter_count | tool_failed | timed_out
    detail: str = ""


Result = Union[Report, ParseError]


def is_usable(path: str) -> bool:
    """Executable regular file named "exiftool"; the resolved target is not group/other writable
    and does not sit in a world-writable, non-sticky directory."""
    if os.path.basename(path) != "exiftool":
        return False
    real = os.path.realpath(path)
    if os.path.basename(real) != "exiftool":      # a link named exiftool must not point at some other program
        return False
    try:
        st = os.stat(real)
    except OSError:
        return False
    if not stat.S_ISREG(st.st_mode) or not os.access(real, os.X_OK):
        return False
    if st.st_mode & 0o022:
        return False
    if st.st_uid not in (0, os.getuid()):
        return False
    try:
        dmode = os.stat(os.path.dirname(real)).st_mode
    except OSError:
        return False
    return not (dmode & 0o002 and not dmode & stat.S_ISVTX)


def run_limited(argv: Sequence[str], timeout: float, max_bytes: int) -> Union[bytes, str]:
    """Returns stdout bytes, or one of "launch" / "timeout" / "too_large" / "exit".

    Output goes to a private temp file (not a pipe) and the whole process group is killed, so a
    child that outlives the program cannot keep us blocked."""
    with tempfile.TemporaryFile() as out:        # created 0600 by tempfile
        try:
            proc = subprocess.Popen(list(argv), stdout=out, stderr=subprocess.DEVNULL, env=_ENV,
                                    start_new_session=True)
        except OSError:
            return "launch"
        start = time.monotonic()
        verdict = None
        while proc.poll() is None:
            if time.monotonic() - start > timeout:
                verdict = "timeout"
            elif os.fstat(out.fileno()).st_size > max_bytes:
                verdict = "too_large"
            if verdict:
                _kill_group(proc)
                break
            time.sleep(0.05)
        proc.wait()
        if verdict:
            return verdict
        if proc.returncode != 0:
            return "exit"
        out.seek(0)
        data = out.read(max_bytes + 1)
        return "too_large" if len(data) > max_bytes else data


def _signal_group(proc: subprocess.Popen, sig: int) -> None:
    try:
        os.killpg(proc.pid, sig)
    except ProcessLookupError:
        pass
    except PermissionError:      # macOS says this instead when every process left in the group has already ended
        proc.send_signal(sig)    # does nothing if the program has ended


def _kill_group(proc: subprocess.Popen) -> None:
    _signal_group(proc, signal.SIGTERM)
    deadline = time.monotonic() + 2
    while proc.poll() is None and time.monotonic() < deadline:
        time.sleep(0.05)
    _signal_group(proc, signal.SIGKILL)


def verify_version(path: str, timeout: float = 5) -> bool:
    if not is_usable(path):
        return False
    out = run_limited([os.path.realpath(path), "-ver"], timeout, 64)
    if not isinstance(out, bytes):
        return False
    m = re.fullmatch(r"([0-9]+)\.([0-9]+)(?:\.[0-9]+)?", out.decode("utf-8", "replace").strip())
    return m is not None and (int(m.group(1)), int(m.group(2))) >= MIN_VERSION


def locate(custom_path: Optional[str] = None, known: Sequence[str] = KNOWN_PATHS) -> Optional[str]:
    for candidate in ([custom_path] if custom_path else []) + list(known):
        if candidate and is_usable(candidate) and verify_version(candidate):
            return candidate
    return None


def _strict_int(value) -> Optional[int]:
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return int(value) if value.is_integer() and abs(value) < 1e15 else None
    if isinstance(value, str):
        try:
            return int(value.strip())
        except ValueError:
            return None
    return None


def _capped(value) -> Optional[str]:
    if isinstance(value, bool):
        return None
    if isinstance(value, (str, int, float)):
        return clean_text(str(value))
    return None


def parse_json(data: bytes, file_name: str) -> Result:
    try:
        parsed = json.loads(data.decode("utf-8", "replace"))
        first = parsed[0]
        if not isinstance(first, dict):
            raise ValueError
    except (ValueError, IndexError, TypeError, KeyError, RecursionError):
        # RecursionError: deeply nested JSON from a crafted file must not kill the worker thread
        return ParseError("tool_failed", "無法解析 exiftool 的輸出。")

    count = _strict_int(first.get("ShutterCount"))
    if count is None:
        count = _strict_int(first.get("ImageCount"))
    model = _capped(first.get("Model")) or "Unknown Camera"
    if count is None or not 0 <= count <= 0xFFFFFFFF:
        return ParseError("no_shutter_count", model)

    make = _capped(first.get("Make")) or ""
    info = lookup(model, make)
    return Report(camera_name=model, brand=detect_brand(model, make), serial=_capped(first.get("SerialNumber")) or "N/A",
                  shutter_count=count, rated_life=info.rated_life, method=Method.FILE, source_file=clean_text(file_name, 255))


def read_file(path: str, exiftool: Optional[str], timeout: float = 15) -> Result:
    ext = os.path.splitext(path)[1].lstrip(".").lower()
    if ext not in SUPPORTED_EXTENSIONS:
        return ParseError("unsupported_format", clean_text(ext))
    if not exiftool or not is_usable(exiftool):
        return ParseError("exiftool_missing")
    # The path is one argument after "--", so a name starting with "-" is never an option.
    argv = [os.path.realpath(exiftool), "-j", "-ShutterCount", "-ImageCount", "-Make", "-Model", "-SerialNumber", "--", os.path.abspath(path)]
    out = run_limited(argv, timeout, MAX_OUTPUT_BYTES)
    if out == "timeout":
        return ParseError("timed_out")
    if out == "too_large":
        return ParseError("tool_failed", "exiftool 輸出異常過大，已中止。")
    if out == "launch":
        return ParseError("tool_failed", "無法啟動 exiftool。")
    if isinstance(out, str):
        return ParseError("tool_failed", "exiftool 讀取此檔案時回報錯誤。")
    return parse_json(out, os.path.basename(path))
