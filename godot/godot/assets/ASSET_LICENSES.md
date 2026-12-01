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


## Town Midrise Office External Stair Building
- Integrated asset: `town_midrise_office.glb`.
- Source: https://3d.freegameui.net/en/models/town-midrise-office-external-stair-building
- License: CC0 1.0 (the asset page explicitly identifies the model as CC0/public domain and permits commercial use, modification and redistribution).
- Format and reported size: GLB, approximately 5.5 MB; 36,504 triangles, 16 textures up to 2K.
- The model is described by its source as a realistic mid-rise office / tenant building.
- Download URL is pinned to the asset's immutable file identifier in the CI workflow.

## MakeHuman / CharacterCreator rigged human assets
- Integrated runtime exports downloaded by CI from the pinned CharacterCreator revision:
  `https://github.com/kblood/CharacterCreator/tree/852e48f316b90a0937234886630e4fb4cdfd1f78/output`
- Files: `human_base_anim.glb` (base human, face parts and baked animation clips), `hair_short02.glb`, `clothing_tshirt.glb`, `clothing_jeans.glb`, and `clothing_shoes.glb`.
- The CharacterCreator project documents the MakeHuman core body, rig, skin, eyes, brows, lashes, teeth, tongue, hair and listed system clothing assets as CC0 1.0; generated exports are identified by the project as CC0. Third-party/community assets are excluded from this integration.
- CharacterCreator generator code is GPL-3.0-or-later and MakeHuman source code is AGPL; neither generator code nor Blender add-ons are shipped in this game. Only exported runtime GLB assets are downloaded.
- The upstream CharacterCreator project notes that Godot import has not been verified by its maintainers. This project therefore validates the imported GLBs, skeleton, animation clips and attached skinned meshes in its own Godot CI before packaging.
- The source project describes the clothing catalogue as prototype quality; the chosen outfit is a starter outfit, not a claim of fully simulated cloth.

## Grab3D Cozy Buildings Kit — CC0 1.0
- Runtime GLBs downloaded by the Android CI into `assets/city_buildings/`:
  - `office_building.glb` — six-storey office building with blue ribbon glazing and rooftop terrace.
  - `mixed_use_building.glb` — four-storey mixed-use retail/residential building with balconies and roof terrace.
  - `skyscraper.glb` — stepped office tower with glass grid facade and rooftop spire.
- Source: Grab3D, Cozy Buildings Kit; direct model pages: https://grab3d.com/models/buildings/office-building/ , https://grab3d.com/models/buildings/mixed-use-building/ , https://grab3d.com/models/buildings/skyscraper/
- License: CC0 1.0 Universal, public domain; free commercial use, modification and redistribution.
- These are textured, detailed game-ready models, but the source kit classifies them as lightweight/stylized rather than photorealistic. They are used as landmark variations, not as a claim of photogrammetric realism.

## Broadleaf tree models — CC BY 4.0
- Runtime GLBs downloaded by CI into `assets/trees/`: Beech Tree, Sugar Maple and Plane Tree.
- Creator: vinish.dev. Source library: https://vinish.dev/free-3d-models/broadleaf-trees
- License: Creative Commons Attribution 4.0 International. Commercial use and modification are permitted with attribution.
- Required credit: "Broadleaf tree models by vinish.dev (https://vinish.dev/free-3d-models/), CC BY 4.0". The models are authored species-style game assets, not photogrammetry scans.


## Poly Haven CC0 hero street and vegetation assets
- Runtime GLBs downloaded by CI from the official Poly Haven public API into `assets/polyhaven/`:
  - `street_lamp_01.glb` — Street Lamp 01 by Josh Dean; 3.9 m tall, approximately 31k source triangles; cast-iron body, glass panes, exposed bulb and weathered finish.
  - `tree_small_02.glb` — Tree Small 02 by Rico Cilliers (modeling) and Rob Tuytel (scanning/processing); approximately 4.6 m tall and 5M source triangles before mobile optimization.
- Original source pages: https://polyhaven.com/a/street_lamp_01 and https://polyhaven.com/a/tree_small_02
- License: CC0 1.0 Universal for both assets. Poly Haven permits commercial use, modification and redistribution without attribution; creator/source details are retained here as provenance.
- CI downloads glTF at 2K, bundles dependencies into self-contained GLB files, caps textures at 1K, and simplifies the hero tree for mobile use. The street lamp retains its authored geometry.
- Placement: six high-detail street lamps are used among the outer-ring fixtures; Poly Haven Tree Small 02 is one of the park tree variants. The lighter existing broadleaf models remain as additional species.
- The tree is simplified for Android. It is not shipped at its original 5M-triangle source density.


## Post-apocalyptic district GLBs
- `ruined_apartment_shell.glb` — Ruined Apartment Shell, tevy, v2 LOD1, pinned source: https://tevy.dev/models/ruined-apartment-shell/v2/lod1.glb
- `abandoned_apartment_block.glb`, `abandoned_hospital.glb`, `abandoned_factory.glb`, `ivy_covered_wall.glb` — vinish.dev authored models, source library: https://vinish.dev/free-3d-models/abandoned-buildings and https://vinish.dev/free-3d-models/vines-and-ivy
- tevy model license: CC0 1.0. vinish.dev models: CC BY 4.0; required credit: "Models by vinish.dev (https://vinish.dev/free-3d-models/), CC BY 4.0". Models are optimized for Android and normalized to grounded Y-up pivots during CI.

## Modern waterfront district GLBs
- `balcony_apartment_building.glb`, `stepped_terrace_apartments.glb`, `modern_apartment_building.glb` — vinish.dev, https://vinish.dev/free-3d-models/apartment-buildings
- License: CC BY 4.0; required credit: "Apartment building models by vinish.dev (https://vinish.dev/free-3d-models/), CC BY 4.0".
- All imported models are optimized to 1K maximum texture resolution, grounded at Y=0, placed in the eastern waterfront district and given simple static collision proxies. The district includes a water plane, promenade and seawall.
