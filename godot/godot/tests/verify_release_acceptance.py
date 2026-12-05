#!/usr/bin/env python3
"""Fail the release unless both rendered visual acceptance and Android export pass."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import zipfile
from pathlib import Path

REQUIRED_SHOTS = (
    "SkyboundExplorer-World.png",
    "SkyboundExplorer-Overhead.png",
    "SkyboundExplorer-Ruins.png",
    "SkyboundExplorer-Waterfront.png",
    "SkyboundExplorer-Residential.png",
    "SkyboundExplorer-Character.png",
    "SkyboundExplorer-Vehicle.png",
)

def fail(message: str) -> int:
    print("RELEASE_ACCEPTANCE_FAILED: " + message)
    return 1

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--report", required=True, type=Path)
    parser.add_argument("--screenshots", required=True, type=Path)
    parser.add_argument("--apk", required=True, type=Path)
    args = parser.parse_args()

    if not args.report.is_file():
        return fail("visual acceptance report is missing; APK cannot be accepted")
    try:
        report = json.loads(args.report.read_text(encoding="utf-8"))
    except Exception as exc:
        return fail(f"visual acceptance report is unreadable: {exc}")
    if report.get("schema") != "skybound-visual-acceptance/v1" or report.get("status") != "passed":
        return fail("visual acceptance report schema/status is not an explicit pass")

    recorded = {item.get("file"): item for item in report.get("captures", [])}
    for filename in REQUIRED_SHOTS:
        path = args.screenshots / filename
        item = recorded.get(filename)
        if item is None or not path.is_file():
            return fail(f"required rendered capture missing from report or workspace: {filename}")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest != item.get("sha256"):
            return fail(f"rendered capture changed after visual acceptance: {filename}")
        if path.stat().st_size < 50000 or item.get("width", 0) < 1280 or item.get("height", 0) < 720:
            return fail(f"rendered capture no longer satisfies size/resolution thresholds: {filename}")

    if not args.apk.is_file() or args.apk.stat().st_size < 1_000_000:
        return fail("Android APK is missing or unexpectedly small")
    if not zipfile.is_zipfile(args.apk):
        return fail("Android export is not a valid ZIP/APK container")
    try:
        with zipfile.ZipFile(args.apk) as apk:
            bad_member = apk.testzip()
            names = set(apk.namelist())
            if bad_member:
                return fail(f"APK archive integrity error in {bad_member}")
            if "AndroidManifest.xml" not in names:
                return fail("APK has no AndroidManifest.xml")
    except Exception as exc:
        return fail(f"cannot inspect exported APK: {exc}")

    print("RELEASE_ACCEPTANCE_PASSED: visual report, seven unchanged rendered captures, and Android APK integrity verified.")
    print("LIMITATION: this is a strict technical gate, not an automated guarantee of subjective photorealism or device FPS.")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
