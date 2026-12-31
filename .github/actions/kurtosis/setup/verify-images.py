#!/usr/bin/env python3
"""
Verify that images.txt pre-pulls the ethereum-package default images at the tags the
pinned ethereum-package uses.

images.txt pulls these images through the Artifact Registry mirror (or ghcr.io) and tags
them with the name Kurtosis looks up. If ethereum-package is bumped to a new default tag
and images.txt is not, Kurtosis pulls the new tag from Docker Hub, which is rate-limited.

At the ethereum-package ref pinned in kurtosis.yml, fail when:
- an images.txt image's repository appears in src/package_io/constants.star with another
  tag (images tagged :latest are skipped);
- no .star file uses an images.txt image's repository any more, but one uses an image with
  the same name under another repository, whatever the tag (e.g. protolambda/eth2-val-tools
  replaced by ethpandaops/eth2-val-tools). The images Kurtosis itself runs (KURTOSIS) are
  skipped. A repository dropped upstream with no same-name replacement passes on purpose:
  a stale pre-pull costs nothing.

Image strings are matched as quoted "<repository>:<tag>": host:port strings are read as
images too (harmless unless the host has the name of a dropped repository), and
@sha256 digests and registry:port references are not parsed.
"""

import io
import re
import sys
import tarfile
import urllib.request
from pathlib import Path

import yaml

IMAGES_TXT = Path(".github/actions/kurtosis/setup/images.txt")
PACKAGE = "github.com/ethpandaops/ethereum-package"
TARBALL_URL = "https://codeload.github.com/ethpandaops/ethereum-package/tar.gz/{ref}"
CONSTANTS = "src/package_io/constants.star"
KURTOSIS = ("kurtosistech/", "timberio/vector", "traefik")
IMAGE = re.compile(r'"([a-z0-9][a-z0-9._/-]*:[A-Za-z0-9._-]+)"')


def package_ref() -> str:
    replace = yaml.safe_load(Path("kurtosis.yml").read_text())["replace"]
    _, _, ref = replace[PACKAGE].partition("@")
    if not ref:
        sys.exit(f"error: no @<ref> for {PACKAGE} in kurtosis.yml")
    return ref


def pulled_images() -> list[str]:
    """The names Kurtosis looks up: the last field of each images.txt line."""
    lines = IMAGES_TXT.read_text().splitlines()
    return [line.split()[-1] for line in lines if line.strip() and not line.startswith("#")]


def upstream_images(ref: str) -> tuple[set[str], set[str]]:
    """The image strings of constants.star, and of every .star file, at ref."""
    with urllib.request.urlopen(TARBALL_URL.format(ref=ref), timeout=60) as response:
        archive = tarfile.open(fileobj=io.BytesIO(response.read()), mode="r:gz")
    constants, everywhere = set(), set()
    for member in archive.getmembers():
        if not member.isfile() or not member.name.endswith(".star"):
            continue
        images = set(IMAGE.findall(archive.extractfile(member).read().decode()))
        everywhere |= images
        # Members are prefixed with "ethereum-package-<sha>/".
        if member.name.split("/", 1)[-1] == CONSTANTS:
            constants = images
    if not constants:
        sys.exit(f"error: no image found in {CONSTANTS} at ethereum-package@{ref[:8]}")
    return constants, everywhere


def main() -> None:
    ref = package_ref()
    constants, everywhere = upstream_images(ref)
    used_repositories = {used.rpartition(":")[0] for used in everywhere}

    errors = []
    for image in pulled_images():
        repository, _, tag = image.rpartition(":")
        if tag != "latest":
            for default in constants:
                if default.rpartition(":")[0] == repository and default != image:
                    errors.append(f"{IMAGES_TXT} pulls {image}, but ethereum-package@{ref[:8]} uses {default}")
        if repository in used_repositories or repository.startswith(KURTOSIS):
            continue
        name = repository.rsplit("/", 1)[-1]
        renamed = sorted(used for used in everywhere if used.rpartition(":")[0].rsplit("/", 1)[-1] == name)
        if renamed:
            errors.append(f"{IMAGES_TXT} pulls {image}, but ethereum-package@{ref[:8]} uses {', '.join(renamed)}")

    if errors:
        print("\n".join(f"error: {e}" for e in errors))
        print(f"Update {IMAGES_TXT} to the images above, or Kurtosis pulls them from Docker Hub.")
        sys.exit(1)
    print(f"images.txt matches the ethereum-package@{ref[:8]} default images")


if __name__ == "__main__":
    main()
