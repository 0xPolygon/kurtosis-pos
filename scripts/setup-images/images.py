#!/usr/bin/env python3
"""
Build and check the setup images published by .github/workflows/publish-images.yaml.

publish-images.yaml is the source of truth for how each image is built (tag, context,
Dockerfile, build args). The package pins the tag it runs: src/config/constants.star,
or POS_SOLC_IMAGE in the genesis builder Dockerfile for pos-solc.

Commands:
  check --base <ref>  Print the images whose build inputs changed since <ref>. Fail if
                      one of them did not bump its tag in both places, or if a pin does
                      not match the tag publish-images.yaml publishes.
  build <image>...    Build the images locally under their pinned tag, without pushing.
                      Print the references built.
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

WORKFLOW = ".github/workflows/publish-images.yaml"
CONSTANTS = "src/config/constants.star"
GENESIS_BUILDER_DOCKERFILE = "docker/pos-el-genesis-builder.Dockerfile"

# Build order: pos-el-genesis-builder copies the compilers from the pos-solc tag it pins.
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
RAW_TAG = re.compile(r"type=raw,value=(\S+)")


@dataclass
class ImageState:
    """One image as defined at a given commit."""

    pin: str  # Reference the package runs, e.g. ghcr.io/0xpolygon/pos-solc:0.0.1.
    repository: str  # Repository publish-images.yaml publishes to, lowercased like the pins.
    tag: str  # Tag publish-images.yaml publishes.
    context: str
    file: str
    build_args: dict
    dockerfile: str

    @property
    def published(self) -> str:
        return f"{self.repository}:{self.tag}"


def load_state(read) -> dict:
    """Read every image from a commit. `read(path)` returns the file text, or None."""
    workflow = yaml.safe_load(read(WORKFLOW))
    env = {k: str(v) for k, v in workflow["env"].items()}

    def resolve(value):
        return ENV_REFERENCE.sub(lambda m: env[m.group(1)], value)

    states = {}
    for name, image in IMAGES.items():
        steps = workflow["jobs"][f"publish-{name}"]["steps"]

        def step_with(action):
            return next(s for s in steps if s.get("uses", "").startswith(f"{action}@"))["with"]

        build = step_with("docker/build-push-action")
        build_args = {}
        for line in (build.get("build-args") or "").splitlines():
            if line.strip():
                key, value = line.strip().split("=", 1)
                build_args[key] = resolve(value)
        meta = step_with("docker/metadata-action")
        match = re.search(image["pin_pattern"], read(image["pin_file"]) or "")
        states[name] = ImageState(
            pin=match.group(1) if match else "",
            repository=resolve(meta["images"]).lower(),
            tag=RAW_TAG.search(resolve(meta["tags"])).group(1),
            context=build["context"],
            file=build["file"],
            build_args=build_args,
            dockerfile=read(build["file"]) or "",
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
    """Images whose tag, Dockerfile, build args or copied files changed.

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
            or (before.pin, before.tag, before.context, before.file, before.build_args, before.dockerfile)
            != (state.pin, state.tag, state.context, state.file, state.build_args, state.dockerfile)
        ):
            changed.append(name)
    return changed


def check_errors(base: dict, head: dict, changed: list) -> list:
    """Missing tag bumps of the changed images, and pins that drift from publish-images.yaml."""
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
    build = commands.add_parser("build")
    build.add_argument("images", nargs="+", choices=list(IMAGES))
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
    elif args.command == "build":
        for name in IMAGES:
            if name not in args.images:
                continue
            state = head[name]
            command = ["docker", "build", "--file", state.file, "--tag", state.pin]
            for key, value in state.build_args.items():
                command += ["--build-arg", f"{key}={value}"]
            print(f"Building {state.pin}: {' '.join(command + [state.context])}", file=sys.stderr)
            # Keep stdout for the references built.
            subprocess.run(command + [state.context], check=True, stdout=sys.stderr)
            print(state.pin)
    return 0


if __name__ == "__main__":
    sys.exit(main())
