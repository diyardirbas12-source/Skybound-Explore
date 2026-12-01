#!/usr/bin/env python3
"""Normalize a static GLB pivot with glTF-Transform while preserving PBR materials."""
from __future__ import annotations

import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import trimesh


def read_glb_json(path: Path) -> dict:
    with path.open("rb") as source:
        header = source.read(12)
        if len(header) != 12 or header[:4] != b"glTF":
            raise RuntimeError(f"Not a GLB file: {path}")
        chunk_header = source.read(8)
        if len(chunk_header) != 8:
            raise RuntimeError(f"Missing GLB JSON chunk: {path}")
        chunk_length, chunk_type = struct.unpack("<II", chunk_header)
        if chunk_type != 0x4E4F534A:
            raise RuntimeError(f"First GLB chunk is not JSON: {path}")
        return json.loads(source.read(chunk_length).decode("utf-8").rstrip(" \t\r\n\x00"))


if len(sys.argv) not in (2, 3):
    raise SystemExit("usage: normalize_grounded_glb.py MODEL.glb [MINIMUM_HEIGHT]")
path = Path(sys.argv[1])
minimum_height = float(sys.argv[2]) if len(sys.argv) == 3 else 2.0
before = read_glb_json(path)
before_materials = len(before.get("materials", []))
before_textures = len(before.get("textures", []))
before_images = len(before.get("images", []))
centered_path = path.with_name(path.stem + ".centered.glb")

# glTF-Transform's center transform preserves the source scene graph, PBR
# materials and textures. Its root translation is included by the Godot
# placement bounds helper so the model still lands on the terrain exactly.
subprocess.run(
    ["npx", "--no-install", "gltf-transform", "center", str(path), str(centered_path), "--pivot", "below"],
    check=True,
)
os.replace(centered_path, path)

after = read_glb_json(path)
after_materials = len(after.get("materials", []))
after_textures = len(after.get("textures", []))
after_images = len(after.get("images", []))
if after_materials < before_materials or after_images < before_images or (before_textures > 0 and after_textures == 0):
    raise RuntimeError(
        f"GLB normalization lost PBR data for {path.name}: "
        f"materials {before_materials}->{after_materials}, "
        f"textures {before_textures}->{after_textures}, images {before_images}->{after_images}"
    )

scene = trimesh.load(path, force="scene", process=False)
if not isinstance(scene, trimesh.Scene) or not scene.geometry:
    raise RuntimeError(f"GLB is empty after normalization: {path}")
bounds = scene.bounds
if bounds is None:
    raise RuntimeError(f"GLB has no measurable bounds: {path}")
size = bounds[1] - bounds[0]
if min(size) <= 0.01 or size[1] < minimum_height or abs(float(bounds[0][1])) > 0.025:
    raise RuntimeError(f"GLB pivot/bounds invalid after normalization: bounds={bounds.tolist()} size={size.tolist()} minimum_height={minimum_height}")
print(
    f"GLB_GROUNDED_PBR_OK path={path.name} bounds={bounds.tolist()} size={size.tolist()} "
    f"materials={after_materials} textures={after_textures} images={after_images} bytes={path.stat().st_size}"
)
