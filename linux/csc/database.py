"""Rated shutter life per model. Generated from the Swift source (scripts/export_models_json.py)."""
from __future__ import annotations

import json
import os
from dataclasses import dataclass
from functools import lru_cache
from typing import List

from .models import Brand, detect_brand

_DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "camera_models.json")


@dataclass(frozen=True)
class ModelInfo:
    key: str
    name: str
    brand: Brand
    rated_life: int      # 0 = not in the database
    shutter_type: str


@lru_cache(maxsize=1)
def all_models() -> List[ModelInfo]:
    with open(_DATA, encoding="utf-8") as f:
        raw = json.load(f)
    models = [ModelInfo(m["key"], m["name"], Brand[m["brand"].upper()], m["rated_life"], m["shutter_type"]) for m in raw]
    return sorted(models, key=lambda m: m.name)


def lookup(camera_name: str, manufacturer: str = "") -> ModelInfo:
    """Most specific match wins ("EOS 5D Mark III" must not match the shorter "EOS 5D Mark II")."""
    needle = camera_name.lower()
    matches = [m for m in all_models() if m.key.lower() in needle]
    if matches:
        return max(matches, key=lambda m: len(m.key))
    return ModelInfo("", camera_name, detect_brand(camera_name, manufacturer), 0, "未收錄")
