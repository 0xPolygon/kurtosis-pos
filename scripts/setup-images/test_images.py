"""Unit tests for images.py. Run with: python3 -m unittest discover scripts/setup-images"""

import unittest

import images

WORKFLOW = """
env:
  REGISTRY: ghcr.io
  POS_SOLC_VERSION: 0.0.1
  GENESIS_CONTRACTS_COMMIT_SHA: 5c006e2
  EL_GENESIS_BUILDER_REVISION: 1
  POS_CONTRACT_DEPLOYER_VERSION: 0.0.8
  POS_CONTRACTS_COMMIT_SHA: d96d5929
  HEIMDALL_V2_VERSION: 0.14.2
  VALIDATOR_CONFIG_GENERATOR_REVISION: 1
jobs:
  build:
    steps:
      - uses: actions/checkout@sha
      - name: Settings of pos-contract-deployer
        if: inputs.image == 'pos-contract-deployer'
        env:
          IMAGE_CONTEXT: .
          IMAGE_FILE: docker/pos-contract-deployer.Dockerfile
          IMAGE_TAG: ${{ env.POS_CONTRACT_DEPLOYER_VERSION }}
          IMAGE_BUILD_ARGS: |
            POS_CONTRACTS_TAG_OR_COMMIT_SHA=${{ env.POS_CONTRACTS_COMMIT_SHA }}
        run: &export-settings |
          echo export
      - name: Settings of pos-solc
        if: inputs.image == 'pos-solc'
        env:
          IMAGE_CONTEXT: docker
          IMAGE_FILE: docker/pos-solc.Dockerfile
          IMAGE_TAG: ${{ env.POS_SOLC_VERSION }}
          IMAGE_BUILD_ARGS: ""
        run: *export-settings
      - name: Settings of pos-el-genesis-builder
        if: inputs.image == 'pos-el-genesis-builder'
        env:
          IMAGE_CONTEXT: docker
          IMAGE_FILE: docker/pos-el-genesis-builder.Dockerfile
          IMAGE_TAG: ${{ env.GENESIS_CONTRACTS_COMMIT_SHA }}-r${{ env.EL_GENESIS_BUILDER_REVISION }}
          IMAGE_BUILD_ARGS: |
            GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA=${{ env.GENESIS_CONTRACTS_COMMIT_SHA }}
        run: *export-settings
      - name: Settings of pos-validator-config-generator
        if: inputs.image == 'pos-validator-config-generator'
        env:
          IMAGE_CONTEXT: docker
          IMAGE_FILE: docker/pos-validator-config-generator.Dockerfile
          IMAGE_TAG: ${{ env.HEIMDALL_V2_VERSION }}-r${{ env.VALIDATOR_CONFIG_GENERATOR_REVISION }}
          IMAGE_BUILD_ARGS: |
            HEIMDALL_V2_VERSION=${{ env.HEIMDALL_V2_VERSION }}
        run: *export-settings
      - uses: docker/metadata-action@sha
        with:
          images: ${{ env.REGISTRY }}/0xPolygon/${{ inputs.image }}
          tags: |
            type=raw,value=${{ env.IMAGE_TAG }}
"""

CONSTANTS = """
IMAGES = {
    "pos_contract_deployer_image": "ghcr.io/0xpolygon/pos-contract-deployer:0.0.8",
    "pos_el_genesis_builder_image": "ghcr.io/0xpolygon/pos-el-genesis-builder:5c006e2-r1",
    "pos_validator_config_generator_image": "ghcr.io/0xpolygon/pos-validator-config-generator:0.14.2-r1",
}
"""

GENESIS_BUILDER = 'ARG POS_SOLC_IMAGE="ghcr.io/0xpolygon/pos-solc:0.0.1"\nFROM ${POS_SOLC_IMAGE} AS solc\n'

DEPLOYER = """FROM node:26 AS builder
COPY static_files/contracts/l1/scripts/deploy.s.sol /opt/deploy.s.sol
COPY --from=builder /usr/local/bin/forge /usr/local/bin/forge
"""


def repo(**overrides):
    files = {
        images.WORKFLOW: WORKFLOW,
        images.CONSTANTS: CONSTANTS,
        "docker/pos-solc.Dockerfile": "FROM debian\n",
        "docker/pos-el-genesis-builder.Dockerfile": GENESIS_BUILDER,
        "docker/pos-contract-deployer.Dockerfile": DEPLOYER,
        "docker/pos-validator-config-generator.Dockerfile": "FROM alpine\n",
    }
    files.update(overrides)
    return images.load_state(files.get)


def bump(text, old, new):
    assert old in text, old
    return text.replace(old, new)


class LoadStateTest(unittest.TestCase):
    def test_reads_pins_tags_and_settings(self):
        state = repo()
        self.assertEqual(state["pos-solc"].pin, "ghcr.io/0xpolygon/pos-solc:0.0.1")
        self.assertEqual(state["pos-solc"].tag, "0.0.1")
        self.assertEqual(state["pos-el-genesis-builder"].tag, "5c006e2-r1")
        self.assertEqual(state["pos-contract-deployer"].repository, "ghcr.io/0xpolygon/pos-contract-deployer")
        self.assertEqual(
            state["pos-el-genesis-builder"].settings["IMAGE_BUILD_ARGS"],
            "GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA=5c006e2\n",
        )
        self.assertEqual(state["pos-contract-deployer"].context, ".")

    def test_commit_before_build_image_has_no_image(self):
        self.assertEqual(repo(**{images.WORKFLOW: None}), {})

    def test_local_sources_skip_other_stages(self):
        self.assertEqual(
            images.local_sources(repo()["pos-contract-deployer"]),
            ["static_files/contracts/l1/scripts/deploy.s.sol"],
        )


    def test_local_sources_join_continuation_lines(self):
        head = repo(**{"docker/pos-contract-deployer.Dockerfile": "FROM node:26\nCOPY --chmod=755 \\\n  a.sh \\\n  b.sh /opt/\n"})
        self.assertEqual(images.local_sources(head["pos-contract-deployer"]), ["a.sh", "b.sh"])

    def test_local_sources_reject_json_form(self):
        head = repo(**{"docker/pos-contract-deployer.Dockerfile": 'FROM node:26\nCOPY ["a.sh", "/opt/"]\n'})
        with self.assertRaisesRegex(ValueError, "unsupported COPY form"):
            images.local_sources(head["pos-contract-deployer"])


class ChangedImagesTest(unittest.TestCase):
    def test_every_image_changed_since_a_commit_before_build_image(self):
        self.assertEqual(images.changed_images({}, repo(), []), list(images.IMAGES))

    def test_nothing_changed(self):
        self.assertEqual(images.changed_images(repo(), repo(), ["README.md"]), [])

    def test_dockerfile_change(self):
        head = repo(**{"docker/pos-validator-config-generator.Dockerfile": "FROM alpine:3.24\n"})
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-validator-config-generator"])

    def test_copied_file_change(self):
        changed = images.changed_images(repo(), repo(), ["static_files/contracts/l1/scripts/deploy.s.sol"])
        self.assertEqual(changed, ["pos-contract-deployer"])

    def test_build_arg_change(self):
        head = repo(**{images.WORKFLOW: bump(WORKFLOW, "POS_CONTRACTS_COMMIT_SHA: d96d5929", "POS_CONTRACTS_COMMIT_SHA: 1234567")})
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-contract-deployer"])

    def test_solc_bump_rebuilds_the_genesis_builder_after_solc(self):
        head = repo(**{
            images.WORKFLOW: bump(WORKFLOW, "POS_SOLC_VERSION: 0.0.1", "POS_SOLC_VERSION: 0.0.2"),
            "docker/pos-el-genesis-builder.Dockerfile": bump(GENESIS_BUILDER, "pos-solc:0.0.1", "pos-solc:0.0.2"),
        })
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-solc", "pos-el-genesis-builder"])


class CheckErrorsTest(unittest.TestCase):
    def check(self, head):
        base = repo()
        return images.check_errors(base, head, images.changed_images(base, head, []))

    def test_consistent_repo_passes(self):
        self.assertEqual(self.check(repo()), [])

    def test_dockerfile_change_without_bump_fails(self):
        head = repo(**{"docker/pos-validator-config-generator.Dockerfile": "FROM alpine:3.24\n"})
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertIn("its tag is still 0.14.2-r1", errors[0])
        self.assertIn("src/config/constants.star still pins", errors[1])

    def test_dockerfile_change_with_bump_passes(self):
        head = repo(**{
            "docker/pos-contract-deployer.Dockerfile": DEPLOYER + "RUN true\n",
            images.WORKFLOW: bump(WORKFLOW, "POS_CONTRACT_DEPLOYER_VERSION: 0.0.8", "POS_CONTRACT_DEPLOYER_VERSION: 0.0.9"),
            images.CONSTANTS: bump(CONSTANTS, "pos-contract-deployer:0.0.8", "pos-contract-deployer:0.0.9"),
        })
        self.assertEqual(self.check(head), [])

    def test_dockerfile_change_with_revision_bump_passes(self):
        head = repo(**{
            "docker/pos-validator-config-generator.Dockerfile": "FROM alpine:3.24\n",
            images.WORKFLOW: bump(WORKFLOW, "VALIDATOR_CONFIG_GENERATOR_REVISION: 1", "VALIDATOR_CONFIG_GENERATOR_REVISION: 2"),
            images.CONSTANTS: bump(CONSTANTS, "pos-validator-config-generator:0.14.2-r1", "pos-validator-config-generator:0.14.2-r2"),
        })
        self.assertEqual(self.check(head), [])

    def test_bump_in_one_place_only_fails(self):
        head = repo(**{
            "docker/pos-contract-deployer.Dockerfile": DEPLOYER + "RUN true\n",
            images.WORKFLOW: bump(WORKFLOW, "POS_CONTRACT_DEPLOYER_VERSION: 0.0.8", "POS_CONTRACT_DEPLOYER_VERSION: 0.0.9"),
        })
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertIn("publishes ghcr.io/0xpolygon/pos-contract-deployer:0.0.9. Make them match", errors[0])
        self.assertIn("still pins ghcr.io/0xpolygon/pos-contract-deployer:0.0.8", errors[1])

    def test_pin_with_the_wrong_repository_fails(self):
        head = repo(**{
            "docker/pos-contract-deployer.Dockerfile": DEPLOYER + "RUN true\n",
            images.WORKFLOW: bump(WORKFLOW, "POS_CONTRACT_DEPLOYER_VERSION: 0.0.8", "POS_CONTRACT_DEPLOYER_VERSION: 0.0.9"),
            images.CONSTANTS: bump(CONSTANTS, "0xpolygon/pos-contract-deployer:0.0.8", "0xpolygon/pos-contract-deploy:0.0.9"),
        })
        errors = self.check(head)
        self.assertEqual(len(errors), 1)
        self.assertIn("publishes ghcr.io/0xpolygon/pos-contract-deployer:0.0.9", errors[0])

    def test_solc_bump_requires_a_genesis_builder_bump(self):
        head = repo(**{
            images.WORKFLOW: bump(WORKFLOW, "POS_SOLC_VERSION: 0.0.1", "POS_SOLC_VERSION: 0.0.2"),
            "docker/pos-el-genesis-builder.Dockerfile": bump(GENESIS_BUILDER, "pos-solc:0.0.1", "pos-solc:0.0.2"),
        })
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertTrue(all(e.startswith("pos-el-genesis-builder:") for e in errors))


if __name__ == "__main__":
    unittest.main()
