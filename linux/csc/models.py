"""Plain data types shared by every module."""
from __future__ import annotations

import math
import time
import unicodedata
from dataclasses import dataclass, asdict
from enum import Enum
from typing import Optional


def clean_text(value: str, limit: int = 100) -> str:
    """Camera- and file-provided text ends up in exports and the clipboard: drop control characters
    (newlines would let a serial number forge extra lines), bidi overrides, line separators and surrogates
    (a file name that is not UTF-8 brings them in, and they cannot be written back as UTF-8), then cap."""
    kept = "".join(ch for ch in value if unicodedata.category(ch) not in ("Cc", "Cf", "Cs", "Zl", "Zp"))
    return kept[:limit]


class Brand(str, Enum):
    CANON = "Canon"
    NIKON = "Nikon"
    SONY = "Sony"
    FUJIFILM = "Fujifilm"
    PENTAX = "Pentax"
    RICOH = "Ricoh"
    PANASONIC = "Panasonic"
    GENERIC = "Universal"


def detect_brand(name: str, manufacturer: str = "") -> Brand:
    combined = f"{name} {manufacturer}".lower()
    if "canon" in combined: return Brand.CANON
    if "nikon" in combined: return Brand.NIKON
    if "sony" in combined: return Brand.SONY
    if "fuji" in combined: return Brand.FUJIFILM
    # Pentax bodies often report "RICOH IMAGING" as the make, so Pentax is checked first.
    if "pentax" in combined: return Brand.PENTAX
    if "ricoh" in combined: return Brand.RICOH
    if "panasonic" in combined or "lumix" in combined: return Brand.PANASONIC
    return Brand.GENERIC


class Method(str, Enum):
    FILE = "EXIF MakerNotes Metadata"
    USB = "libgphoto2 shutter counter"


@dataclass(frozen=True)
class Report:
    camera_name: str
    brand: Brand
    serial: str
    shutter_count: int
    rated_life: int                 # 0 = model not in the database; never guess
    method: Method
    timestamp: float = 0.0
    source_file: Optional[str] = None

    def __post_init__(self):
        if not self.timestamp:
            object.__setattr__(self, "timestamp", time.time())

    @property
    def id(self) -> str:
        return f"{self.serial}-{self.timestamp:.3f}"

    @property
    def is_file_based(self) -> bool:
        return self.method == Method.FILE

    @property
    def has_rated_life(self) -> bool:
        return self.rated_life > 0

    @property
    def life_fraction(self) -> float:
        if not self.has_rated_life:
            return 0.0
        return min(self.shutter_count / self.rated_life, 1.0)

    @property
    def remaining(self) -> int:
        return max(self.rated_life - self.shutter_count, 0)

    @property
    def health(self) -> str:
        if not self.has_rated_life:
            return "額定壽命未收錄"
        p = self.life_fraction
        if p < 0.25: return "狀態極新"
        if p < 0.60: return "狀態良好"
        if p < 0.85: return "正常磨損"
        return "建議保養"

    def to_dict(self) -> dict:
        d = asdict(self)
        d["brand"] = self.brand.value
        d["method"] = self.method.value
        return d

    @staticmethod
    def from_dict(d: dict) -> "Report":
        count = d["shutter_count"]
        if isinstance(count, bool) or not isinstance(count, int) or not 0 <= count <= 0xFFFFFFFF:
            raise ValueError("invalid shutter_count")
        life = d.get("rated_life", 0)
        if isinstance(life, bool) or not isinstance(life, (int, float)) or not math.isfinite(life):
            raise ValueError("invalid rated_life")
        stamp = d.get("timestamp") or time.time()
        if isinstance(stamp, bool) or not isinstance(stamp, (int, float)) or not math.isfinite(stamp) or not 0 < stamp < 4_102_444_800:
            raise ValueError("invalid timestamp")      # sane range: 1970..2100
        return Report(
            camera_name=clean_text(str(d["camera_name"])),
            brand=Brand(d["brand"]),
            serial=clean_text(str(d.get("serial", "N/A"))),
            shutter_count=count,
            rated_life=max(int(life), 0),
            method=Method(d["method"]),
            timestamp=float(stamp),
            source_file=(clean_text(str(d["source_file"]), 255) if d.get("source_file") else None),
        )
