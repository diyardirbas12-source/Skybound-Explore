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


## Poly Haven CC0 vegetation asset
- Runtime GLB downloaded by CI into `assets/polyhaven/tree_small_02.glb`: Tree Small 02 by Rico Cilliers (modeling) and Rob Tuytel (scanning/processing).
- Original source page: https://polyhaven.com/a/tree_small_02
- License: CC0 1.0 Universal. Poly Haven permits commercial use, modification and redistribution without attribution; creator/source details are retained here as provenance.
- CI downloads the glTF source through the public API, bundles dependencies into a self-contained GLB, caps textures at 1K and simplifies the tree for mobile use.
- The separate Poly Haven Street Lamp 01 download was removed because it was not referenced by the active scene; visible street-light poles are included in the required authored sidewalk/street-furniture GLB.

## Authored terrain, central park and clinic exterior
- `assets/terrain/flat_terrain_tile.glb`: 10 m square flat terrain tile, Innerscene original; https://www.innerscene.com/tools/library/3d-parts/10-m-square-flat-terrain-tile-f418f856. License: CC0 1.0. The repeatable 10 × 10 m textured turf/soil mesh is instanced in 10 × 10 tile chunks over the city.
- `assets/terrain/city_park_block_tile.glb`: City park block tile 120 × 120 m, Innerscene original; https://www.innerscene.com/tools/library/3d-parts/city-park-block-tile-120-x-120-m-dfd46071. License: CC0 1.0. The authored assembly contains lawn, crossing paths, pond, trees, streets and sidewalks.
- `assets/city_buildings/hospital_building.glb`: Hospital Building, tevy v2 LOD0; https://tevy.dev/models/hospital-building/v2/lod0.glb. License: CC0 1.0.
- CI pins all three source URLs and caps textures at 1K without decimating their authored geometry.

- `assets/urban_modular/city_street_lamp.glb`: City Street Lamp, tevy v1 LOD0, 9.12 m tall, 3,600 triangles; https://tevy.dev/models/city-street-lamp. License: CC0 1.0.

## Authored building interiors — CC0 1.0
- `assets/interiors/civic_house.glb`: Furnished Apartment Room, tevy v2 LOD0 — https://tevy.dev/models/apartment-room/v2/lod0.glb
- `assets/interiors/market_hall.glb`: Village Grocery Shop, tevy v2 LOD0 — https://tevy.dev/models/village-shop/v2/lod0.glb
- `assets/interiors/community_house.glb`: Meeting Room, tevy v2 LOD0 — https://tevy.dev/models/meeting-room/v2/lod0.glb
- `assets/interiors/clinic.glb`: Hospital Ward, tevy v2 LOD0 — https://tevy.dev/models/hospital-ward/v2/lod0.glb
- `assets/interiors/auto_workshop.glb`: Car Workshop, tevy v2 LOD0 — https://tevy.dev/models/workshop-building/v2/lod0.glb
- Source: tevy, https://tevy.dev/models. License: CC0 1.0 for all listed models. CI pins the versioned LOD0 download URLs and caps textures at 1K without simplifying the authored interior geometry.
- Runtime collision is supplied separately as physics-only collision shapes; no visible room walls, floors or furniture are generated from primitive meshes.

## Post-apocalyptic district GLBs
- `ruined_apartment_shell.glb` — Ruined Apartment Shell, tevy v2 LOD1: https://tevy.dev/models/ruined-apartment-shell/v2/lod1.glb
- `abandoned_warehouse.glb` — Abandoned Warehouse Interior, tevy v2 LOD1: https://tevy.dev/models/abandoned-warehouse/v2/lod1.glb
- `abandoned_fuel_station.glb` — Abandoned Fuel Station, tevy v2 LOD1: https://tevy.dev/models/abandoned-fuel-station/v2/lod1.glb
- `long_hanging_vine.glb`, `creeping_ivy.glb`, `large_rubble_heap.glb` — tevy vegetation and rubble models; pinned download URLs are recorded in `.github/workflows/godot-android.yml`.
- License: CC0 1.0 for all listed tevy assets. Models are optimized to a maximum 1K texture resolution, normalized to grounded Y-up pivots and reused as instances in the derelict district.

## Modern waterfront district GLBs
- `apartment_block.glb` — Apartment Block, tevy v2 LOD1: https://tevy.dev/models/apartment-block/v2/lod1.glb
- `korean_apartment_tower.glb` — Korean Apartment Tower, tevy v1 LOD1: https://tevy.dev/models/korean-apartment-tower/v1/lod1.glb
- `mixed_tenant_block.glb` — Mixed Tenant Block, tevy v1 LOD1: https://tevy.dev/models/mixed-tenant-block/v1/lod1.glb
- License: CC0 1.0. The three residential models form the eastern waterfront skyline, backed by a generated sea plane, promenade and seawall.


## Realistic downtown landmark buildings — CC0 1.0
- `tokyo_grid_tower.glb` — Tokyo Highrise Grid Facade Tower Kit; 8,356 triangles, 84 meshes, 10 materials and 23 textures; source describes a realistic stone-clad high-rise office tower. Source: https://3d.freegameui.net/en/models/tokyo-highrise-grid-facade-tower-kit
- `tokyo_rounded_corner.glb` — Tokyo Fashion Building Rounded Corner Kit; 11,796 triangles, 96 meshes, 6 materials and 16 textures; source describes a realistic curved retail tower. Source: https://3d.freegameui.net/en/models/tokyo-fashion-building-rounded-corner-kit
- `tokyo_tower_condominium.glb` — Tokyo Tower Condominium Kit; 2,982 triangles, 106 meshes, 16 materials and 8 textures (up to 2K); source describes a realistic 30–45-storey residential tower with balconies, 38.4 × 117.6 × 43.7 m. Source: https://3d.freegameui.net/en/models/tokyo-tower-condominium-kit
- Publisher: Free Game 3D Assets / freegameui.net. License: CC0 1.0 as declared on each asset page; free commercial use, modification and redistribution without attribution.
- CI downsizes textures to 1K, optimizes GLB geometry and normalizes grounded pivots before Godot import. These are authored realistic-style assets, not photogrammetry scans.

- Kenney Car Kit 3.1 (sedan, SUV, police vehicle GLBs): CC0 1.0. Pinned mirror: https://github.com/Papyszoo/CC0-Public-Domain-Models (revision 6eff5b79357bff6bf9b578f7a50b29d8cb42ed74); source pack: https://kenney.nl/assets/car-kit.


## Real-scale residential houses, detailed civilian cars and rigged people — CC BY 4.0
- Residential GLBs downloaded by CI into `assets/city_buildings/houses/`: Family House, Modern House, Stone Cottage, Bungalow, Townhouses and Mediterranean Villa.
- Creator/source: vinish.dev, https://vinish.dev/free-3d-models/houses
- Civilian vehicle GLBs downloaded into `assets/vehicles/`: Sport Sedan, Boxy Off-Roader, Rear-Engine Sports Coupe and Hot Hatchback, alongside the existing Executive Sedan and Luxury SUV.
- Creator/source: vinish.dev, https://vinish.dev/free-3d-models/realistic-cars
- Distinct animated pedestrian GLBs downloaded into `assets/people/`: Casual Man, Casual Woman, Business Man, Business Woman, Construction Worker, Soldier, Doctor and Runner Woman.
- Creator/source: vinish.dev, https://vinish.dev/free-3d-models/people
- License for all above models: Creative Commons Attribution 4.0 International. Commercial use and modification are permitted with attribution.
- Required credit: "Models by vinish.dev (https://vinish.dev/free-3d-models/), CC BY 4.0". Models are original authored game assets with textured materials and rigging where stated; they are not photogrammetry scans or copies of real-world branded products.
- CI simplifies the detailed vehicles and residential models for the target mobile GPU and limits texture dimensions to 1K. Human crowd models retain their authored PBR textures and embedded idle/walk/run clips.


## Authored urban assembly GLBs — CC0 1.0
- `assets/waterfront/waterfront_tile_with_promenade.glb`: Innerscene original, 120 × 120 m waterfront assembly with sea, stone quay, promenade, boardwalk, trees and mid-rise buildings. Pinned library item `waterfront-tile-with-promenade-be79c922`. CC0 1.0.
- `assets/urban_modular/sidewalk_and_street_furniture_kit.glb`: Innerscene original, 42.1 m paved sidewalk assembly with kerbs, lights, signals, bench, bin, bollards, shelter, kiosk, hydrant and tree pit. Pinned library item `sidewalk-and-street-furniture-kit-1d4f6cc5`. CC0 1.0.
- These original GLBs replace the former Python/trimesh procedural urban-prop exporter.
