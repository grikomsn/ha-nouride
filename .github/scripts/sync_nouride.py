"""Move the app to the newest Nouride release it can safely take.

Run by .github/workflows/sync-nouride.yaml (see RELEASING.md). Standard
library only. It:

  1. lists Nouride's GitHub releases newer than the tag in the Dockerfile,
     keeping those whose multi-arch image (amd64 + arm64) is on GHCR;
  2. picks the newest one whose upgrade floor (`# nouride-min-version:` in
     its CHECKSUMS) the current tag meets. A release whose floor is above it
     is left for a later run, after the floor's own release has shipped:
     Docker has no updater to step an install through a floor, so skipping
     the floor's release here would strand every Home Assistant install;
  3. rewrites the Dockerfile `FROM` (tag and index digest), `version` in
     config.yaml, the version in README.md and a new CHANGELOG section;
  4. decides whether a person has to look first: when the floor went up, or
     anything the packaging leans on changed upstream (the image's
     entrypoint, CMD, environment, user, working directory or ports, or the
     commands in scripts/docker-entrypoint.sh).

Outputs (to $GITHUB_OUTPUT when set): `version` (empty when already
current), `review` (true/false). The pull request body goes to --body-file.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

UPSTREAM = "nouverse/nouride"
IMAGE = f"ghcr.io/{UPSTREAM}"
APP = "nouride"
DOCKERFILE = Path(f"{APP}/Dockerfile")
CONFIG = Path(f"{APP}/config.yaml")
CHANGELOG = Path(f"{APP}/CHANGELOG.md")
README = Path("README.md")

FROM_RE = re.compile(
    r"^FROM ghcr\.io/nouverse/nouride:(?P<tag>\d+\.\d+\.\d+)@(?P<digest>sha256:[0-9a-f]{64})$",
    re.M,
)
VERSION_RE = re.compile(r'^version: "[^"]*"$', re.M)
README_RE = re.compile(r"(\| Nouride )\d+\.\d+\.\d+( with built-in)")
FLOOR_RE = re.compile(r"^#\s*nouride-min-version:\s*v?(\d+\.\d+\.\d+)\s*$", re.M)
TAG_RE = re.compile(r"^v(\d+\.\d+\.\d+)$")

INDEX_TYPES = (
    "application/vnd.oci.image.index.v1+json, "
    "application/vnd.docker.distribution.manifest.list.v2+json"
)
MANIFEST_TYPES = (
    "application/vnd.oci.image.manifest.v1+json, "
    "application/vnd.docker.distribution.manifest.v2+json"
)
# What run.sh, the Dockerfile and the smoke test depend on in the upstream
# image's configuration (RELEASING.md, "The packaging leans on ...").
CONFIG_KEYS = ("Entrypoint", "Cmd", "Env", "User", "WorkingDir", "ExposedPorts", "Volumes")


def key(version: str) -> tuple[int, ...]:
    return tuple(int(p) for p in version.split("."))


def http(url: str, headers: dict[str, str] | None = None) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": "ha-nouride-sync", **(headers or {})})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def github(path: str) -> object:
    headers = {"Accept": "application/vnd.github+json"}
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    body = http(f"https://api.github.com/{path}", headers)
    return json.loads(body)


class Registry:
    def __init__(self) -> None:
        body = http(f"https://ghcr.io/token?scope=repository:{UPSTREAM}:pull")
        self.auth = {"Authorization": f"Bearer {json.loads(body)['token']}"}

    def get(self, path: str, accept: str | None = None) -> tuple[dict, str]:
        """The JSON at `path` and the sha256 digest of its exact bytes."""
        headers = dict(self.auth)
        if accept:
            headers["Accept"] = accept
        body = http(f"https://ghcr.io/v2/{UPSTREAM}/{path}", headers)
        return json.loads(body), f"sha256:{hashlib.sha256(body).hexdigest()}"

    def index(self, tag: str) -> tuple[str, dict] | None:
        """(digest, index) of a multi-arch tag with amd64 and arm64, else None."""
        try:
            index, digest = self.get(f"manifests/{tag}", INDEX_TYPES)
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return None
            raise
        arches = {m.get("platform", {}).get("architecture") for m in index.get("manifests", [])}
        if not {"amd64", "arm64"} <= arches:
            return None
        return digest, index

    def runtime_config(self, index: dict) -> dict:
        amd64 = next(m for m in index["manifests"] if m["platform"]["architecture"] == "amd64")
        manifest, _ = self.get(f"manifests/{amd64['digest']}", MANIFEST_TYPES)
        blob, _ = self.get(f"blobs/{manifest['config']['digest']}")
        config = blob.get("config", {})
        return {k: config.get(k) for k in CONFIG_KEYS}


def floor(release: dict) -> str | None:
    """The release's upgrade floor, from its signed CHECKSUMS file."""
    asset = next((a for a in release.get("assets", []) if a["name"] == "CHECKSUMS"), None)
    if asset is None:
        return None
    body = http(asset["browser_download_url"])
    match = FLOOR_RE.search(body.decode())
    return match.group(1) if match else None


def entrypoint_commands(tag: str) -> list[str] | None:
    """scripts/docker-entrypoint.sh at a tag, without comments and blank lines."""
    try:
        body = http(f"https://raw.githubusercontent.com/{UPSTREAM}/v{tag}/scripts/docker-entrypoint.sh")
    except urllib.error.HTTPError:
        return None
    return [
        line.strip()
        for line in body.decode().splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]


def write_output(**values: str) -> None:
    for name, value in values.items():
        print(f"{name}={value}")
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a") as out:
            for name, value in values.items():
                out.write(f"{name}={value}\n")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--body-file", default="sync-body.md")
    args = parser.parse_args()

    dockerfile = DOCKERFILE.read_text()
    current = FROM_RE.search(dockerfile)
    if current is None:
        print(f"::error file={DOCKERFILE}::No pinned `FROM {IMAGE}:<x.y.z>@sha256:...` line.")
        return 1
    tag = current.group("tag")

    releases = {}
    for page in range(1, 11):
        batch = github(f"repos/{UPSTREAM}/releases?per_page=100&page={page}")
        for release in batch:
            match = TAG_RE.match(release["tag_name"])
            if match and not release["draft"] and not release["prerelease"]:
                releases[match.group(1)] = release
        if len(batch) < 100:
            break
    if tag not in releases:
        print(f"::warning::Nouride {tag} has no GitHub release; its floor is taken as none.")

    newer = sorted((v for v in releases if key(v) > key(tag)), key=key)
    if not newer:
        print(f"Nouride {tag} is the newest release.")
        write_output(version="", review="false")
        return 0

    registry = Registry()
    target = digest = target_index = None
    held_back = []
    for version in reversed(newer):
        found = registry.index(version)
        if found is None:
            print(f"{version}: no multi-arch image on GHCR yet, skipped.")
            continue
        version_floor = floor(releases[version])
        if version_floor and key(version_floor) > key(tag):
            held_back.append((version, version_floor))
            print(f"{version}: needs {version_floor} first, held back.")
            continue
        target, (digest, target_index) = version, found
        break
    if target is None:
        print(f"No release newer than {tag} can be taken yet.")
        write_output(version="", review="false")
        return 0

    # Does a person have to look before it ships?
    reasons = []
    old_floor = floor(releases[tag]) if tag in releases else None
    new_floor = floor(releases[target])
    if new_floor and (old_floor is None or key(new_floor) > key(old_floor)):
        reasons.append(
            f"The upgrade floor went up from {old_floor or 'none'} to {new_floor}: "
            "read the release notes for what it migrates."
        )
    old_index = registry.index(tag)
    if old_index is None:
        reasons.append(f"The image for {tag} is gone, so its configuration could not be compared.")
    else:
        old_config = registry.runtime_config(old_index[1])
        new_config = registry.runtime_config(target_index)
        for name in CONFIG_KEYS:
            if old_config[name] != new_config[name]:
                reasons.append(
                    f"The image's `{name}` changed: `{json.dumps(old_config[name])}` → "
                    f"`{json.dumps(new_config[name])}`."
                )
    old_entry, new_entry = entrypoint_commands(tag), entrypoint_commands(target)
    if old_entry is None or new_entry is None:
        reasons.append("`scripts/docker-entrypoint.sh` could not be read at both tags.")
    elif old_entry != new_entry:
        reasons.append(
            "`scripts/docker-entrypoint.sh` changed "
            f"([diff](https://github.com/{UPSTREAM}/compare/v{tag}...v{target})): "
            "check whether run.sh has to do the same as root."
        )

    # Rewrite the files.
    DOCKERFILE.write_text(
        FROM_RE.sub(f"FROM {IMAGE}:{target}@{digest}", dockerfile, count=1)
    )
    CONFIG.write_text(VERSION_RE.sub(f'version: "{target}"', CONFIG.read_text(), count=1))
    README.write_text(README_RE.sub(rf"\g<1>{target}\g<2>", README.read_text(), count=1))

    shipped = [v for v in newer if key(v) <= key(target)]
    links = ", ".join(f"[{v}](https://github.com/{UPSTREAM}/releases/tag/v{v})" for v in shipped)
    section = f"## {target}\n\n- Nouride {target}. Release notes: {links}.\n"
    changelog = CHANGELOG.read_text()
    if not re.search(rf"^## {re.escape(target)}\s*$", changelog, re.M):
        head, sep, rest = changelog.partition("\n## ")
        changelog = f"{head.rstrip()}\n\n{section}\n{sep.lstrip()}{rest}" if sep else f"{changelog.rstrip()}\n\n{section}"
        CHANGELOG.write_text(changelog)

    body = [
        f"Nouride {tag} → **{target}** ({IMAGE}@`{digest}`).",
        "",
        "Release notes: " + links,
        "",
    ]
    if reasons:
        body += ["### Needs a look before merging", ""] + [f"- {r}" for r in reasons]
        body += ["", "See RELEASING.md for what the packaging depends on. Merge by hand once checked."]
    else:
        body += [
            "The image's entrypoint, CMD, environment, user and ports, the commands in "
            "`docker-entrypoint.sh` and the upgrade floor are unchanged, so this merges itself "
            "once CI (including the smoke test) passes."
        ]
    if held_back:
        names = [f"{v} (needs {f})" for v, f in held_back[:3]]
        if len(held_back) > 3:
            names.append(f"{len(held_back) - 3} older")
        body += ["", "Held back until this one ships, as their upgrade floor is above it: "
                 + ", ".join(names) + "."]
    run = os.environ.get("GITHUB_RUN_ID")
    if run:
        repo = f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}"
        body += ["", f"_Opened by the [Sync Nouride]({repo}/actions/runs/{run}) workflow._"]
    Path(args.body_file).write_text("\n".join(body) + "\n")

    write_output(version=target, review="true" if reasons else "false")
    return 0


if __name__ == "__main__":
    sys.exit(main())
