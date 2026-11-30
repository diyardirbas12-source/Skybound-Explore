#!/usr/bin/env python3
"""Build a compact, deterministic PBR-ready modular street prop pack for Godot 4.
All dimensions are metres; every asset is centred on the ground plane (Y=0).
"""
from pathlib import Path
import math
import trimesh

OUT = Path("godot/godot/assets/urban_modular")
OUT.mkdir(parents=True, exist_ok=True)

def material(rgb, metallic=0.0, roughness=0.8, alpha=255):
    return trimesh.visual.material.PBRMaterial(
        baseColorFactor=[rgb[0], rgb[1], rgb[2], alpha],
        metallicFactor=metallic, roughnessFactor=roughness)

STEEL = material((68, 76, 80), .72, .42)
PAINT = material((42, 52, 55), .35, .62)
WOOD = material((112, 82, 55), 0.0, .88)
GLASS = material((105, 139, 150), .05, .24, 190)
LAMP = material((185, 170, 130), .25, .32)
RUBBER = material((38, 39, 37), 0.0, .96)

def box(size, pos, mat):
    mesh = trimesh.creation.box(extents=size)
    mesh.apply_translation(pos)
    mesh.visual = trimesh.visual.TextureVisuals(material=mat)
    return mesh

def cylinder(radius, height, pos, mat, sections=20):
    mesh = trimesh.creation.cylinder(radius=radius, height=height, sections=sections)
    mesh.apply_transform(trimesh.transformations.rotation_matrix(math.pi / 2, [1, 0, 0]))
    mesh.apply_translation(pos)
    mesh.visual = trimesh.visual.TextureVisuals(material=mat)
    return mesh

def write(name, parts):
    scene = trimesh.Scene()
    for i, mesh in enumerate(parts):
        scene.add_geometry(mesh, geom_name=f"{name}_{i:02d}", node_name=f"{name}_{i:02d}")
    path = OUT / f"{name}.glb"
    scene.export(path)
    check = trimesh.load(path, force="scene")
    if not check.geometry or not all(mesh.is_watertight for mesh in check.geometry.values()):
        raise RuntimeError(f"{name}: empty or non-manifold mesh")
    bounds = check.bounds
    if bounds is None or bounds[0][1] < -0.03 or bounds[0][1] > 0.03:
        raise RuntimeError(f"{name}: pivot/base is not at Y=0: {bounds}")
    if path.stat().st_size < 500:
        raise RuntimeError(f"{name}: GLB unexpectedly small")
    print(f"URBAN_GLB_OK {path} bytes={path.stat().st_size} parts={len(check.geometry)} bounds={bounds.tolist()}")

# Timber-and-steel public bench, 1.62 m wide.
parts = []
for x in (-.62, -.21, .21, .62):
    parts.extend([box((.38, .055, .42), (x, .48, 0), WOOD),
                  box((.38, .055, .42), (x, .95, -.22), WOOD)])
for x in (-.72, .72):
    parts.extend([box((.09, .48, .08), (x, .24, .15), STEEL),
                  box((.09, .78, .08), (x, .66, -.20), STEEL)])
write("street_bench", parts)

# Lidded municipal waste bin, 0.56 x 0.88 x 0.56 m.
parts = [box((.48, .72, .48), (0, .36, 0), PAINT),
         box((.56, .09, .56), (0, .77, 0), STEEL),
         box((.32, .12, .025), (0, .55, .247), RUBBER)]
for x in (-.17, .17):
    parts.append(box((.025, .5, .025), (x, .36, .25), STEEL))
write("street_bin", parts)

# Five-metre street light with arm and enclosed luminaire.
parts = [cylinder(.20, .18, (0, .09, 0), STEEL),
         cylinder(.085, 4.7, (0, 2.52, 0), PAINT, 16),
         box((.07, .07, 1.05), (0, 4.82, -.48), STEEL),
         box((.34, .12, .42), (0, 4.73, -.97), LAMP),
         box((.26, .045, .34), (0, 4.64, -.97), GLASS)]
write("street_lamp_modular", parts)

# Modular bus shelter with side/rear glazing, canopy and public seat.
parts = [box((4.3, .12, 1.55), (0, 2.48, 0), PAINT),
         box((4.2, .06, .07), (0, 1.25, -.72), STEEL),
         box((4.2, .06, .07), (0, 1.25, .72), STEEL),
         box((.07, 2.35, 1.45), (-2.05, 1.28, 0), GLASS),
         box((.07, 2.35, 1.45), (2.05, 1.28, 0), GLASS),
         box((4.05, 2.25, .045), (0, 1.28, -.72), GLASS),
         box((3.2, .12, .48), (0, .82, .32), WOOD),
         box((3.6, .12, .12), (0, .76, .32), STEEL)]
for x in (-1.95, 1.95):
    parts.append(box((.09, 2.45, .09), (x, 1.22, .69), STEEL))
write("bus_shelter", parts)
