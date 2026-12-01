#!/usr/bin/env python3
"""Bake GLB node transforms and normalize a Y-up model to a centered ground pivot."""
from pathlib import Path
import sys
import trimesh

if len(sys.argv) not in (2, 3):
    raise SystemExit("usage: normalize_grounded_glb.py MODEL.glb [MINIMUM_HEIGHT]")
path = Path(sys.argv[1])
minimum_height = float(sys.argv[2]) if len(sys.argv) == 3 else 2.0
scene = trimesh.load(path, force="scene", process=False)
if not isinstance(scene, trimesh.Scene) or not scene.geometry:
    raise RuntimeError(f"GLB is empty or not a scene: {path}")

flattened = trimesh.Scene()
for index, node_name in enumerate(list(scene.graph.nodes_geometry)):
    transform, geometry_name = scene.graph.get(node_name)
    mesh = scene.geometry[geometry_name].copy()
    mesh.apply_transform(transform)
    flattened.add_geometry(mesh, geom_name=f"part_{index:03d}", node_name=f"part_{index:03d}")

bounds = flattened.bounds
if bounds is None:
    raise RuntimeError(f"GLB has no measurable bounds: {path}")
size = bounds[1] - bounds[0]
if min(size) <= 0.01 or size[1] < minimum_height:
    raise RuntimeError(f"GLB dimensions are invalid or not Y-up: {size.tolist()}")

offset = [-float((bounds[0][0] + bounds[1][0]) * 0.5), -float(bounds[0][1]), -float((bounds[0][2] + bounds[1][2]) * 0.5)]
for mesh in flattened.geometry.values():
    mesh.apply_translation(offset)
flattened.export(path)

check = trimesh.load(path, force="scene", process=False)
check_bounds = check.bounds
check_size = check_bounds[1] - check_bounds[0]
if abs(float(check_bounds[0][1])) > 0.025 or min(check_size) <= 0.01 or check_size[1] < minimum_height:
    raise RuntimeError(f"Normalized GLB pivot/bounds invalid: {check_bounds.tolist()}")
print(f"GLB_GROUNDED_OK path={path.name} bounds={check_bounds.tolist()} size={check_size.tolist()} bytes={path.stat().st_size}")
