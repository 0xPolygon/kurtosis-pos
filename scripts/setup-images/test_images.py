"""Unit tests for images.py. Run with: python3 -m unittest discover scripts/setup-images"""

import unittest

import images

CONSTANTS = """
IMAGES = {
    "pos_contract_deployer_image": "ghcr.io/0xpolygon/pos-contract-deployer:0.0.8",
    "pos_el_genesis_builder_image": "ghcr.io/0xpolygon/pos-el-genesis-builder:5c006e2-r1",
    "pos_validator_config_generator_image": "ghcr.io/0xpolygon/pos-validator-config-generator:0.14.2-r1",
}
"""

SOLC = 'ARG IMAGE_VERSION="0.0.1"\nFROM debian\n'

GENESIS_BUILDER = """ARG POS_SOLC_IMAGE="ghcr.io/0xpolygon/pos-solc:0.0.1"
# Revision of the image.
ARG IMAGE_REVISION="1"
FROM ${POS_SOLC_IMAGE} AS solc
ARG GENESIS_CONTRACTS_BRANCH="master"
ARG GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA="5c006e2"
"""

DEPLOYER = """ARG IMAGE_VERSION="0.0.8"
FROM node:26 AS builder
ARG POS_CONTRACTS_ANVIL_POS_BRANCH="anvil-pos"
ARG POS_CONTRACTS_ANVIL_POS_TAG_OR_COMMIT_SHA="d96d5929"
COPY static_files/contracts/l1/scripts/deploy.s.sol /opt/deploy.s.sol
COPY --from=builder /usr/local/bin/forge /usr/local/bin/forge
"""

VALIDATOR_CONFIG_GENERATOR = """ARG HEIMDALL_V2_VERSION="0.14.2"
ARG IMAGE_REVISION="1"
FROM alpine
"""

GENESIS_DOCKERFILE = "docker/pos-el-genesis-builder.Dockerfile"
DEPLOYER_DOCKERFILE = "docker/pos-contract-deployer.Dockerfile"
VALIDATOR_DOCKERFILE = "docker/pos-validator-config-generator.Dockerfile"


def repo(**overrides):
    files = {
        images.CONSTANTS: CONSTANTS,
        "docker/pos-solc.Dockerfile": SOLC,
        GENESIS_DOCKERFILE: GENESIS_BUILDER,
        DEPLOYER_DOCKERFILE: DEPLOYER,
        VALIDATOR_DOCKERFILE: VALIDATOR_CONFIG_GENERATOR,
    }
    files.update(overrides)
    return images.load_state(files.get)


def bump(text, old, new):
    assert old in text, old
    return text.replace(old, new)


class LoadStateTest(unittest.TestCase):
    def test_derives_tags_from_dockerfile_args(self):
        state = repo()
        self.assertEqual(state["pos-solc"].tag, "0.0.1")
        self.assertEqual(state["pos-el-genesis-builder"].tag, "5c006e2-r1")
        self.assertEqual(state["pos-contract-deployer"].tag, "0.0.8")
        self.assertEqual(state["pos-validator-config-generator"].tag, "0.14.2-r1")

    def test_reads_pins_repository_and_context(self):
        state = repo()
        self.assertEqual(state["pos-solc"].pin, "ghcr.io/0xpolygon/pos-solc:0.0.1")
        self.assertEqual(state["pos-contract-deployer"].repository, "ghcr.io/0xpolygon/pos-contract-deployer")
        self.assertEqual(state["pos-contract-deployer"].context, ".")

    def test_labels_name_the_upstreams(self):
        self.assertEqual(
            repo()["pos-contract-deployer"].labels,
            [
                "com.polygon.pos-contracts-anvil-pos.branch=anvil-pos",
                "com.polygon.pos-contracts-anvil-pos.commit=d96d5929",
            ],
        )

    def test_dockerfile_without_the_tag_args_has_no_tag(self):
        state = repo(**{GENESIS_DOCKERFILE: "FROM node\n"})["pos-el-genesis-builder"]
        self.assertEqual(state.tag, "")
        self.assertEqual(state.missing, ["GENESIS_CONTRACTS_TAG_OR_COMMIT_SHA", "IMAGE_REVISION"])

    def test_comments_and_tag_args_do_not_count_as_a_change(self):
        head = repo(**{"docker/pos-solc.Dockerfile": "# Tag.\n" + SOLC.replace("0.0.1", "0.0.2")})
        self.assertEqual(head["pos-solc"].dockerfile, repo()["pos-solc"].dockerfile)

    def test_local_sources_skip_other_stages(self):
        self.assertEqual(
            images.local_sources(repo()["pos-contract-deployer"]),
            ["static_files/contracts/l1/scripts/deploy.s.sol"],
        )

    def test_local_sources_join_continuation_lines(self):
        head = repo(**{DEPLOYER_DOCKERFILE: "FROM node:26\nCOPY --chmod=755 \\\n  a.sh \\\n  b.sh /opt/\n"})
        self.assertEqual(images.local_sources(head["pos-contract-deployer"]), ["a.sh", "b.sh"])

    def test_local_sources_reject_json_form(self):
        head = repo(**{DEPLOYER_DOCKERFILE: 'FROM node:26\nCOPY ["a.sh", "/opt/"]\n'})
        with self.assertRaisesRegex(ValueError, "unsupported COPY form"):
            images.local_sources(head["pos-contract-deployer"])


class ChangedImagesTest(unittest.TestCase):
    def test_nothing_changed(self):
        self.assertEqual(images.changed_images(repo(), repo(), ["README.md"]), [])

    def test_dockerfile_change(self):
        head = repo(**{VALIDATOR_DOCKERFILE: VALIDATOR_CONFIG_GENERATOR + "RUN true\n"})
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-validator-config-generator"])

    def test_copied_file_change(self):
        changed = images.changed_images(repo(), repo(), ["static_files/contracts/l1/scripts/deploy.s.sol"])
        self.assertEqual(changed, ["pos-contract-deployer"])

    def test_upstream_commit_change(self):
        head = repo(**{DEPLOYER_DOCKERFILE: bump(DEPLOYER, "d96d5929", "1234567")})
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-contract-deployer"])

    def test_solc_bump_rebuilds_the_genesis_builder_after_solc(self):
        head = repo(**{
            "docker/pos-solc.Dockerfile": bump(SOLC, "0.0.1", "0.0.2") + "RUN true\n",
            GENESIS_DOCKERFILE: bump(GENESIS_BUILDER, "pos-solc:0.0.1", "pos-solc:0.0.2"),
        })
        self.assertEqual(images.changed_images(repo(), head, []), ["pos-solc", "pos-el-genesis-builder"])

    def test_dockerfile_before_the_tag_args_counts_as_changed_by_its_pin(self):
        base = repo(**{VALIDATOR_DOCKERFILE: 'ARG HEIMDALL_V2_VERSION="0.14.2"\nFROM alpine\n', images.CONSTANTS: bump(CONSTANTS, "0.14.2-r1", "0.14.2")})
        self.assertEqual(images.changed_images(base, repo(), []), ["pos-validator-config-generator"])


class CheckErrorsTest(unittest.TestCase):
    def check(self, head):
        base = repo()
        return images.check_errors(base, head, images.changed_images(base, head, []))

    def test_consistent_repo_passes(self):
        self.assertEqual(self.check(repo()), [])

    def test_dockerfile_change_without_bump_fails(self):
        head = repo(**{VALIDATOR_DOCKERFILE: VALIDATOR_CONFIG_GENERATOR + "RUN true\n"})
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertIn("its tag is still 0.14.2-r1", errors[0])
        self.assertIn("src/config/constants.star still pins", errors[1])

    def test_dockerfile_change_with_bump_passes(self):
        head = repo(**{
            DEPLOYER_DOCKERFILE: bump(DEPLOYER, 'IMAGE_VERSION="0.0.8"', 'IMAGE_VERSION="0.0.9"') + "RUN true\n",
            images.CONSTANTS: bump(CONSTANTS, "pos-contract-deployer:0.0.8", "pos-contract-deployer:0.0.9"),
        })
        self.assertEqual(self.check(head), [])

    def test_dockerfile_change_with_revision_bump_passes(self):
        head = repo(**{
            VALIDATOR_DOCKERFILE: bump(VALIDATOR_CONFIG_GENERATOR, 'IMAGE_REVISION="1"', 'IMAGE_REVISION="2"') + "RUN true\n",
            images.CONSTANTS: bump(CONSTANTS, "pos-validator-config-generator:0.14.2-r1", "pos-validator-config-generator:0.14.2-r2"),
        })
        self.assertEqual(self.check(head), [])

    def test_bump_in_the_dockerfile_only_fails(self):
        head = repo(**{DEPLOYER_DOCKERFILE: bump(DEPLOYER, 'IMAGE_VERSION="0.0.8"', 'IMAGE_VERSION="0.0.9"') + "RUN true\n"})
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertIn("builds ghcr.io/0xpolygon/pos-contract-deployer:0.0.9. Make them match", errors[0])
        self.assertIn("still pins ghcr.io/0xpolygon/pos-contract-deployer:0.0.8", errors[1])

    def test_pin_with_the_wrong_repository_fails(self):
        head = repo(**{
            DEPLOYER_DOCKERFILE: bump(DEPLOYER, 'IMAGE_VERSION="0.0.8"', 'IMAGE_VERSION="0.0.9"') + "RUN true\n",
            images.CONSTANTS: bump(CONSTANTS, "0xpolygon/pos-contract-deployer:0.0.8", "0xpolygon/pos-contract-deploy:0.0.9"),
        })
        errors = self.check(head)
        self.assertEqual(len(errors), 1)
        self.assertIn("builds ghcr.io/0xpolygon/pos-contract-deployer:0.0.9", errors[0])

    def test_solc_bump_requires_a_genesis_builder_bump(self):
        head = repo(**{
            "docker/pos-solc.Dockerfile": bump(SOLC, "0.0.1", "0.0.2") + "RUN true\n",
            GENESIS_DOCKERFILE: bump(GENESIS_BUILDER, "pos-solc:0.0.1", "pos-solc:0.0.2"),
        })
        errors = self.check(head)
        self.assertEqual(len(errors), 2)
        self.assertTrue(all(e.startswith("pos-el-genesis-builder:") for e in errors))

    def test_missing_tag_arg_fails(self):
        errors = self.check(repo(**{GENESIS_DOCKERFILE: bump(GENESIS_BUILDER, 'ARG IMAGE_REVISION="1"\n', "")}))
        self.assertEqual(len(errors), 1)
        self.assertIn("has no ARG default for IMAGE_REVISION", errors[0])


if __name__ == "__main__":
    unittest.main()
