constants = import_module("./constants.star")
input_parser = import_module("./input_parser.star")


def test_parse_empty_args(plan):
    input_parser.input_parser(plan, {})


def test_parse_additional_services(plan):
    args = {
        "polygon_pos_package": {
            "additional_services": [
                constants.ADDITIONAL_SERVICES.blockscout,
                constants.ADDITIONAL_SERVICES.bridge_spammer,
                constants.ADDITIONAL_SERVICES.ethstats,
                constants.ADDITIONAL_SERVICES.nginx,
                constants.ADDITIONAL_SERVICES.observability,
                constants.ADDITIONAL_SERVICES.pos_gateway,
                constants.ADDITIONAL_SERVICES.status_checker,
                constants.ADDITIONAL_SERVICES.tx_spammer,
            ]
        }
    }
    input_parser.input_parser(plan, args)


def test_parse_polygon_pos_args_with_global_log_params(plan):
    args = {
        "log_level": "debug",
        "log_format": "json",
        "participants": [],
    }
    parsed_args = input_parser._parse_polygon_pos_args(plan, args)

    expect.eq(parsed_args["log_level"], "debug")
    expect.eq(parsed_args["log_format"], "json")

    participants = parsed_args["participants"]
    expect.eq(len(participants), 1)
    participant0 = participants[0]
    expect.eq(participant0["el_log_level"], "debug")
    expect.eq(participant0["el_log_format"], "json")
    expect.eq(participant0["cl_log_level"], "debug")
    expect.eq(participant0["cl_log_format"], "json")


def test_parse_polygon_pos_args_without_log_params(plan):
    args = {
        "participants": [],
    }
    parsed_args = input_parser._parse_polygon_pos_args(plan, args)

    expect.eq(parsed_args["log_level"], "info")
    expect.eq(parsed_args["log_format"], "text")

    participants = parsed_args["participants"]
    expect.eq(len(participants), 1)
    participant0 = participants[0]
    expect.eq(participant0["el_log_level"], "info")
    expect.eq(participant0["el_log_format"], "text")
    expect.eq(participant0["cl_log_level"], "info")
    expect.eq(participant0["cl_log_format"], "text")


# ethstats_server and ethstats_server_params were renamed in v1.6.0. There is
# no targeted message: check_input names the unknown key and lists the allowed
# ones, which is what an old config needs (a per-key check would not scale to
# the next rename).
def test_parse_rejects_renamed_ethstats_keys(plan):
    expect.fails(
        lambda: input_parser.input_parser(
            plan, {"polygon_pos_package": {"additional_services": ["ethstats_server"]}}
        ),
        'unknown item "ethstats_server"',
    )
    expect.fails(
        lambda: input_parser.input_parser(
            plan,
            {
                "polygon_pos_package": {
                    "additional_services": ["ethstats"],
                    "ethstats_server_params": {"image": "example/ethstats:abc"},
                }
            },
        ),
        'unknown key "ethstats_server_params"',
    )


# The parser rebuilds polygon_pos_package from known keys and returns {} for a
# service that is not deployed, so an unknown key would otherwise be dropped
# silently. check_input runs on the raw args to reject them all in one error.
def test_parse_rejects_unknown_root_key(plan):
    args = {"polygon_pos_packagee": {}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_packagee",
    )


def test_parse_rejects_unknown_anvil_key(plan):
    args = {"dev": {"l1_backend": "anvil"}, "anvil": {"blocktime": 2}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "anvil.blocktime",
    )
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        'Did you mean "block_time"',
    )


def test_parse_rejects_unknown_polygon_pos_key(plan):
    args = {
        "polygon_pos_package": {
            "participants": [{"kind": "validator", "count": 1}],
            "el_hard_fork_blocks": {"rio": 256},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_hard_fork_blocks",
    )


def test_parse_rejects_unknown_key_in_non_deployed_service_params(plan):
    args = {"polygon_pos_package": {"nginx_params": {"typo": 1}}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "nginx_params.typo",
    )


def test_parse_rejects_valid_params_for_non_deployed_service(plan):
    args = {"polygon_pos_package": {"nginx_params": {"image": "nginx:alpine"}}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "must be empty when nginx is not deployed",
    )


def test_parse_reports_every_unknown_key(plan):
    args = {"foo": 1, "bar": 2}
    expect.fails(lambda: input_parser.input_parser(plan, args), "foo")
    expect.fails(lambda: input_parser.input_parser(plan, args), "bar")


def test_parse_rejects_with_did_you_mean(plan):
    args = {"polygon_pos_package": {"participant": []}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        'Did you mean "participants"',
    )


def test_parse_rejects_wrong_bool_type(plan):
    args = {
        "polygon_pos_package": {
            "additional_services": ["observability"],
            "observability_params": {"deploy_panoptichain": "false"},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "deploy_panoptichain",
    )


def test_parse_rejects_wrong_participant_flag_type(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_archive_mode": "yes"}
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_bor_archive_mode",
    )


def test_parse_rejects_wrong_int_type(plan):
    args = {
        "polygon_pos_package": {
            "network_params": {"el_gas_limit": "200000000"},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_gas_limit",
    )


def test_parse_accepts_deployed_service_with_params(plan):
    args = {
        "polygon_pos_package": {
            "participants": [{"kind": "validator", "count": 1}],
            "additional_services": ["nginx"],
            "nginx_params": {"image": "nginx:alpine"},
            "network_params": {"el_gas_limit": 200000000},
        }
    }
    input_parser.input_parser(plan, args)


# The effective L1 backend is dev.l1_backend when set, else the default
# ethereum-package. A section that does not match the backend is dead config.
def test_parse_rejects_anvil_section_with_other_backend(plan):
    args = {"anvil": {"block_time": 1}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        'anvil: the section is set but dev.l1_backend is "ethereum-package"',
    )


def test_parse_rejects_ethereum_package_section_with_anvil_backend(plan):
    args = {
        "dev": {"l1_backend": "anvil"},
        "ethereum_package": {},
        "anvil": {"block_time": 1},
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        'ethereum_package: the section is set but dev.l1_backend is "anvil"',
    )


def test_parse_rejects_zero_gas_limit(plan):
    args = {"polygon_pos_package": {"network_params": {"el_gas_limit": 0}}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.el_gas_limit: must be at least 1, got 0.",
    )


def test_parse_rejects_too_large_gas_limit(plan):
    args = {
        "polygon_pos_package": {
            "network_params": {"el_gas_limit": 9223372036854775808},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.el_gas_limit: must be at most 9223372036854775807, got 9223372036854775808.",
    )


def test_parse_rejects_zero_block_interval(plan):
    args = {
        "polygon_pos_package": {"network_params": {"el_block_interval_seconds": 0}},
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.el_block_interval_seconds: must be at least 1, got 0.",
    )


# expect.fails matches its substring as a regular expression, so a literal
# parenthesis is escaped.
def test_parse_rejects_span_shorter_than_sprint(plan):
    args = {
        "polygon_pos_package": {
            "network_params": {"el_sprint_duration": 16, "el_span_duration": 8},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.el_span_duration: must be at least el_sprint_duration \\(16\\), got 8.",
    )


def test_parse_rejects_zero_validator_stake(plan):
    args = {
        "polygon_pos_package": {"network_params": {"validator_stake_amount_eth": 0}},
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.validator_stake_amount_eth: must be at least 1, got 0.",
    )


def test_parse_rejects_zero_anvil_block_time(plan):
    args = {"dev": {"l1_backend": "anvil"}, "anvil": {"block_time": 0}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "anvil.block_time: must be at least 1, got 0.",
    )


def test_parse_rejects_zero_anvil_slots_in_epoch(plan):
    args = {"dev": {"l1_backend": "anvil"}, "anvil": {"slots_in_epoch": 0}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "anvil.slots_in_epoch: must be at least 1, got 0.",
    )


def test_parse_rejects_bad_admin_private_key(plan):
    args = {"polygon_pos_package": {"network_params": {"admin_private_key": "0x1234"}}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.admin_private_key: must be 64 hex characters, optionally prefixed with 0x.",
    )


# main.star normalizes the key with hex.normalize, so the 0x prefix is optional.
def test_parse_accepts_admin_private_key_without_prefix(plan):
    args = {"polygon_pos_package": {"network_params": {"admin_private_key": "a" * 64}}}
    input_parser.input_parser(plan, args)


def test_parse_rejects_bad_duration(plan):
    args = {
        "polygon_pos_package": {
            "network_params": {"cl_span_poll_interval": "5 seconds"}
        },
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.cl_span_poll_interval: must be a duration such as 5s, 10m0s or 1h30m.",
    )


def test_parse_accepts_image_without_tag(plan):
    # Docker reads a bare name as :latest, so a missing tag or digest is valid.
    for image in ["nginx", "localhost:5000/bor", "ghcr.io/0xpolygon/bor"]:
        input_parser.input_parser(
            plan, {"dev": {"l1_backend": "anvil"}, "anvil": {"image": image}}
        )


def test_parse_rejects_malformed_image(plan):
    for image in ["ghcr.io/foundry-rs/foundry!", ":nginx"]:
        args = {"dev": {"l1_backend": "anvil"}, "anvil": {"image": image}}
        expect.fails(
            lambda: input_parser.input_parser(plan, args),
            "anvil.image: must be a valid image reference.",
        )


# The parentheses are escaped: expect.fails matches a regular expression.
def test_parse_rejects_bad_l1_rpc_url(plan):
    args = {"dev": {"l1_rpc_url": "localhost:8545"}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "dev.l1_rpc_url: must be an http\\(s\\) or ws\\(s\\) URL.",
    )


def test_parse_rejects_bad_mnemonic(plan):
    args = {
        "polygon_pos_package": {
            "network_params": {
                "preregistered_validator_keys_mnemonic": "sibling lend brave",
            },
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.preregistered_validator_keys_mnemonic: must be a 12/15/18/21/24-word mnemonic.",
    )


def test_parse_rejects_duplicate_additional_service(plan):
    args = {
        "polygon_pos_package": {
            "additional_services": ["nginx", "nginx"],
            "nginx_params": {"image": "nginx:1.31.11-alpine"},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        'polygon_pos_package.additional_services: "nginx" appears more than once.',
    )


# A config whose values all pass the value checks: correct ranges, tagged
# images, a 12-word mnemonic, an http URL and Go durations.
def test_parse_accepts_valid_values(plan):
    args = {
        "dev": {
            "l1_backend": "ethereum-package",
            "l1_rpc_url": "https://localhost:8545",
        },
        "ethereum_package": {},
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "cl_image": "ghcr.io/0xpolygon/heimdall-v2:v0.14.4",
                    "el_image": "ghcr.io/0xpolygon/bor:v2.13.2",
                    "cl_queue_image": "rabbitmq:4.4.2",
                    "cl_storage_pruning_interval": "10m0s",
                }
            ],
            "network_params": {
                "admin_private_key": "0x" + "a" * 64,
                "preregistered_validator_keys_mnemonic": "sibling lend brave explain wait orbit mom alcohol disorder message grace sun",
                "validator_stake_amount_eth": 10000,
                "validator_top_up_fee_amount_eth": 2000,
                "el_gas_limit": 200000000,
                "el_block_interval_seconds": 1,
                "el_sprint_duration": 16,
                "el_span_duration": 128,
                "cl_span_poll_interval": "5s",
                "cl_checkpoint_poll_interval": "10m0s",
                "cl_checkpoint_buffer_time": "1h30m",
            },
            "setup_images": {
                "contract_deployer": "ghcr.io/0xpolygon/pos-contract-deployer:0.0.10",
                "el_genesis_builder": "ghcr.io/0xpolygon/pos-el-genesis-builder:5c006e2-r3",
                "validator_config_generator": "ghcr.io/0xpolygon/pos-validator-config-generator:0.14.4-r1",
            },
        },
    }
    input_parser.input_parser(plan, args)


# cl_avg_checkpoint_length and anvil.network_id are numbers: an int and a string
# of digits both work, anything else is rejected.
def test_parse_accepts_cl_avg_checkpoint_length_as_int_and_digits(plan):
    for value in [8, "8"]:
        input_parser.input_parser(
            plan,
            {
                "polygon_pos_package": {
                    "network_params": {"cl_avg_checkpoint_length": value}
                }
            },
        )


def test_parse_rejects_non_numeric_cl_avg_checkpoint_length(plan):
    args = {
        "polygon_pos_package": {"network_params": {"cl_avg_checkpoint_length": "eight"}}
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.network_params.cl_avg_checkpoint_length: must be a positive integer or a string of digits",
    )


def test_parse_accepts_anvil_network_id_as_int_and_digits(plan):
    for value in [3151908, "3151908"]:
        input_parser.input_parser(
            plan,
            {"dev": {"l1_backend": "anvil"}, "anvil": {"network_id": value}},
        )


def test_parse_rejects_non_numeric_anvil_network_id(plan):
    args = {"dev": {"l1_backend": "anvil"}, "anvil": {"network_id": "polygon"}}
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "anvil.network_id: must be a positive integer or a string of digits",
    )


# A non-list additional_services must yield only the type error: the service
# check skips it, so it does not do a substring test on the string. The ".*\z"
# anchors the match at the end of the error, so a spurious "must be empty" line
# after it would break the assertion.
def test_parse_rejects_non_list_additional_services(plan):
    args = {
        "polygon_pos_package": {
            "additional_services": "ethstats",
            "nginx_params": {"image": "nginx:alpine"},
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.additional_services: expected list, got str.*\\z",
    )


def test_parse_participant_defaults_for_the_private_tx_and_witness_inputs(plan):
    parsed_args = input_parser._parse_polygon_pos_args(plan, {"participants": []})
    participant0 = parsed_args["participants"][0]
    expect.eq(participant0["el_bor_enable_import_src"], True)
    expect.eq(participant0["el_bor_produce_witness"], True)
    expect.eq(participant0["el_bor_accept_private_tx"], False)
    expect.eq(participant0["el_bor_enable_private_tx_relay"], False)
    expect.eq(participant0["el_bor_private_tx_bp_endpoints"], [])
    expect.eq(participant0["el_bor_enable_preconfs"], False)
    expect.eq(participant0["el_bor_disable_pending_block"], False)


def test_parse_accepts_private_tx_and_preconf_inputs(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_accept_private_tx": True},
                {
                    "kind": "rpc",
                    "count": 1,
                    "el_bor_enable_private_tx_relay": True,
                    "el_bor_private_tx_bp_endpoints": ["http://bp:8545"],
                    "el_bor_enable_preconfs": True,
                    "el_bor_disable_pending_block": True,
                },
            ],
        }
    }
    input_parser.input_parser(plan, args)


def test_parse_rejects_wrong_type_for_bp_endpoints(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_private_tx_bp_endpoints": "http://bp:8545",
                }
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "polygon_pos_package.participants\\[0\\].el_bor_private_tx_bp_endpoints",
    )


def test_parse_rejects_empty_or_non_string_bp_endpoint_item(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_private_tx_bp_endpoints": ["http://bp:8545", "", 3],
                }
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_bor_private_tx_bp_endpoints\\[1\\]: must be a non-empty string",
    )
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_bor_private_tx_bp_endpoints\\[2\\]: must be a non-empty string",
    )


def test_parse_rejects_bp_endpoint_that_is_not_a_url(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_private_tx_bp_endpoints": ["bp:8545"],
                }
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "el_bor_private_tx_bp_endpoints\\[0\\]: must be an http",
    )


def test_parse_rejects_bp_endpoints_without_relay(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_private_tx_bp_endpoints": ["http://bp:8545"],
                }
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        '"el_bor_private_tx_bp_endpoints" is set but "el_bor_enable_private_tx_relay" is false',
    )


def test_parse_rejects_preconfs_without_the_private_tx_relay(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_accept_private_tx": True},
                {"kind": "rpc", "count": 1, "el_bor_enable_preconfs": True},
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        '"el_bor_enable_preconfs" requires "el_bor_enable_private_tx_relay"',
    )


def test_parse_rejects_private_tx_relay_on_a_stateless_participant(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_accept_private_tx": True},
                {
                    "kind": "rpc",
                    "count": 1,
                    "el_bor_sync_with_witness": True,
                    "el_bor_enable_private_tx_relay": True,
                },
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        '"el_bor_enable_private_tx_relay" cannot be set with "el_bor_sync_with_witness"',
    )


def test_parse_rejects_accept_private_tx_off_a_block_producer(plan):
    for participant in [
        {"kind": "rpc", "count": 1},
        {"kind": "validator", "count": 1, "el_bor_sync_with_witness": True},
        {
            "kind": "rpc",
            "count": 1,
            "el_bor_enable_private_tx_relay": True,
        },
    ]:
        args = {
            "polygon_pos_package": {
                "participants": [
                    {"kind": "validator", "count": 1},
                    participant | {"el_bor_accept_private_tx": True},
                ],
            }
        }
        expect.fails(
            lambda: input_parser.input_parser(plan, args),
            '"el_bor_accept_private_tx" only applies to block producers',
        )


def test_parse_rejects_disable_pending_block_on_a_block_producer(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_disable_pending_block": True},
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        '"el_bor_disable_pending_block" has no effect on a block producer',
    )


def test_parse_accepts_disable_pending_block_off_a_block_producer(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1},
                {"kind": "rpc", "count": 1, "el_bor_disable_pending_block": True},
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_sync_with_witness": True,
                    "el_bor_disable_pending_block": True,
                },
            ],
        }
    }
    input_parser.input_parser(plan, args)


def test_parse_rejects_private_tx_relay_on_a_validator(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {
                    "kind": "validator",
                    "count": 1,
                    "el_bor_enable_private_tx_relay": True,
                }
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        '"el_bor_enable_private_tx_relay" is only valid on rpc participants',
    )


def test_parse_does_not_produce_witnesses_on_a_stateless_participant_by_default(plan):
    participants = [
        {"kind": "validator", "count": 1},
        {"kind": "rpc", "count": 1, "el_bor_sync_with_witness": True},
        {
            "kind": "rpc",
            "count": 1,
            "el_bor_sync_with_witness": True,
            "el_bor_produce_witness": True,
        },
    ]
    parsed = input_parser._parse_polygon_pos_args(plan, {"participants": participants})
    expect.eq(parsed["participants"][0]["el_bor_produce_witness"], True)
    expect.eq(parsed["participants"][1]["el_bor_produce_witness"], False)
    expect.eq(parsed["participants"][2]["el_bor_produce_witness"], True)


def test_parse_rejects_a_relayer_listed_before_its_block_producer(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1},
                {"kind": "rpc", "count": 1, "el_bor_enable_private_tx_relay": True},
                {"kind": "validator", "count": 1, "el_bor_accept_private_tx": True},
            ],
        }
    }
    expect.fails(
        lambda: input_parser.input_parser(plan, args),
        "List the relayer last",
    )


def test_parse_accepts_a_relayer_listed_after_its_block_producer(plan):
    args = {
        "polygon_pos_package": {
            "participants": [
                {"kind": "validator", "count": 1, "el_bor_accept_private_tx": True},
                {"kind": "rpc", "count": 1, "el_bor_enable_private_tx_relay": True},
            ],
        }
    }
    input_parser.input_parser(plan, args)
