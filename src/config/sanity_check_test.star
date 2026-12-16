constants = import_module("./constants.star")
input_parser = import_module("./input_parser.star")
sanity_check = import_module("./sanity_check.star")


def test_sanity_check_valid_config(plan):
    sanity_check.sanity_check_polygon_args(plan, input_parser.POLYGON_POS_PACKAGE_ARGS)


def test_sanity_check_with_invalid_el_type(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": "geth",
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        'Invalid "el_type" attribute: "geth"',
    )


# Erigon was removed as a supported EL client; pin the rejection so it can't
# silently creep back into VALID_EL_CLIENTS.
def test_sanity_check_rejects_erigon_el_type(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": "erigon",
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        'Invalid "el_type" attribute: "erigon"',
    )


def test_sanity_check_with_invalid_parallel_import(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_sync_with_witness": False,
        "el_bor_stateless_parallel_import": True,
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        'The "el_bor_stateless_parallel_import" parameter can only be enabled when "el_bor_sync_with_witness" is set to true.',
    )


def test_sanity_check_with_parallel_import(plan):
    # Stateless validators can't seal blocks, so include a producing validator
    # alongside the stateless one to satisfy the producer-set sanity check.
    producing_validator = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_sync_with_witness": False,
    }
    stateless_validator = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_sync_with_witness": True,
        "el_bor_stateless_parallel_import": True,
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [producing_validator, stateless_validator],
    }
    sanity_check.sanity_check_polygon_args(plan, args)


def test_sanity_check_fails_without_producing_validator(plan):
    stateless_validator = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_sync_with_witness": True,
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [stateless_validator],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        "At least one validator participant must have `el_bor_sync_with_witness: false` so the network has a block producer.",
    )


def test_sanity_check_with_status_checker_missing_image(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.status_checker,
        ],
        "status_checker_params": {},
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '`status_checker_params` must include the "image" field when the status checker is deployed',
    )


def test_sanity_check_with_status_checker(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.status_checker,
        ],
        "status_checker_params": {
            "image": constants.IMAGES.get("status_checker_image"),
        },
    }


def test_sanity_check_with_ethstats_server_missing_image(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.ethstats_server,
        ],
        "ethstats_server_params": {},
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '`ethstats_server_params` must include the "image" field when the status checker is deployed',
    )


def test_sanity_check_with_ethstats_server(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.ethstats_server,
        ],
        "ethstats_server_params": {
            "image": constants.IMAGES.get("ethstats_server_image"),
        },
    }


def test_sanity_check_with_nginx_missing_image(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.nginx,
        ],
        "nginx_params": {},
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '`nginx_params` must include the "image" field when nginx is deployed.',
    )


def test_sanity_check_with_nginx_params_but_nginx_not_deployed(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "nginx_params": {
            "image": constants.IMAGES.get("nginx_image"),
        },
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        "`nginx_params` must be empty when nginx is not deployed.",
    )


def test_sanity_check_with_pos_gateway_missing_image(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.pos_gateway,
        ],
        "pos_gateway_params": {},
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '`pos_gateway_params` must include the "image" field when pos_gateway is deployed.',
    )


def test_sanity_check_with_pos_gateway_params_but_pos_gateway_not_deployed(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "pos_gateway_params": {
            "image": constants.IMAGES.get("pos_gateway_image"),
        },
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        "`pos_gateway_params` must be empty when pos_gateway is not deployed.",
    )


def test_sanity_check_with_private_tx_endpoints_without_relay(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_enable_private_tx_relay": False,
        "el_bor_private_tx_bp_endpoints": ["http://bp:8545"],
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '"el_bor_private_tx_bp_endpoints" is set but "el_bor_enable_private_tx_relay" is False',
    )


def test_sanity_check_with_private_tx_relay_on_validator(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "kind": constants.PARTICIPANT_KIND.validator,
        "el_type": constants.EL_TYPE.bor,
        "el_bor_enable_private_tx_relay": True,
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '"el_bor_enable_private_tx_relay" is only valid on rpc-kind participants',
    )


def test_sanity_check_with_private_tx_relay_topology(plan):
    bp = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_accept_private_tx": True,
    }
    relayer = input_parser.POLYGON_POS_PARTICIPANT | {
        "kind": constants.PARTICIPANT_KIND.rpc,
        "el_type": constants.EL_TYPE.bor,
        "el_bor_enable_private_tx_relay": True,
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [bp, relayer],
    }
    sanity_check.sanity_check_polygon_args(plan, args)


def test_sanity_check_with_bor_extra_args(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_extra_args": [
            "--p2p.nosnap",
            "--miner.disable-pending-block",
            "--grpc.addr",
            "0.0.0.0:3131",
        ],
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    sanity_check.sanity_check_polygon_args(plan, args)


def test_sanity_check_with_bor_extra_args_not_a_list(plan):
    participant = input_parser.POLYGON_POS_PARTICIPANT | {
        "el_type": constants.EL_TYPE.bor,
        "el_bor_extra_args": "--p2p.nosnap",
    }
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "participants": [participant],
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '"el_bor_extra_args" must be a list of CLI-flag tokens',
    )
