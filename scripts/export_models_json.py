#!/usr/bin/env python3
"""Exports the camera model database from the Swift source to linux/csc/data/camera_models.json.

Run from the repo root: python3 scripts/export_models_json.py
Swift stays the source of truth; the Linux edition reads the generated JSON.
"""
import json, os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'Sources', 'CameraShutterCore', 'Models.swift')
OUT = os.path.join(ROOT, 'linux', 'csc', 'data', 'camera_models.json')

pattern = re.compile(
    r'"(?P<key>[^"]+)":\s*CameraModelInfo\(name:\s*"(?P<name>[^"]+)"(?:,\s*brand:\s*\.(?P<brand>\w+))?,\s*'
    r'ratedLife:\s*(?P<life>[\d_]+)(?:,\s*shutterType:\s*"(?P<type>[^"]*)")?')

models = []
for m in pattern.finditer(open(SRC, encoding='utf-8').read()):
    models.append({
        'key': m.group('key'),
        'name': m.group('name'),
        'brand': m.group('brand') or 'canon',
        'rated_life': int(m.group('life').replace('_', '')),
        'shutter_type': m.group('type') or '',
    })

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, 'w', encoding='utf-8') as f:
    json.dump(models, f, ensure_ascii=False, indent=1)
    f.write('\n')
print(f'wrote {len(models)} models to {OUT}')
