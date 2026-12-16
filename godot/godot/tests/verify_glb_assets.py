#!/usr/bin/env python3
"""Fail closed when any required authored GLB is missing, empty, or malformed."""
from __future__ import annotations
import argparse
import struct
from pathlib import Path

REQUIRED = (
    "assets/kenney_city_kit/building-type-a.glb",
    "assets/kenney_city_kit/building-type-b.glb",
    "assets/kenney_city_kit/building-type-c.glb",
    "assets/town_midrise_office.glb",
    *(f"assets/people/{name}.glb" for name in (
        "casual-man", "casual-woman", "business-man", "business-woman",
        "construction-worker", "soldier", "doctor", "runner-woman")),
    *(f"assets/vehicles/{name}.glb" for name in (
        "sedan", "suv", "police", "sport-sedan", "boxy-off-roader",
        "rear-engine-sports-coupe", "hot-hatchback")),
    *(f"assets/trees/{name}.glb" for name in ("beech_tree", "sugar_maple", "plane_tree")),
    *(f"assets/city_buildings/{name}.glb" for name in (
        "office_building", "mixed_use_building", "skyscraper",
        "residential_house")),
    *(f"assets/city_buildings/houses/{name}.glb" for name in (
        "family-house", "modern-house", "stone-cottage", "bungalow",
        "townhouses", "mediterranean-villa")),
    *(f"assets/city_scenes/{name}.glb" for name in (
        "new_york_midtown_avenue", "new_york_brownstone_street",
        "dubai_marina", "paris_boulevard_and_arch")),
    *(f"assets/ruins/{name}.glb" for name in (
        "ruined_apartment_shell", "abandoned_warehouse", "abandoned_fuel_station",
        "long_hanging_vine", "creeping_ivy", "large_rubble_heap")),
    *(f"assets/waterfront/{name}.glb" for name in (
        "apartment_block", "korean_apartment_tower", "mixed_tenant_block")),
    *(f"assets/character/{name}.glb" for name in (
        "human_base_anim", "hair_short02", "hair_short04", "hair_afro01",
        "hair_bob01", "hair_long01", "clothing_tshirt", "clothing_jeans",
        "clothing_shoes", "clothing_hoodie", "clothing_jacket",
        "clothing_shirt", "clothing_trenchcoat")),
    "assets/roads/four_lane_city_road.glb",
    "assets/roads/scramble_crossing_junction.glb",
    "assets/polyhaven/tree_small_02.glb",
    "assets/polyhaven/jacaranda_tree.glb",
    "assets/polyhaven/island_tree_01.glb",
    "assets/waterfront/waterfront_tile_with_promenade.glb",
    "assets/urban_modular/sidewalk_and_street_furniture_kit.glb",
    "assets/urban_modular/city_street_lamp.glb",
    "assets/interiors/civic_house.glb",
    "assets/interiors/market_hall.glb",
    "assets/interiors/community_house.glb",
    "assets/interiors/clinic.glb",
    "assets/interiors/auto_workshop.glb",
    "assets/terrain/flat_terrain_tile.glb",
    "assets/terrain/city_park_block_tile.glb",
    "assets/city_buildings/hospital_building.glb",
)

def valid_glb(path: Path) -> bool:
    try:
        with path.open("rb") as stream:
            header = stream.read(12)
        if len(header) != 12:
            return False
        magic, version, declared_length = struct.unpack("<4sII", header)
        return magic == b"glTF" and version == 2 and declared_length == path.stat().st_size
    except OSError:
        return False

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True, type=Path)
    root = parser.parse_args().project
    errors: list[str] = []
    for relative in REQUIRED:
        path = root / relative
        if not path.is_file():
            errors.append(f"required authored GLB is missing: {relative}")
        elif path.stat().st_size < 512 or not valid_glb(path):
            errors.append(f"required authored GLB is empty or malformed: {relative}")
    asset_root = root / "assets"
    for path in sorted(asset_root.rglob("*.glb")):
        if not valid_glb(path):
            errors.append(f"malformed GLB in packaged asset tree: {path.relative_to(root)}")
    if errors:
        print("GLB_ASSET_INTEGRITY_FAILED")
        for error in errors:
            print(" - " + error)
        return 1
    print(f"GLB_ASSET_INTEGRITY_PASSED: {len(REQUIRED)} mandatory authored assets and all bundled GLBs validated.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
