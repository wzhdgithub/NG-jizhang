#!/usr/bin/env python3
"""Verify Flutter and Android feature payloads across Android release APKs."""

import argparse
import hashlib
import json
from zipfile import ZipFile


TARGETS = {
    "arm64-v8a": "android_arm64",
    "armeabi-v7a": "android_arm",
    "x86_64": "android_x64",
}
NATIVE_ASSETS = "assets/flutter_assets/NativeAssetsManifest.json"


def payload(apk, abi):
    def included(name):
        return name != NATIVE_ASSETS and (
            name.startswith(("assets/", "res/", f"lib/{abi}/"))
            or name == "resources.arsc"
            or name.endswith(".dex")
        )

    hashes = {}
    for name in apk.namelist():
        if included(name):
            with apk.open(name) as entry:
                hashes[name] = hashlib.file_digest(entry, "sha256").digest()
    return hashes


def architectures(apk):
    return {name.split("/")[1] for name in apk.namelist() if name.startswith("lib/")}


def verify(universal, filename, abi, target):
    with ZipFile(filename) as candidate:
        if architectures(candidate) != {abi}:
            raise SystemExit(f"{filename}: expected only {abi} native libraries")
        base = payload(universal, abi)
        actual = payload(candidate, abi)
        differences = sorted(
            name for name in base.keys() | actual.keys() if base.get(name) != actual.get(name)
        )
        if differences:
            raise SystemExit(f"{filename}: feature payload differs: {', '.join(differences)}")

        base_manifest = json.loads(universal.read(NATIVE_ASSETS))
        candidate_manifest = json.loads(candidate.read(NATIVE_ASSETS))
        # A targeted Flutter build may omit the mappings for other architectures.
        if (candidate_manifest["format-version"] != base_manifest["format-version"] or
                candidate_manifest["native-assets"][target] != base_manifest["native-assets"][target]):
            raise SystemExit(f"{filename}: native asset mappings differ for {target}")
        print(f"{abi}: {len(actual)} feature entries and the active native asset mappings match")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("universal")
    for abi in TARGETS:
        parser.add_argument(abi)
    args = vars(parser.parse_args())

    with ZipFile(args["universal"]) as universal:
        if architectures(universal) != TARGETS.keys():
            raise SystemExit("Universal APK does not contain all supported architectures")
        for abi, target in TARGETS.items():
            verify(universal, args[abi], abi, target)


if __name__ == "__main__":
    main()
