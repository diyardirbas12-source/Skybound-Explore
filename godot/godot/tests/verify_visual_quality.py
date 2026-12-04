#!/usr/bin/env python3
"""Fail CI when captures are absent or any non-sky visual asset is procedurally meshed.

Passing proves the required GLB-backed scene checks and screenshot capture ran. It is
not a subjective photorealism certificate; target-device visual review remains mandatory.
"""
from __future__ import annotations

import argparse
import hashlib
import json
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
    parser.add_argument("--report", required=True, type=Path)
    args = parser.parse_args()
    errors: list[str] = []
    # Scan every authored Godot script and scene, not just the city generator.
    # A non-sky visual primitive anywhere in the project violates the GLB-only rule.
    forbidden_mesh_constructors = (
        "BoxMesh.new()", "CylinderMesh.new()", "SphereMesh.new()",
        "PlaneMesh.new()", "CapsuleMesh.new()", "PrismMesh.new()",
        "QuadMesh.new()", "TorusMesh.new()", "TextMesh.new()",
        "RibbonTrailMesh.new()", "TubeTrailMesh.new()", "ImmediateMesh.new()",
        "ArrayMesh.new()", "SurfaceTool.new()",
    )
    source_files = sorted(
        path for suffix in ("*.gd", "*.tscn")
        for path in args.project.rglob(suffix)
        if ".godot" not in path.parts and ".import" not in path.name
    )
    if not source_files:
        errors.append("no authored Godot source/scene files found for the GLB-only scan")
    city_source_path = args.project / "scripts" / "city_generator.gd"
    main_scene_path = args.project / "scenes" / "main.tscn"
    project_config_path = args.project / "project.godot"
    try:
        city_source = city_source_path.read_text(encoding="utf-8")
        main_scene = main_scene_path.read_text(encoding="utf-8")
        project_config = project_config_path.read_text(encoding="utf-8")
        if "PhysicalSkyMaterial.new()" not in city_source or "ProceduralSkyMaterial" in city_source:
            errors.append("the environment must use physical atmospheric sky scattering, not a procedural sky")
        if "Environment.TONE_MAPPER_ACES" not in city_source:
            errors.append("ACES tone mapping is not configured")
        if "env.glow_enabled = true" not in city_source:
            errors.append("HDR bloom/glow is not enabled")
        if "CameraAttributesPractical" not in main_scene or "dof_blur_far_enabled = true" not in main_scene:
            errors.append("camera depth-of-field is not configured")
        if "CinematicVignette" not in main_scene or "ShaderMaterial_cinematic_vignette" not in main_scene:
            errors.append("cinematic vignette post-processing is missing")
        if 'renderer/rendering_method.mobile="mobile"' not in project_config:
            errors.append("Android must use the Godot Mobile renderer for the configured post-processing path")
    except (OSError, UnicodeDecodeError) as exc:
        errors.append(f"cannot inspect required lighting/post-processing configuration: {exc}")
    for source_path in source_files:
        try:
            source = source_path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as exc:
            errors.append(f"cannot inspect authored scene source {source_path}: {exc}")
            continue
        relative = source_path.relative_to(args.project)
        for token in forbidden_mesh_constructors:
            if token in source:
                errors.append(f"{relative}: procedural visual geometry remains: {token}; use authored GLB assets")
        # Godot text scenes may embed primitive Mesh resources without GDScript constructors.
        for resource_type in (
            "BoxMesh", "CylinderMesh", "SphereMesh", "PlaneMesh", "CapsuleMesh",
            "PrismMesh", "QuadMesh", "TorusMesh", "TextMesh", "ImmediateMesh", "ArrayMesh",
        ):
            if re.search(r'\[sub_resource\s+type="' + re.escape(resource_type) + r'"', source):
                errors.append(f"{relative}: embedded procedural visual resource remains: {resource_type}")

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

    # Write a machine-readable pass token only after every source and screenshot
    # check succeeds. The downstream release gate requires this exact report.
    captures = []
    for filename in REQUIRED_SHOTS:
        path = args.screenshots / filename
        with Image.open(path) as image:
            captures.append({
                "file": filename,
                "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                "width": image.width,
                "height": image.height,
                "bytes": path.stat().st_size,
            })
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({
        "schema": "skybound-visual-acceptance/v1",
        "status": "passed",
        "checks": {
            "no_procedural_visual_mesh_constructors_in_city_generator": True,
            "required_rendered_captures_present_and_decodable": True,
            "capture_resolution_and_detail_thresholds_passed": True,
            "physical_atmospheric_sky_and_aces": True,
            "bloom_depth_of_field_and_vignette_wired": True,
            "android_mobile_renderer_configured": True,
        },
        "captures": captures,
        "note": "Automated technical acceptance only; it does not certify subjective photorealism or target-device performance."
    }, indent=2) + "\n", encoding="utf-8")
    print("VISUAL_QUALITY_GATE_PASSED: seven rendered captures and procedural-geometry scan verified.")
    print("VISUAL_ACCEPTANCE_REPORT_WRITTEN: " + str(args.report))
    print("NOTE: technical acceptance is not a subjective photorealism certificate.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
