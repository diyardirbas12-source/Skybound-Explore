# Modular Urban GLB Props

Generated deterministically by `.github/scripts/generate_urban_assets.py` during the Android CI build.

## Assets

| GLB | Approximate role | Scale / pivot |
|---|---|---|
| `street_bench.glb` | Timber-and-steel public bench | metres; ground pivot at Y=0 |
| `street_bin.glb` | Municipal waste bin | metres; ground pivot at Y=0 |
| `street_lamp_modular.glb` | Five-metre street lamp | metres; ground pivot at Y=0 |
| `bus_shelter.glb` | Modular glazed bus shelter | metres; ground pivot within 1 cm of Y=0 |

All meshes use glTF 2.0 PBR metallic-roughness material factors and contain no baked lighting. Geometry is composed from closed box and cylinder primitives and checked for watertightness by the generator.

## Important quality note

This is a first modular environment-prop pack, not a photoreal asset library. Current GLBs use material factors rather than complete Albedo/Normal/Roughness/Metallic/AO texture sets; the glazing and fine surface wear are simplified. They are intended as a tested integration milestone and a base for later high-resolution texture and detail passes.

## Licensing

The meshes are original procedural geometry generated for this repository. The generator uses the MIT-licensed `trimesh` Python library at build time; no external model files are copied into this pack.
