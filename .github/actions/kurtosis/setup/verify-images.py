#!/usr/bin/env python3
"""
Verify that images.txt pre-pulls the ethereum-package default images at the tags the
pinned ethereum-package uses.

images.txt pulls these images through the Artifact Registry mirror (or ghcr.io) and tags
them with the name Kurtosis looks up. If ethereum-package is bumped to a new default tag
and images.txt is not, Kurtosis pulls the new tag from Docker Hub, which is rate-limited.

For each images.txt image whose repository appears in ethereum-package's
src/package_io/constants.star at the ref pinned in kurtosis.yml, fail if the tags differ.
Images tagged :latest are skipped.
"""

import re
import sys
import urllib.request
from pathlib import Path

import yaml

IMAGES_TXT = Path(".github/actions/kurtosis/setup/images.txt")
PACKAGE = "github.com/ethpandaops/ethereum-package"
CONSTANTS_URL = "https://raw.githubusercontent.com/ethpandaops/ethereum-package/{ref}/src/package_io/constants.star"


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


def main() -> None:
    ref = package_ref()
    with urllib.request.urlopen(CONSTANTS_URL.format(ref=ref), timeout=30) as response:
        upstream = set(re.findall(r'"([^"\s]+:[^"\s]+)"', response.read().decode()))

    errors = []
    for image in pulled_images():
        repository, _, tag = image.rpartition(":")
        if tag == "latest":
            continue
        for default in upstream:
            if default.rpartition(":")[0] == repository and default != image:
                errors.append(f"{IMAGES_TXT} pulls {image}, but ethereum-package@{ref[:8]} uses {default}")

    if errors:
        print("\n".join(f"error: {e}" for e in errors))
        print(f"Update {IMAGES_TXT} to the tags above, or Kurtosis pulls them from Docker Hub.")
        sys.exit(1)
    print(f"images.txt matches the ethereum-package@{ref[:8]} default images")


if __name__ == "__main__":
    main()
