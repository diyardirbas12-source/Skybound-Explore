# Android Device Performance Profile — Infinix HOT 60i

## Target device
- SoC: MediaTek Helio G81 Ultimate
- GPU: Mali-G52 MC2
- Physical memory: 4 GB
- User-reported memory extension: +4 GB virtual; not counted as physical RAM
- Display: 720 × 1600
- Target ABI: arm64-v8a
- Engine: Godot 4.7.2

## Expanded city layout
- Radial city diameter: 920 m (city radius 460 m).
- Seven concentric road rings: 42, 88, 145, 205, 300, 390 and 445 m.
- Twelve radial avenues connect the central districts to the outer edge.
- Three outer neighbourhood belts are authored around 260, 345 and 425 m, with western derelict and eastern waterfront sectors kept distinct.
- The full map footprint is larger than the active gameplay area; future sector streaming must prevent distant buildings from remaining fully active.

## Runtime policy
Virtual-memory expansion is not equivalent to physical RAM. The game must fit within Android's real process-memory budget and leave headroom for the OS, audio, graphics-driver allocations and background services.

- Start Android sessions at the Low quality tier.
- Promote quality only after sustained frame-rate headroom.
- Reduce crowd and traffic counts before reducing player and near-field asset quality.
- Keep distant geometry on lower LODs and unload sectors outside the active streaming radius.
- Avoid full-resolution shadow maps, expensive screen-space effects and dense transparent particles on this device.
- Target 30 FPS sustained. 60 FPS is an optional profile for stronger devices, not a requirement for this handset.
- Export arm64-v8a only for the current Android preset.

## Initial tier budgets

| System | Low (startup) | Balanced | High |
|---|---:|---:|---:|
| Active pedestrians | 6 | 12 | 18 |
| Active traffic vehicles | 3 | 6 | 9 |
| Directional shadows | Off | On, short range | On, longer range |
| World detail | Near-field high, distant LOD | Near-field high, distant LOD | Near-field high, distant LOD |
| Frame target | 30 FPS | 30 FPS | 30 FPS |

These are initial engineering limits, not measured performance claims. Tune them only from repeatable Android profiling on the target device.

## Validation gates
1. Godot headless import succeeds.
2. Automated world, collision, traffic and interior tests pass.
3. Android arm64 APK export succeeds.
4. APK installs and launches on an Infinix HOT 60i.
5. A 20-minute roaming and traffic test shows no crash, runaway memory growth or severe thermal throttling.
6. Record average FPS, 1% low FPS, peak process memory and device temperature before changing tier limits.

## Free and licensing policy
- Godot Engine: MIT.
- Project code: MIT.
- External runtime assets: CC0, MIT or CC-BY with required attribution only.
- Do not bundle assets with unclear or incompatible licenses.
- Record exact source URL, author and license for every imported external asset.
- No paid APIs, subscriptions or runtime network services are required.
