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


def _normalized(name: str) -> str:
    """Files spell models differently from the database: "NIKON Z 6_2", "Canon EOS R6m2", "Canon EOS-1D X", "GFX100S".
    Keep in step with `normalized` in Sources/CameraShutterCore/Models.swift."""
    text = name.upper().replace(" ", "").replace("-", "")
    for prefix in ("CANON", "NIKON", "DSC", "SONY", "FUJIFILM", "PENTAX", "RICOH"):
        text = text.removeprefix(prefix)
    for spelling, short in (("MARKIII", "M3"), ("MARKII", "M2"), ("MARKIV", "M4"), ("_2", "II"), ("_3", "III")):
        if text.endswith(spelling):
            return text[:-len(spelling)] + short
    return text


def lookup(camera_name: str, manufacturer: str = "") -> ModelInfo:
    """The whole model has to match: a D5300 is not a D5 and an EOS R100 is not an EOS R10."""
    needle = _normalized(camera_name)
    for m in all_models():
        if _normalized(m.key) == needle:
            return m
    return ModelInfo("", camera_name, detect_brand(camera_name, manufacturer), 0, "未收錄")
