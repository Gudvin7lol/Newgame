"""Prepare a CI-only Lite asset manifest and verify the actual ARM64 APK."""
import argparse
import collections
import json
from pathlib import Path
import re
import zipfile

KEEP = {"assets/electric/icons/", "assets/topview/imported_2026_10_02/"}
OMIT_PREFIXES = ("assets/models/", "assets/textures/")
FLUTTER_ROOT = "assets/flutter_assets/"

def prepare(pubspec):
    original = pubspec.read_text(encoding="utf-8")
    removed = []
    lines = []
    seen = set()
    for line in original.splitlines(keepends=True):
        match = re.fullmatch(r"    - (assets/[^\n]+)\s*", line)
        if match:
            asset = match.group(1).strip()
            if asset.startswith(OMIT_PREFIXES):
                removed.append(asset)
                continue
            seen.add(asset)
        lines.append(line)
    if not KEEP.issubset(seen) or not removed:
        raise SystemExit("Unexpected asset manifest; refusing to build Lite")
    pubspec.write_text("".join(lines), encoding="utf-8")
    print("Omitted from Lite only:", ", ".join(removed))

def verify(apk, report):
    compressed = collections.Counter()
    uncompressed = collections.Counter()
    abis = set()
    retained = set()
    forbidden = []
    with zipfile.ZipFile(apk) as archive:
        for entry in archive.infolist():
            if entry.is_dir():
                continue
            name = entry.filename
            parts = name.split("/")
            if name.startswith("lib/") and len(parts) >= 3:
                abis.add(parts[1])
                group = "native/" + parts[1]
            elif name.startswith(FLUTTER_ROOT + "assets/"):
                asset = name[len(FLUTTER_ROOT):]
                group = "/".join(asset.split("/")[:2])
                if asset.startswith(OMIT_PREFIXES):
                    forbidden.append(name)
                for prefix in KEEP:
                    if asset.startswith(prefix):
                        retained.add(prefix)
            else:
                group = parts[0]
            compressed[group] += entry.compress_size
            uncompressed[group] += entry.file_size
            if name in ("assets/scene.mesh", "assets/reference.mesh",
                        "assets/photo_gi_probes.rgba16f"):
                forbidden.append(name)
        names = set(archive.namelist())
        if not {"lib/arm64-v8a/libflutter.so", "lib/arm64-v8a/libapp.so"}.issubset(names):
            raise SystemExit("ARM64 Flutter runtime is missing")
    if abis != {"arm64-v8a"}:
        raise SystemExit(f"Unexpected APK ABIs: {abis}")
    if forbidden or retained != KEEP:
        raise SystemExit(f"Incorrect assets: forbidden={forbidden}, retained={retained}")
    data = {"apk_bytes": apk.stat().st_size, "abis": sorted(abis),
            "compressed_bytes_by_group": dict(compressed),
            "uncompressed_bytes_by_group": dict(uncompressed),
            "retained_asset_prefixes": sorted(retained)}
    report.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(data, indent=2))

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("prepare")
    p.add_argument("pubspec", type=Path)
    p = sub.add_parser("verify")
    p.add_argument("apk", type=Path)
    p.add_argument("report", type=Path)
    args = parser.parse_args()
    if args.command == "prepare":
        prepare(args.pubspec)
    else:
        verify(args.apk, args.report)
