#!/usr/bin/env python3
"""
Check the setup images built by .github/workflows/build-image.yaml.

build-image.yaml is the source of truth for how each image is built: one settings step
per image (tag, context, Dockerfile, build args, labels). The package pins the tag it
runs: src/config/constants.star, or POS_SOLC_IMAGE in the genesis builder Dockerfile for
pos-solc.

Commands:
  check --base <ref>  Print the images whose build inputs changed since <ref>. Fail if
                      one of them did not bump its tag in both places, or if a pin does
                      not match the reference build-image.yaml publishes.
  pins                Print each image with its pinned reference.
"""

import argparse
import fnmatch
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

import yaml

WORKFLOW = ".github/workflows/build-image.yaml"
CONSTANTS = "src/config/constants.star"
GENESIS_BUILDER_DOCKERFILE = "docker/pos-el-genesis-builder.Dockerfile"

IMAGES = {
    "pos-solc": {
        "pin_file": GENESIS_BUILDER_DOCKERFILE,
        "pin_pattern": r'ARG POS_SOLC_IMAGE="([^"]+)"',
    },
    "pos-el-genesis-builder": {
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_el_genesis_builder_image":\s*"([^"]+)"',
    },
    "pos-contract-deployer": {
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_contract_deployer_image":\s*"([^"]+)"',
    },
    "pos-validator-config-generator": {
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_validator_config_generator_image":\s*"([^"]+)"',
    },
}

ENV_REFERENCE = re.compile(r"\$\{\{\s*env\.(\w+)\s*\}\}")
IMAGE_INPUT = re.compile(r"\$\{\{\s*inputs\.image\s*\}\}")


@dataclass
class ImageState:
    """One image as defined at a given commit."""

    pin: str  # Reference the package runs, e.g. ghcr.io/0xpolygon/pos-solc:0.0.1.
    repository: str  # Repository build-image.yaml publishes to, lowercased like the pins.
    tag: str  # Tag build-image.yaml publishes.
    context: str
    file: str
    settings: dict  # The image's settings step, env references resolved.
    dockerfile: str

    @property
    def published(self) -> str:
        return f"{self.repository}:{self.tag}"


def load_state(read) -> dict:
    """Read every image from a commit. `read(path)` returns the file text, or None.

    Return no image when the commit predates build-image.yaml: they all count as changed.
    """
    text = read(WORKFLOW)
    if text is None:
        return {}
    workflow = yaml.safe_load(text)
    env = {k: str(v) for k, v in workflow["env"].items()}
    steps = workflow["jobs"]["build"]["steps"]
    meta = next(s for s in steps if s.get("uses", "").startswith("docker/metadata-action@"))["with"]

    states = {}
    for name, image in IMAGES.items():

        def resolve(value):
            return IMAGE_INPUT.sub(name, ENV_REFERENCE.sub(lambda m: env[m.group(1)], str(value)))

        step = next(s for s in steps if s.get("if") == f"inputs.image == '{name}'")
        settings = {key: resolve(value) for key, value in step["env"].items()}
        match = re.search(image["pin_pattern"], read(image["pin_file"]) or "")
        states[name] = ImageState(
            pin=match.group(1) if match else "",
            repository=resolve(meta["images"]).lower(),
            tag=settings["IMAGE_TAG"],
            context=settings["IMAGE_CONTEXT"],
            file=settings["IMAGE_FILE"],
            settings=settings,
            dockerfile=read(settings["IMAGE_FILE"]) or "",
        )
    return states


def local_sources(state: ImageState) -> list:
    """Repo paths the Dockerfile copies from the build context.

    Raise on a COPY or ADD form it cannot parse (JSON form, heredoc) rather than miss a
    copied file whose change would then not require a tag bump.
    """
    sources = []
    for line in re.sub(r"\\[ \t]*\n", " ", state.dockerfile).splitlines():
        words = line.split()
        if not words or words[0].upper() not in ("COPY", "ADD"):
            continue
        if any(w.startswith("--from=") for w in words):
            continue
        paths = [w for w in words[1:] if not w.startswith("--")]
        if len(paths) < 2 or any(p.startswith(("[", "<<")) for p in paths):
            raise ValueError(f"{state.file}: unsupported {words[0]} form, use COPY <src>... <dest>: {line.strip()}")
        sources += [str(Path(state.context) / p) for p in paths[:-1]]
    return sources


def changed_images(base: dict, head: dict, changed_paths: list) -> list:
    """Images whose settings, Dockerfile or copied files changed.

    A new tag alone counts: it is not published yet, so the devnet needs the local build.
    """
    changed = []
    for name, state in head.items():
        before = base.get(name)
        copied = any(
            path == src or path.startswith(src.rstrip("/") + "/") or fnmatch.fnmatch(path, src)
            for src in local_sources(state)
            for path in changed_paths
        )
        if (
            before is None
            or copied
            or (before.pin, before.settings, before.dockerfile) != (state.pin, state.settings, state.dockerfile)
        ):
            changed.append(name)
    return changed


def check_errors(base: dict, head: dict, changed: list) -> list:
    """Missing tag bumps of the changed images, and pins that drift from build-image.yaml."""
    errors = []
    for name, state in head.items():
        pin_file = IMAGES[name]["pin_file"]
        if not state.pin:
            errors.append(f"{name}: no pin found in {pin_file}.")
        elif state.pin != state.published:
            errors.append(
                f"{name}: {pin_file} pins {state.pin} but {WORKFLOW} publishes "
                f"{state.published}. Make them match."
            )
        before = base.get(name)
        if name not in changed or before is None:
            continue
        if state.tag == before.tag:
            errors.append(
                f"{name}: its build inputs changed but its tag is still {state.tag} in {WORKFLOW}. "
                "Bump its version, or its -r<n> revision if it has one and its upstream did not change."
            )
        if state.pin == before.pin:
            errors.append(
                f"{name}: its build inputs changed but {pin_file} still pins {state.pin}. "
                "Bump it to the new tag."
            )
    return errors


def git(*args) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def read_at(ref: str):
    def read(path):
        result = subprocess.run(["git", "show", f"{ref}:{path}"], capture_output=True, text=True)
        return result.stdout if result.returncode == 0 else None

    return read


def read_worktree(path):
    file = Path(path)
    return file.read_text() if file.exists() else None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check")
    check.add_argument("--base", required=True, help="Commit to compare the working tree with")
    commands.add_parser("pins")
    args = parser.parse_args()

    head = load_state(read_worktree)
    if args.command == "pins":
        for name, state in head.items():
            print(name, state.pin)
    elif args.command == "check":
        base = load_state(read_at(args.base))
        changed_paths = git("diff", "--name-only", args.base).split()
        try:
            changed = changed_images(base, head, changed_paths)
        except ValueError as error:
            print(f"::error::{error}", file=sys.stderr)
            return 1
        errors = check_errors(base, head, changed)
        for error in errors:
            print(f"::error::{error}", file=sys.stderr)
        print("\n".join(changed))
        return 1 if errors else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
