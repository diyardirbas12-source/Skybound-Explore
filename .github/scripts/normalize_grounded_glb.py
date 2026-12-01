#!/usr/bin/env python3
"""Compatibility wrapper for the material-preserving glTF-Transform normalizer."""
import subprocess
import sys

if len(sys.argv) not in (2, 3):
    raise SystemExit("usage: normalize_grounded_glb.py MODEL.glb [MINIMUM_HEIGHT]")
subprocess.run(
    ["node", ".github/scripts/normalize_grounded_glb.mjs", *sys.argv[1:]],
    check=True,
)
