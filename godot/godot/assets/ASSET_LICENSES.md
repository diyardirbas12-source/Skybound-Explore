# Asset licenses — Skybound Explorer

## Kenney City Kit Suburban (GLB)
- Assets integrated: `building-type-a.glb`, `building-type-b.glb`, `building-type-c.glb`.
- Original creator/source: Kenney, City Kit Suburban.
- License: CC0 1.0 Universal, as declared in the source collection README.
- Source mirror and pinned revision used by CI:
  https://github.com/petroulacl/fps-buildings-env-kit/tree/1dd8e932402deb82422920df2e7fd079391e55d3/buildings/kenney-city-kit-suburban/Models/GLB%20format
- The source collection states that Kenney City Kit Suburban is CC0 / Public Domain and allows personal and commercial use. Attribution is not required; credit is retained here for provenance.
- The CI workflow downloads the three binary GLBs from the pinned revision before Godot import/export. This keeps large binary assets out of ordinary source commits while ensuring they are packaged in the Android build.
- Visual style: stylized / low-poly. These are not photorealistic assets.

## Other source collection materials
The upstream collection README identifies Quaternius vegetation, Poly Haven HDRIs and ambientCG PBR ground textures as CC0. They are not claimed as integrated unless files are explicitly added to the project.
