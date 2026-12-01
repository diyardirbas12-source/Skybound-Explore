#!/usr/bin/env python3
"""Normalize the legacy office GLB using the material-preserving glTF pipeline."""
from pathlib import Path
import subprocess
import sys

path = Path(sys.argv[1] if len(sys.argv) > 1 else "godot/godot/assets/town_midrise_office.glb")
subprocess.run(
    [sys.executable, ".github/scripts/normalize_grounded_glb.py", str(path)],
    check=True,
)
