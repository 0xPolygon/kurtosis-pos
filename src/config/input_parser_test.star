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
