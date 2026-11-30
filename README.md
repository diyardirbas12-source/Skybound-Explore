# Skybound Explorer — Open World City

**Active project:** Godot 4.7.2 stable · GDScript · Android ARM64 · Cloud builds with GitHub Actions.

This repository is transitioning from its earlier Unreal Engine prototype to an open-source Godot implementation. The previous Unreal files are retained for reference; the active Android project is in **`godot/godot/`**.

## Current Godot foundation
- Radial city blockout generator with concentric road rings, radial avenues, district blocks and a central plaza.
- Third-person CharacterBody3D controller, spring-arm camera, keyboard controls and initial Android touch controls.
- Android export preset using the Compatibility renderer.
- Cloud Android export workflow: `.github/workflows/godot-android.yml`.

## Important status
This is an early technical foundation, **not a completed open-world game**. The generated buildings and player capsule are temporary greybox geometry. No final photorealistic GLB characters, architecture kits, vehicles, pedestrians, interiors, save system or tested device build are claimed as complete yet. These will be implemented and verified in later development passes.

## Build
Open `godot/godot/project.godot` with Godot 4.7.2. The GitHub Actions workflow exports an Android APK and uploads it as an artifact when the build succeeds.

## Open-source policy
Project scripts are intended to be MIT-licensed. Godot is MIT-licensed. External models, textures, animations and audio must have a verified compatible license and be recorded in `ASSET_LICENSE_REGISTER.csv` before inclusion. Do not assume that a model is reusable merely because it is downloadable.
