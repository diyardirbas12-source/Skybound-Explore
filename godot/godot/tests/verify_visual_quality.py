#!/usr/bin/env python3
"""Fail CI when the rendered world is absent or core road visuals remain primitive geometry.

This is a conservative acceptance gate: passing proves that real screenshots were
rendered and that the core road network no longer uses primitive BoxMesh/MultiMesh
placeholders. It does not claim subjective photorealism; that still requires review
of the uploaded screenshots on target hardware.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

try:
    from PIL import Image, ImageStat
except ImportError as exc:
    raise SystemExit("VISUAL_GATE_FAILED: Pillow is required for screenshot validation.") from exc

REQUIRED_SHOTS = (
    "SkyboundExplorer-World.png",
    "SkyboundExplorer-Overhead.png",
    "SkyboundExplorer-Ruins.png",
    "SkyboundExplorer-Waterfront.png",
    "SkyboundExplorer-Residential.png",
    "SkyboundExplorer-Character.png",
    "SkyboundExplorer-Vehicle.png",
)

def function_body(source: str, name: str) -> str:
    match = re.search(r"^func " + re.escape(name) + r"\([^\n]*\)(?:\s*->\s*[^\n]+)?:\n", source, re.M)
    if not match:
        raise ValueError(f"required road function missing: {name}")
    start = match.end()
    next_func = re.search(r"^func ", source[start:], re.M)
    end = start + next_func.start() if next_func else len(source)
    return source[start:end]

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--screenshots", required=True, type=Path)
    args = parser.parse_args()
    errors: list[str] = []
    city_path = args.project / "scripts" / "city_generator.gd"
    if not city_path.is_file():
        errors.append("city_generator.gd is missing")
    else:
        source = city_path.read_text(encoding="utf-8")
        # These functions create visible world surfaces and must be authored GLB instances.
        # Return-typed GDScript signatures are supported by function_body().
        forbidden_geometry = {
            "_build_ring_roads": ("BoxMesh.new()", "MultiMesh.new()"),
            "_build_ring_sidewalks": ("BoxMesh.new()", "MultiMesh.new()"),
            "_build_radial_roads": ("BoxMesh.new()", "MultiMesh.new()"),
            "_build_road_surface_details": ("BoxMesh.new()", "CylinderMesh.new()", "MultiMesh.new()"),
            "_build_residential_street": ("BoxMesh.new()", "CylinderMesh.new()"),
            "_build_ground": ("BoxMesh.new()",),
        }
        for fn, forbidden in forbidden_geometry.items():
            try:
                body = function_body(source, fn)
                if any(token in body for token in forbidden):
                    errors.append(f"{fn} still creates procedural visible geometry {forbidden}; authored GLB assets are required")
            except ValueError as exc:
                errors.append(str(exc))

    for filename in REQUIRED_SHOTS:
        path = args.screenshots / filename
        if not path.is_file() or path.stat().st_size < 50000:
            errors.append(f"missing/undersized rendered capture: {filename}")
            continue
        try:
            with Image.open(path) as image:
                image.load()
                if image.width < 1280 or image.height < 720:
                    errors.append(f"{filename} resolution {image.width}x{image.height} is below 1280x720")
                    continue
                rgb = image.convert("RGB")
                colors = rgb.resize((160, 90)).getcolors(160 * 90)
                unique_colors = len(colors) if colors else 160 * 90
                stddev = sum(ImageStat.Stat(rgb).stddev) / 3.0
                if unique_colors < 180:
                    errors.append(f"{filename} has insufficient rendered color/detail variation ({unique_colors} sampled colors)")
                if stddev < 18.0:
                    errors.append(f"{filename} appears blank/flat (mean channel standard deviation {stddev:.1f})")
        except Exception as exc:
            errors.append(f"cannot decode {filename}: {exc}")

    if errors:
        print("VISUAL_QUALITY_GATE_FAILED")
        for error in errors:
            print(" - " + error)
        return 1
    print("VISUAL_QUALITY_GATE_PASSED: seven rendered captures and GLB road geometry checks verified.")
    print("NOTE: visual pass is a technical gate, not a claim of photorealism on target hardware.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
