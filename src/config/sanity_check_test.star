constants = import_module("./constants.star")
input_parser = import_module("./input_parser.star")
sanity_check = import_module("./sanity_check.star")


def test_sanity_check_valid_config(plan):
    sanity_check.sanity_check_polygon_args(plan, input_parser.POLYGON_POS_PACKAGE_ARGS)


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


def test_sanity_check_with_ethstats_missing_image(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.ethstats,
        ],
        "ethstats_params": {},
    }
    expect.fails(
        lambda: sanity_check.sanity_check_polygon_args(plan, args),
        '`ethstats_params` must include the "image" field when ethstats is deployed',
    )


def test_sanity_check_with_ethstats(plan):
    args = input_parser.POLYGON_POS_PACKAGE_ARGS | {
        "additional_services": [
            constants.ADDITIONAL_SERVICES.ethstats,
        ],
        "ethstats_params": {
            "image": constants.IMAGES.get("ethstats_image"),
        },
    }
    sanity_check.sanity_check_polygon_args(plan, args)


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
        lambda: input_parser.input_parser(plan, {"polygon_pos_package": args}),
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
        lambda: input_parser.input_parser(plan, {"polygon_pos_package": args}),
        "`pos_gateway_params` must be empty when pos_gateway is not deployed.",
    )


# check_input must accept every default the package ships. A schema that drifts
# from a default would reject the package's own args (and every config that
# copies them), so this pins the two together.
def test_check_input_accepts_the_package_defaults(plan):
    # dev defaults to the ethereum-package backend, so each backend is paired
    # with its own section: the two are mutually exclusive.
    sanity_check.check_input(
        {
            "dev": input_parser.DEV_ARGS,
            "ethereum_package": input_parser.ETHEREUM_PACKAGE_ARGS,
            "polygon_pos_package": input_parser.POLYGON_POS_PACKAGE_ARGS,
        }
    )
    sanity_check.check_input(
        {
            "dev": input_parser.DEV_ARGS | {"l1_backend": constants.L1_BACKEND.anvil},
            "anvil": input_parser.ANVIL_ARGS,
        }
    )

    service_params = [
        (
            constants.ADDITIONAL_SERVICES.status_checker,
            "status_checker_params",
            input_parser.STATUS_CHECKER_ARGS,
        ),
        (
            constants.ADDITIONAL_SERVICES.ethstats,
            "ethstats_params",
            input_parser.ETHSTATS_ARGS,
        ),
        (
            constants.ADDITIONAL_SERVICES.observability,
            "observability_params",
            input_parser.OBSERVABILITY_ARGS,
        ),
        (
            constants.ADDITIONAL_SERVICES.nginx,
            "nginx_params",
            input_parser.NGINX_ARGS,
        ),
        (
            constants.ADDITIONAL_SERVICES.pos_gateway,
            "pos_gateway_params",
            input_parser.POS_GATEWAY_ARGS,
        ),
    ]
    for service, key, params in service_params:
        sanity_check.check_input(
            {"polygon_pos_package": {"additional_services": [service], key: params}}
        )

    # The sequence store is deployed by a participant, not additional_services.
    sanity_check.check_input(
        {
            "polygon_pos_package": {
                "participants": [{"el_bor_use_sequence_store": True}],
                "sequence_store_params": input_parser.SEQUENCE_STORE_ARGS,
            }
        }
    )
