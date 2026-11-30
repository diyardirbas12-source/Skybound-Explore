#!/usr/bin/env python3
"""Bake imported GLB node transforms and move its mesh bounds to a Y-up ground pivot."""
from pathlib import Path
import sys
import trimesh

path = Path(sys.argv[1] if len(sys.argv) > 1 else "godot/godot/assets/town_midrise_office.glb")
source = trimesh.load(path, force="scene", process=False)
if not isinstance(source, trimesh.Scene) or not source.geometry:
    raise RuntimeError("Office GLB did not load as a non-empty scene")

flattened = trimesh.Scene()
for index, node_name in enumerate(list(source.graph.nodes_geometry)):
    transform, geometry_name = source.graph.get(node_name)
    mesh = source.geometry[geometry_name].copy()
    mesh.apply_transform(transform)
    flattened.add_geometry(mesh, geom_name=f"office_part_{index:03d}", node_name=f"office_part_{index:03d}")

bounds = flattened.bounds
if bounds is None:
    raise RuntimeError("Office GLB has no measurable bounds")
size = bounds[1] - bounds[0]
if min(size) <= 0.01 or size[1] < 2.0:
    raise RuntimeError(f"Office GLB dimensions are invalid or not Y-up: {size.tolist()}")

# Center horizontally and place the lowest geometry vertex on Y=0.
offset = [-float((bounds[0][0] + bounds[1][0]) * 0.5), -float(bounds[0][1]), -float((bounds[0][2] + bounds[1][2]) * 0.5)]
for mesh in flattened.geometry.values():
    mesh.apply_translation(offset)

flattened.export(path)
check = trimesh.load(path, force="scene", process=False)
check_bounds = check.bounds
check_size = check_bounds[1] - check_bounds[0]
if abs(float(check_bounds[0][1])) > 0.025:
    raise RuntimeError(f"Normalized office pivot is not grounded: {check_bounds.tolist()}")
if min(check_size) <= 0.01:
    raise RuntimeError(f"Normalized office GLB is degenerate: {check_size.tolist()}")
print(f"OFFICE_GLB_NORMALIZED_OK bounds={check_bounds.tolist()} size={check_size.tolist()} bytes={path.stat().st_size}")
