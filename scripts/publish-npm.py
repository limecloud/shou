#!/usr/bin/env python3
"""Publish the signed macOS npm tarballs from a successful Shou release run."""

import argparse
from base64 import b64encode
from hashlib import file_digest
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import time
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import urlopen


REGISTRY = "https://registry.npmjs.org"
LAUNCHER = "@limecloud/shou"
PLATFORMS = {f"{LAUNCHER}-darwin-{arch}": arch for arch in ("arm64", "x64")}


def version_key(version):
    if not re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version):
        raise ValueError(f"Expected a stable version, got {version!r}")
    return tuple(map(int, version.split(".")))


def read_tarball(path):
    with tarfile.open(path, "r:gz") as archive:
        package = json.load(archive.extractfile("package/package.json"))
        build = json.load(archive.extractfile("package/BUILD.json"))
    return package, build


def release_tarballs(directory):
    files = sorted(directory.glob("*.tgz"))
    if len(files) != len(PLATFORMS) + 1:
        raise ValueError("Expected the launcher and both signed macOS tarballs")
    packages = {}
    source = None
    for path in files:
        manifest, build = read_tarball(path)
        name, version, commit = manifest["name"], manifest["version"], build["source_commit"]
        version_key(version)
        if name not in (*PLATFORMS, LAUNCHER) or name in packages:
            raise ValueError(f"Unexpected or duplicate tarball for {name}")
        if (manifest.get("private") or build["version"] != version or build["development"] is not False
                or build["source_dirty"] is not False or not re.fullmatch(r"[0-9a-f]{40}", commit)):
            raise ValueError(f"{name} is not a clean release build")
        identity = version, commit, build["source_tree"], build["worktree_sha256"]
        if source and source != identity:
            raise ValueError("The tarballs have different release identities")
        source = identity
        if name == LAUNCHER:
            if manifest.get("optionalDependencies") != dict.fromkeys(PLATFORMS, version):
                raise ValueError("The launcher must depend on the exact release version of both macOS packages")
        elif (manifest.get("os") != ["darwin"] or manifest.get("cpu") != [PLATFORMS[name]]
              or build.get("platform") != f"darwin-{PLATFORMS[name]}"
              or build.get("native_checked") is not True or build.get("signature_checked") is not True):
            raise ValueError(f"{name} is missing platform, native or signature verification")
        with path.open("rb") as stream:
            digest = b64encode(file_digest(stream, "sha512").digest()).decode("ascii")
        packages[name] = path, f"sha512-{digest}"
    return source[:2], packages


def github_json(endpoint):
    return json.loads(subprocess.check_output(["gh", "api", endpoint], text=True))


def verify_github_release(version, commit):
    repo = os.environ["GITHUB_REPOSITORY"]
    tag = f"v{version}"
    release = github_json(f"repos/{repo}/releases/tags/{tag}")
    if release["draft"] or release["prerelease"] or release["tag_name"] != tag:
        raise ValueError(f"{tag} must be a public stable GitHub release")
    if github_json(f"repos/{repo}/commits/{tag}")["sha"] != commit:
        raise ValueError(f"{tag} does not point to the tarballs' source commit")


def registry_metadata(name):
    try:
        with urlopen(f"{REGISTRY}/{quote(name, safe='')}", timeout=20) as response:
            return json.load(response)
    except HTTPError as error:
        if error.code != 404:
            raise
        return {}


def already_published(metadata, name, version, integrity):
    existing = metadata.get("versions", {}).get(version)
    if existing is None:
        return False
    if existing["dist"].get("integrity") != integrity:
        raise ValueError(f"{name}@{version} already exists with different bytes")
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tarballs", type=Path)
    parser.add_argument("--receipt", type=Path, required=True)
    args = parser.parse_args()
    (version, commit), packages = release_tarballs(args.tarballs)
    verify_github_release(version, commit)

    # Check all three versions before making any registry writes.
    pending = []
    for name in (*PLATFORMS, LAUNCHER):
        _, integrity = packages[name]
        metadata = registry_metadata(name)
        if not already_published(metadata, name, version, integrity):
            latest = metadata.get("dist-tags", {}).get("latest")
            if latest and version_key(latest) >= version_key(version):
                raise ValueError(f"Publishing {name}@{version} would move latest backwards from {latest}")
            pending.append(name)

    receipt = {"version": version, "source_commit": commit, "packages": {}}
    for name in (*PLATFORMS, LAUNCHER):
        path, integrity = packages[name]
        if name in pending:
            subprocess.run(["npm", "publish", str(path.resolve()), "--access=public", "--tag=latest",
                            f"--registry={REGISTRY}", "--ignore-scripts"], check=True)
        for attempt in range(12):
            if already_published(registry_metadata(name), name, version, integrity):
                break
            if attempt < 11:
                time.sleep(5)
        else:
            raise RuntimeError(f"The registry did not return verified metadata for {name}@{version}")
        receipt["packages"][name] = {"integrity": integrity, "published_by_this_run": name in pending}
        print(f"Verified {name}@{version} {integrity}", flush=True)
    args.receipt.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
