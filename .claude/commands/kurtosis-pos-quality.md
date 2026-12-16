---
name: kurtosis-pos-quality
description: Quality and CI for kurtosis-pos. Covers CI workflows (checks, deploy, snapshot, publish-images), Starlark formatting, typos, markdown linting, documentation sync, and Docker image publishing.
allowed-tools: Bash, Read, Glob, Grep
compatibility: Requires kurtosis CLI 1.23.0+, cargo (typos-cli, rumdl), and gh CLI for workflow dispatch.
---

## Related skills

- **kurtosis-pos-intro** — PR checklist, dev workflow
- **kurtosis-starlark** — Starlark coding rules (fmt-, typos-, docs-, docker- rules)

---

## CI workflows

| Workflow              | Trigger                     | What it does                                                                                                                                                   |
| --------------------- | --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `checks.yaml`         | PR / push to main           | Lint (kurtosis + rumdl), typos, unit tests. Pins `KURTOSIS_VERSION: 1.23.0`.                                                                                   |
| `deploy.yaml`         | PR / push / daily           | Deploys configs in `.github/configs/` (excludes `.norun`). On schedule/`workflow_dispatch` only, also runs `nightly/` configs. PR merges skip nightly configs. |
| `snapshot.yaml`       | `workflow_dispatch`         | Deploys a devnet, takes a snapshot, publishes it as a Docker image                                                                                             |
| `publish-images.yaml` | push to main / manual       | Publishes the setup images whose pinned tag is not in GHCR yet. A manual run publishes the selected images, even over an existing tag.                         |
| `build-images.yaml`   | pull request / push to main | Builds the setup images a change touches with `build-image.yaml`, once for deploy and snapshot. Fails if a touched image keeps its tag.                        |
| `docs.yaml`           | PR / push to main           | Builds the Docusaurus site; fails on broken links                                                                                                              |
| `version-matrix.yml`  | weekly / `workflow_dispatch`| Checks the version matrix is up to date, opens or refreshes the bump PR and posts the status to Slack.                                                         |

---

## Starlark formatting and lint

```bash
# Auto-format all .star files in place (run locally before committing)
kurtosis lint --format .

# Lint without auto-format (same check as CI — fails on unformatted files)
kurtosis lint .

# Validate the run() docstring in main.star
kurtosis lint -c .
```

CI runs `kurtosis lint .` (no `--format`); it fails if any file is unformatted. Always run `kurtosis lint --format .` locally first.

---

## Typos

```bash
# Install
cargo install typos-cli

# Check (same as CI)
typos .

# Fix automatically
typos --write-changes .
```

Runs on every PR and push to `main`. Fix all typos before opening a PR — the check is fast (<5 s) and blocks merge.

### Ignoring legitimate false positives

Use `typos.toml` with `extend-ignore-re` — never suppress whole files or disable the check.

```toml
# typos.toml
[default]
extend-ignore-re = [
  "\".*=\",",  # base64 CometBFT private keys (e.g. "abc123=",)
]
```

---

## Markdown linting

```bash
# Install rumdl
cargo install rumdl

# Run locally (same rules as CI)
rumdl .
```

CI uses the `rvben/rumdl` GitHub Action. Fix all warnings before opening a PR — `rumdl` is strict about heading levels, trailing spaces, and blank lines around fenced code blocks.

---

## Documentation (Docusaurus)

The docs site lives in `docs/`. It must stay in sync with code changes.

```bash
cd docs
npm run build   # build — catches broken links and MDX errors
npm run serve   # preview at http://localhost:3000
```

### What to update and when

| Code change                            | Doc file to update                                                         |
| -------------------------------------- | -------------------------------------------------------------------------- |
| New or renamed config param            | `docs/docs/configuration/reference.md`                                     |
| New or renamed service / port          | `docs/docs/introduction/` + `docs/docs/guides/interact-with-the-devnet.md` |
| New additional service                 | `docs/docs/guides/`                                                        |
| New script or changed script interface | Relevant guide under `docs/docs/guides/`                                   |
| Hard fork block change                 | Any guide that references activation blocks                                |

Always update docs **in the same PR** as the code change — never in a follow-up.

### Sidebar ordering

```markdown
---
sidebar_position: 2
---
```

Category order and landing pages are defined in `_category_.json`:

```json
{
  "position": 3,
  "link": { "type": "generated-index" }
}
```

---

## Docker images (setup images)

Three images are maintained in this repo and hosted on `ghcr.io/0xPolygon/`:

| Image                                                         | Dockerfile                                         | Purpose                             |
| ------------------------------------------------------------- | -------------------------------------------------- | ----------------------------------- |
| `ghcr.io/0xpolygon/pos-contract-deployer:<sha>`               | `docker/pos-contract-deployer.Dockerfile`          | Deploy MATIC contracts to L1 and L2 |
| `ghcr.io/0xpolygon/pos-solc:<version>`                        | `docker/pos-solc.Dockerfile`                       | Old solc builds (amd64 + arm64)     |
| `ghcr.io/0xpolygon/pos-el-genesis-builder:<sha>-r<n>`         | `docker/pos-el-genesis-builder.Dockerfile`         | Generate EL genesis                 |
| `ghcr.io/0xpolygon/pos-validator-config-generator:<ver>-r<n>` | `docker/pos-validator-config-generator.Dockerfile` | Generate CL validator config        |

`build-image.yaml` is the only build workflow of these images, called by `publish-images.yaml` to push and by `build-images.yaml` to test. On a pull request, `build-images.yaml` builds every image whose Dockerfile or copied files changed (`scripts/setup-images/images.py`), one job per image for `linux/amd64`, and the deploy and snapshot jobs load them: kurtosis only pulls images missing from the local docker daemon. The Dockerfile of each image holds its upstream versions and commits as `ARG` defaults and derives its tag from them. `build-images.yaml` fails if a changed image does not bump its tag and its pin. Once merged, `publish-images.yaml` publishes the new tags, after a `dev-tools` approval of the `publish-images` environment.

### Build and publish

```bash
# Build a specific image
gh workflow run publish-images.yaml --field image=pos-contract-deployer

# Build all three
gh workflow run publish-images.yaml --field image=all
```

Images are tagged with upstream commit SHA or version string — never `latest`. Platforms: `linux/amd64` and `linux/arm64`.

### Bumping a setup image tag

1. Update the tag in `constants.star` (`IMAGES` dict)
2. Update the matching `ARG` default in the image's Dockerfile: the upstream version or commit, or `IMAGE_VERSION` for `pos-contract-deployer` and `pos-solc`
   - `pos-el-genesis-builder` is tagged `<GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA>-r<IMAGE_REVISION>` and `pos-validator-config-generator` `<HEIMDALL_V2_VERSION>-r<IMAGE_REVISION>`: when only the image changes (e.g. a Dependabot base image bump), bump `IMAGE_REVISION`; when the upstream version changes, reset it to 1
   - `pos-solc` is tagged `IMAGE_VERSION`: when you bump it, also bump `POS_SOLC_IMAGE` in `docker/pos-el-genesis-builder.Dockerfile`, then publish `pos-solc` before `pos-el-genesis-builder` (`image=all` does it in that order)
3. Merge: `publish-images.yaml` pushes the new tag on main. Trigger it by hand only to republish an existing tag.

### Excluding configs from the CI matrix

Suffix a config file with `.norun` to keep it valid but skip it in `deploy.yaml`:

```text
.github/configs/large.yml.norun   ← valid YAML, excluded from CI matrix
```

Use this for configs that are too large or slow for regular PR CI (e.g., the 7-validator snapshot base).
