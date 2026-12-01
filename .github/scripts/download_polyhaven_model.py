#!/usr/bin/env python3
"""Download a Poly Haven CC0 model as a self-contained GLB at a controlled texture resolution.

Poly Haven exposes glTF 2.0 plus its referenced buffer/images through its public API.
This script preserves relative paths, bundles the result with glTF-Transform, and
fails closed if the API layout or any external dependency is unexpected.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import shutil
import urllib.parse
import urllib.request

API = "https://api.polyhaven.com"
USER_AGENT = "SkyboundExplore-AssetPipeline/1.0 (Godot Android game asset import)"


def get_json(url: str) -> dict:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.loads(response.read().decode("utf-8"))


def download(url: str, destination: Path, expected_md5: str | None = None) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    digest = hashlib.md5()
    with urllib.request.urlopen(request, timeout=180) as response, destination.open("wb") as output:
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            output.write(chunk)
            digest.update(chunk)
    if destination.stat().st_size < 128:
        raise RuntimeError(f"Downloaded file is unexpectedly small: {destination}")
    if expected_md5 and digest.hexdigest().lower() != expected_md5.lower():
        raise RuntimeError(f"MD5 mismatch for {destination.name}: {digest.hexdigest()} != {expected_md5}")


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit("usage: download_polyhaven_model.py ASSET_ID OUTPUT_GLB RESOLUTION")
    asset_id, output_name, resolution = sys.argv[1:]
    if resolution not in {"1k", "2k", "4k"}:
        raise SystemExit("resolution must be 1k, 2k, or 4k")

    metadata = get_json(f"{API}/assets")
    if asset_id not in metadata or metadata[asset_id].get("type") != 2:
        raise RuntimeError(f"Poly Haven model asset not found: {asset_id}")
    files = get_json(f"{API}/files/{urllib.parse.quote(asset_id)}")
    gltf_resolutions = files.get("gltf") or files.get("model", {}).get("gltf")
    if not isinstance(gltf_resolutions, dict):
        raise RuntimeError(f"Poly Haven did not provide a glTF model for {asset_id}")
    chosen = gltf_resolutions.get(resolution) or gltf_resolutions.get("1k")
    if not isinstance(chosen, dict) or not isinstance(chosen.get("gltf"), dict):
        raise RuntimeError(f"Poly Haven glTF files missing at {resolution} for {asset_id}")

    gltf_entry = chosen["gltf"]
    output_path = Path(output_name).resolve()
    work_dir = output_path.parent / (output_path.stem + "_source")
    work_dir.mkdir(parents=True, exist_ok=True)
    gltf_url = gltf_entry.get("url")
    if not gltf_url:
        raise RuntimeError(f"Missing glTF URL for {asset_id}")
    gltf_name = Path(urllib.parse.urlparse(gltf_url).path).name
    if not gltf_name.lower().endswith(".gltf"):
        raise RuntimeError(f"Expected a .gltf source file, got {gltf_name}")
    gltf_path = work_dir / gltf_name
    download(gltf_url, gltf_path, gltf_entry.get("md5"))

    includes = gltf_entry.get("include") or {}
    for relative_name, file_info in includes.items():
        if not isinstance(file_info, dict) or not file_info.get("url"):
            raise RuntimeError(f"Invalid dependency entry for {asset_id}: {relative_name}")
        relative_path = Path(relative_name)
        if relative_path.is_absolute() or ".." in relative_path.parts:
            raise RuntimeError(f"Unsafe dependency path from Poly Haven: {relative_name}")
        download(file_info["url"], work_dir / relative_path, file_info.get("md5"))

    document = json.loads(gltf_path.read_text(encoding="utf-8"))
    for entry in document.get("buffers", []) + document.get("images", []):
        uri = entry.get("uri")
        if uri and not uri.startswith("data:"):
            resolved = (work_dir / urllib.parse.unquote(uri)).resolve()
            if work_dir.resolve() not in resolved.parents and resolved != work_dir.resolve():
                raise RuntimeError(f"glTF dependency escapes source directory: {uri}")
            if not resolved.is_file():
                raise RuntimeError(f"Missing glTF dependency: {uri}")

    subprocess.run(["npx", "--yes", "@gltf-transform/cli", "copy", str(gltf_path), str(output_path)], check=True)
    if not output_path.is_file() or output_path.stat().st_size < 1000:
        raise RuntimeError(f"GLB bundling failed: {output_path}")

    # The source .gltf and its 2K image/buffer dependencies are only build inputs.
    # Leaving this directory inside res:// makes Godot import and package both the
    # raw source scene and the optimized self-contained GLB, duplicating tens of MB.
    shutil.rmtree(work_dir)

    print(
        "POLYHAVEN_GLB_OK "
        f"id={asset_id} name={metadata[asset_id].get('name')} "
        f"license=CC0-1.0 resolution={resolution} "
        f"bytes={output_path.stat().st_size} source_files={1 + len(includes)}"
    )


if __name__ == "__main__":
    main()
