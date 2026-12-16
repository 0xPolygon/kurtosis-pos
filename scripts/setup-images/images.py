#!/usr/bin/env python3
"""
Settings and checks of the setup images built by .github/workflows/build-image.yaml.

Each Dockerfile is the single source of what its image contains: the upstream versions and
commits are its ARG defaults, and its tag is derived from them (see IMAGES). The package
pins the tag it runs: src/config/constants.star, or POS_SOLC_IMAGE in the genesis builder
Dockerfile for pos-solc.

Commands:
  settings <image>    Print the settings of one image as GITHUB_ENV entries: build context,
                      Dockerfile, tag and labels.
  check --base <ref>  Print the images whose build inputs changed since <ref>. Fail if
                      one of them did not bump its tag in both places, or if a pin does
                      not match the tag its Dockerfile produces.
  pins                Print each image with its pinned reference.
"""

import argparse
import fnmatch
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

REGISTRY = "ghcr.io/0xpolygon"
CONSTANTS = "src/config/constants.star"
GENESIS_BUILDER_DOCKERFILE = "docker/pos-el-genesis-builder.Dockerfile"

# tag: format string filled with the ARG defaults of the Dockerfile.
IMAGES = {
    "pos-solc": {
        "context": "docker",
        "tag": "{IMAGE_VERSION}",
        "pin_file": GENESIS_BUILDER_DOCKERFILE,
        "pin_pattern": r'ARG POS_SOLC_IMAGE="([^"]+)"',
    },
    "pos-el-genesis-builder": {
        "context": "docker",
        "tag": "{GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA}-r{IMAGE_REVISION}",
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_el_genesis_builder_image":\s*"([^"]+)"',
    },
    "pos-contract-deployer": {
        "context": ".",
        "tag": "{IMAGE_VERSION}",
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_contract_deployer_image":\s*"([^"]+)"',
    },
    "pos-validator-config-generator": {
        "context": "docker",
        "tag": "{HEIMDALL_V2_VERSION}-r{IMAGE_REVISION}",
        "pin_file": CONSTANTS,
        "pin_pattern": r'"pos_validator_config_generator_image":\s*"([^"]+)"',
    },
}

ARG_DEFAULT = re.compile(r'^ARG\s+(\w+)="([^"]*)"', re.MULTILINE)
# <NAME>_BRANCH and <NAME>_TAG_OR_COMMIT_SHA name the upstream a Dockerfile clones.
# Lines that cannot change the image: comments, and the ARGs that only set the tag.
NO_EFFECT_LINE = re.compile(r"^[ \t]*(#.*|ARG[ \t]+IMAGE_(VERSION|REVISION)=.*)(\n|\Z)", re.MULTILINE)
UPSTREAM_ARG = re.compile(r"(\w+?)_(BRANCH|TAG_OR_COMMIT_SHA)")


@dataclass
class ImageState:
    """One image as defined at a given commit."""

    name: str
    pin: str  # Reference the package runs, e.g. ghcr.io/0xpolygon/pos-solc:0.0.1.
    tag: str  # Tag derived from the Dockerfile, empty when an ARG it needs is missing.
    missing: list  # ARGs the tag needs that the Dockerfile does not default.
    context: str
    file: str
    args: dict  # ARG defaults of the Dockerfile.
    dockerfile: str  # Without the lines that cannot change the image.

    @property
    def repository(self) -> str:
        return f"{REGISTRY}/{self.name}"

    @property
    def published(self) -> str:
        return f"{self.repository}:{self.tag}"

    @property
    def labels(self) -> list:
        """One label per upstream branch and commit the Dockerfile builds from."""
        labels = []
        for arg, value in self.args.items():
            match = UPSTREAM_ARG.fullmatch(arg)
            if match:
                upstream = match.group(1).lower().replace("_", "-")
                kind = "branch" if match.group(2) == "BRANCH" else "commit"
                labels.append(f"com.polygon.{upstream}.{kind}={value}")
        return labels


def load_state(read) -> dict:
    """Read every image from a commit. `read(path)` returns the file text, or None."""
    states = {}
    for name, image in IMAGES.items():
        file = f"docker/{name}.Dockerfile"
        dockerfile = read(file) or ""
        args = dict(ARG_DEFAULT.findall(dockerfile))
        fields = re.findall(r"{(\w+)}", image["tag"])
        missing = [field for field in fields if field not in args]
        match = re.search(image["pin_pattern"], read(image["pin_file"]) or "")
        states[name] = ImageState(
            name=name,
            pin=match.group(1) if match else "",
            tag="" if missing else image["tag"].format_map(args),
            missing=missing,
            context=image["context"],
            file=file,
            args=args,
            dockerfile=NO_EFFECT_LINE.sub("", dockerfile),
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
    """Images whose pin, Dockerfile or copied files changed.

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
            or (before.pin, before.dockerfile) != (state.pin, state.dockerfile)
        ):
            changed.append(name)
    return changed


def check_errors(base: dict, head: dict, changed: list) -> list:
    """Missing tag bumps of the changed images, and pins that drift from their Dockerfile."""
    errors = []
    for name, state in head.items():
        pin_file = IMAGES[name]["pin_file"]
        if state.missing:
            errors.append(f"{name}: {state.file} has no ARG default for {', '.join(state.missing)}, which its tag needs.")
            continue
        if not state.pin:
            errors.append(f"{name}: no pin found in {pin_file}.")
        elif state.pin != state.published:
            errors.append(
                f"{name}: {pin_file} pins {state.pin} but {state.file} builds "
                f"{state.published}. Make them match."
            )
        before = base.get(name)
        if name not in changed or before is None:
            continue
        if state.tag == before.tag:
            errors.append(
                f"{name}: its build inputs changed but its tag is still {state.tag}. "
                f"Bump IMAGE_VERSION or IMAGE_REVISION in {state.file}, or the upstream it clones."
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
    settings = commands.add_parser("settings")
    settings.add_argument("image", choices=list(IMAGES))
    args = parser.parse_args()

    head = load_state(read_worktree)
    if args.command == "settings":
        state = head[args.image]
        if state.missing:
            print(f"::error::{state.file} has no ARG default for {', '.join(state.missing)}.", file=sys.stderr)
            return 1
        for key, value in {
            "IMAGE_CONTEXT": state.context,
            "IMAGE_FILE": state.file,
            "IMAGE_TAG": state.tag,
            "IMAGE_LABELS": "\n".join(state.labels),
        }.items():
            print(f"{key}<<EOF\n{value}\nEOF")
    elif args.command == "pins":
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
