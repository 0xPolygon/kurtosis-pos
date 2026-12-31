constants = import_module("./constants.star")
math = import_module("../math/math.star")
prefunded_accounts_module = import_module("../prefunded_accounts/accounts.star")


# The allowed-key tree and expected leaf types of the args file, for check_input
# below. A dict node is a mapping of allowed keys; ["list_of_dicts", schema] is a
# list whose entries are checked against schema; ["items", [names]] is a list
# whose entries must be one of names; None delegates the subtree to the package
# that owns it (ethereum_package is validated by the pinned upstream). Leaf
# types are "bool", "int" and "str".

PARTICIPANT_SCHEMA = {
    "kind": "str",
    "cl_type": "str",
    "cl_image": "str",
    "cl_log_level": "str",
    "cl_log_format": "str",
    "cl_queue_image": "str",
    "cl_min_retain_blocks": "int",
    "cl_compact_enabled": "bool",
    "cl_compaction_interval": "int",
    "cl_storage_pruning_interval": "str",
    "cl_indexer_pruning_enabled": "bool",
    "el_type": "str",
    "el_image": "str",
    "el_log_level": "str",
    "el_log_format": "str",
    "el_bor_produce_witness": "bool",
    "el_bor_sync_with_witness": "bool",
    "el_bor_stateless_parallel_import": "bool",
    "el_bor_archive_mode": "bool",
    "el_bor_use_sequence_store": "bool",
    "el_bor_enable_import_src": "bool",
    "count": "int",
}

NETWORK_PARAMS_SCHEMA = {
    "admin_private_key": "str",
    "preregistered_validator_keys_mnemonic": "str",
    "validator_stake_amount_eth": "int",
    "validator_top_up_fee_amount_eth": "int",
    "cl_environment": "str",
    "cl_span_poll_interval": "str",
    "cl_checkpoint_poll_interval": "str",
    "cl_max_age_num_blocks": "int",
    "cl_avg_checkpoint_length": "str",
    "cl_checkpoint_buffer_time": "str",
    "el_block_interval_seconds": "int",
    "el_sprint_duration": "int",
    "el_span_duration": "int",
    "el_gas_limit": "int",
    # hardforks
    "jaipur_fork_block": "int",
    "delhi_fork_block": "int",
    "indore_fork_block": "int",
    "ahmedabad_fork_block": "int",
    "bhilai_fork_block": "int",
    "rio_fork_block": "int",
    "madhugiri_fork_block": "int",
    "madhugiri_pro_fork_block": "int",
    "dandeli_fork_block": "int",
    "lisovo_fork_block": "int",
    "lisovo_pro_fork_block": "int",
    "giugliano_fork_block": "int",
    "chicago_fork_block": "int",
    "valencia_fork_block": "int",
    "austin_fork_block": "int",
    "hampi_fork_block": "int",
    "uburu_fork_block": "int",
    "salvador_fork_block": "int",
}

POLYGON_POS_SCHEMA = {
    "log_level": "str",
    "log_format": "str",
    "participants": ["list_of_dicts", PARTICIPANT_SCHEMA],
    "setup_images": {
        "contract_deployer": "str",
        "el_genesis_builder": "str",
        "validator_config_generator": "str",
    },
    "network_params": NETWORK_PARAMS_SCHEMA,
    "additional_services": [
        "items",
        [
            getattr(constants.ADDITIONAL_SERVICES, field)
            for field in dir(constants.ADDITIONAL_SERVICES)
        ],
    ],
    "sequence_store_params": {
        "image": "str",
        "redpanda_image": "str",
        "redpanda_count": "int",
        "gateway_count": "int",
        "envoy_image": "str",
    },
    "status_checker_params": {"image": "str"},
    "ethstats_params": {"image": "str", "ws_secret": "str"},
    "observability_params": {"deploy_panoptichain": "bool"},
    "nginx_params": {"image": "str"},
    "pos_gateway_params": {"image": "str"},
}

INPUT_SCHEMA = {
    "dev": {
        "l1_backend": "str",
        "should_deploy_l1": "bool",
        "l1_rpc_url": "str",
        "should_deploy_matic_contracts": "bool",
        "l2_el_genesis_filepath": "str",
        "l2_cl_genesis_filepath": "str",
        "matic_contract_addresses_filepath": "str",
    },
    # The ethereum-package validates its own args (its sanity_check rejects an
    # unknown key); kurtosis-pos passes the section through untouched.
    "ethereum_package": None,
    "anvil": {
        "image": "str",
        # ANVIL_ARGS["network_id"] is constants.L1_CHAIN_ID, the quoted string
        # "3151908", and the predeploy branch compares it as one.
        "network_id": "str",
        "block_time": "int",
        "slots_in_epoch": "int",
    },
    "polygon_pos_package": POLYGON_POS_SCHEMA,
}

# Additional-service params that must be empty when their service is not in
# `additional_services`. The parser returns {} for a service that is not
# deployed, so this runs on the raw input.
ADDITIONAL_SERVICE_PARAMS = {
    "status_checker_params": constants.ADDITIONAL_SERVICES.status_checker,
    "ethstats_params": constants.ADDITIONAL_SERVICES.ethstats,
    "observability_params": constants.ADDITIONAL_SERVICES.observability,
    "nginx_params": constants.ADDITIONAL_SERVICES.nginx,
    "pos_gateway_params": constants.ADDITIONAL_SERVICES.pos_gateway,
}

VALID_L1_BACKENDS = [
    constants.L1_BACKEND.anvil,
    constants.L1_BACKEND.ethereum_package,
]

VALID_PARTICIPANT_KINDS = [
    constants.PARTICIPANT_KIND.validator,
    constants.PARTICIPANT_KIND.rpc,
]

VALID_CL_CLIENTS = [constants.CL_TYPE.heimdall_v2]
VALID_EL_CLIENTS = [constants.EL_TYPE.bor]
VALID_CLIENT_COMBINATIONS = {
    constants.CL_TYPE.heimdall_v2: [
        constants.EL_TYPE.bor,
    ],
}

VALID_CL_ENVIRONMENTS = [
    constants.CL_ENVIRONMENT.mainnet,
    constants.CL_ENVIRONMENT.mumbai,
    constants.CL_ENVIRONMENT.local,
]

VALID_LOG_LEVELS = [
    constants.LOG_LEVEL.error,
    constants.LOG_LEVEL.warn,
    constants.LOG_LEVEL.info,
    constants.LOG_LEVEL.debug,
    constants.LOG_LEVEL.trace,
]

VALID_LOG_FORMATS = [
    constants.LOG_FORMAT.text,
    constants.LOG_FORMAT.json,
]


def check_input(input_args):
    """Reject every unknown key and wrong-typed value, in one error.

    Runs on the raw args, before parsing: the parser rebuilds
    polygon_pos_package from known keys, so the value checks would never see an
    unknown key. Every problem is collected so one run reports them all. The
    input is a fixed three-level tree, so the walk is unrolled rather than
    recursive (the Starlark dialect has neither recursion nor while loops).
    """
    problems = []
    if type(input_args) != "dict":
        problems.append(_type_problem("", "dict", input_args))
    else:
        for key in input_args.keys():
            if key not in INPUT_SCHEMA:
                problems.append(_unknown("", key, INPUT_SCHEMA.keys()))
        if "dev" in input_args:
            _check_mapping(input_args["dev"], INPUT_SCHEMA["dev"], "dev", problems)
        if "anvil" in input_args:
            _check_mapping(
                input_args["anvil"], INPUT_SCHEMA["anvil"], "anvil", problems
            )
        if "polygon_pos_package" in input_args:
            _check_polygon_pos(input_args["polygon_pos_package"], problems)
    _check_params_without_service(input_args, problems)
    if problems:
        fail("Invalid input:\n" + "\n".join(["  - " + problem for problem in problems]))


def _check_polygon_pos(polygon_pos_args, problems):
    if type(polygon_pos_args) != "dict":
        problems.append(_type_problem("polygon_pos_package", "dict", polygon_pos_args))
        return
    for key in polygon_pos_args.keys():
        if key not in POLYGON_POS_SCHEMA:
            problems.append(
                _unknown("polygon_pos_package", key, POLYGON_POS_SCHEMA.keys())
            )
    for key in POLYGON_POS_SCHEMA.keys():
        if key not in polygon_pos_args:
            continue
        schema = POLYGON_POS_SCHEMA[key]
        path = "polygon_pos_package." + key
        value = polygon_pos_args[key]
        if type(schema) == "dict":
            _check_mapping(value, schema, path, problems)
        elif type(schema) == "list":
            if schema[0] == "items":
                _check_items(value, schema[1], path, problems)
            else:
                _check_list_of_dicts(value, schema[1], path, problems)
        else:
            _check_type(value, schema, path, problems)


def _check_mapping(value, schema, path, problems):
    if type(value) != "dict":
        problems.append(_type_problem(path, "dict", value))
        return
    for key in value.keys():
        if key not in schema:
            problems.append(_unknown(path, key, schema.keys()))
        else:
            _check_type(value[key], schema[key], path + "." + key, problems)


def _check_list_of_dicts(value, schema, path, problems):
    if type(value) != "list":
        problems.append(_type_problem(path, "list", value))
        return
    for index in range(len(value)):
        _check_mapping(value[index], schema, "{}[{}]".format(path, index), problems)


def _check_items(value, allowed, path, problems):
    if type(value) != "list":
        problems.append(_type_problem(path, "list", value))
        return
    for index in range(len(value)):
        if value[index] not in allowed:
            problems.append(
                '{}[{}]: unknown item "{}". Allowed items: {}.'.format(
                    path, index, value[index], allowed
                )
            )


def _check_type(value, expected, path, problems):
    if _type_name(value) != expected:
        problems.append(_type_problem(path, expected, value))


def _unknown(path, key, allowed_keys):
    full = ".".join([path, key]) if path else key
    message = '{}: unknown key "{}". Allowed keys: {}.'.format(
        full, key, sorted(allowed_keys)
    )
    suggestion = _close_key(key, allowed_keys)
    if suggestion:
        message += ' Did you mean "{}"?'.format(suggestion)
    return message


def _type_problem(path, expected, value):
    return "{}: expected {}, got {}: {}.".format(
        path, expected, _type_name(value), repr(value)
    )


def _type_name(value):
    if value == None:
        return "null"
    name = type(value)
    if name == "string":
        return "str"
    return name


def _close_key(key, allowed):
    for candidate in sorted(allowed):
        if _one_edit(key, candidate):
            return candidate
    return ""


def _one_edit(a, b):
    if a == b:
        return True
    if len(a) == len(b):
        diffs = [index for index in range(len(a)) if a[index] != b[index]]
        if len(diffs) == 1:
            return True
        if (
            len(diffs) == 2
            and diffs[1] == diffs[0] + 1
            and a[diffs[0]] == b[diffs[1]]
            and a[diffs[1]] == b[diffs[0]]
        ):
            return True
        return False
    if len(a) + 1 == len(b):
        return _one_insertion(a, b)
    if len(b) + 1 == len(a):
        return _one_insertion(b, a)
    return False


def _one_insertion(short, long):
    # The first index where short and long differ, or len(short) when short is a
    # prefix of long. Starlark has no while loop, so a for over the range.
    index = len(short)
    for position in range(len(short)):
        if short[position] != long[position]:
            index = position
            break
    return short[index:] == long[index + 1 :]


def _check_params_without_service(input_args, problems):
    polygon_pos_args = input_args.get("polygon_pos_package")
    if type(polygon_pos_args) != "dict":
        return
    additional_services = polygon_pos_args.get("additional_services") or []
    for key in ADDITIONAL_SERVICE_PARAMS.keys():
        service = ADDITIONAL_SERVICE_PARAMS[key]
        if polygon_pos_args.get(key) and service not in additional_services:
            problems.append(
                "polygon_pos_package.{}: `{}` must be empty when {} is not deployed.".format(
                    key, key, service
                )
            )


def sanity_check_polygon_args(plan, input_args):
    # Validate values.
    _validate_str(input_args, "log_level", VALID_LOG_LEVELS)
    _validate_str(input_args, "log_format", VALID_LOG_FORMATS)

    network_params = input_args.get("network_params")

    participants = input_args.get("participants")
    _validate_participants_count(participants)
    _validate_participants_have_validator(participants)
    _validate_participants_have_producing_validator(participants)
    for p in participants:
        _validate_participant(p)

    setup_images = input_args.get("setup_images")
    validator_config_generator_image = setup_images.get("validator_config_generator")
    heimdall_v2_image = participants[0].get("cl_image")
    _validate_validator_config_generator_image(
        plan, validator_config_generator_image, heimdall_v2_image
    )

    cl_environment = network_params.get("cl_environment")
    _validate_cl_environment(cl_environment)

    # The parser already rejects store params without an opted-in participant;
    # here we validate the counts themselves.
    sequence_store_params = input_args.get("sequence_store_params", {})
    if sequence_store_params:
        _validate_strictly_positive_int(sequence_store_params, "redpanda_count")
        _validate_strictly_positive_int(sequence_store_params, "gateway_count")

    # Make sure status checker params are defined only if the status checker is deployed.
    additional_services = input_args.get("additional_services", [])
    if constants.ADDITIONAL_SERVICES.status_checker in additional_services:
        status_checker_params = input_args.get("status_checker_params")
        if not "image" in status_checker_params:
            fail(
                '`status_checker_params` must include the "image" field when the status checker is deployed'
            )

    # Make sure ethstats params are defined only if ethstats is deployed.
    if constants.ADDITIONAL_SERVICES.ethstats in additional_services:
        ethstats_params = input_args.get("ethstats_params")
        if not "image" in ethstats_params:
            fail(
                '`ethstats_params` must include the "image" field when ethstats is deployed'
            )

    # Make sure nginx params are defined only if nginx is deployed.
    if constants.ADDITIONAL_SERVICES.nginx in additional_services:
        nginx_params = input_args.get("nginx_params")
        if not "image" in nginx_params:
            fail(
                '`nginx_params` must include the "image" field when nginx is deployed.'
            )

    # Make sure pos_gateway params are defined only if pos_gateway is deployed.
    if constants.ADDITIONAL_SERVICES.pos_gateway in additional_services:
        pos_gateway_params = input_args.get("pos_gateway_params")
        if not "image" in pos_gateway_params:
            fail(
                '`pos_gateway_params` must include the "image" field when pos_gateway is deployed.'
            )

    plan.print("Sanity check passed")


def sanity_check_dev_args(plan, input_args):
    # Validate values.
    l1_backend = input_args.get("l1_backend")
    if l1_backend not in VALID_L1_BACKENDS:
        fail(
            'Invalid L1 backend: "{}". Allowed values: {}.'.format(
                l1_backend, VALID_L1_BACKENDS
            )
        )

    should_deploy_l1 = input_args.get("should_deploy_l1")
    if not should_deploy_l1:
        l1_rpc_url = input_args.get("l1_rpc_url")
        if l1_rpc_url == "":
            fail(
                "`dev.l1_rpc_url` must be specified when `dev.should_deploy_l1` is set to false!"
            )

    should_deploy_matic_contracts = input_args.get("should_deploy_matic_contracts")
    if not should_deploy_matic_contracts:
        l2_el_genesis_filepath = input_args.get("l2_el_genesis_filepath")
        if l2_el_genesis_filepath == "":
            fail(
                "`dev.l2_el_genesis_filepath` must be specified when `dev.should_deploy_matic_contracts` is set to false!"
            )

        l2_cl_genesis_filepath = input_args.get("l2_cl_genesis_filepath")
        if l2_cl_genesis_filepath == "":
            fail(
                "`dev.l2_cl_genesis_filepath` must be specified when `dev.should_deploy_matic_contracts` is set to false!"
            )

        matic_contract_addresses_filepath = input_args.get(
            "matic_contract_addresses_filepath", ""
        )
        if matic_contract_addresses_filepath == "":
            fail(
                "`dev.matic_contract_addresses_filepath` must be specified when `dev.should_deploy_matic_contracts` is set to false!"
            )


# Renamed in v1.6.0. Called on the raw input, since parsing drops unknown keys
# before sanity_check_polygon_args sees them. Remove after one release.
def check_renamed_ethstats(input_args):
    if "ethstats_server" in input_args.get("additional_services", []):
        fail("`ethstats_server` was renamed `ethstats`: update `additional_services`.")
    if "ethstats_server_params" in input_args:
        fail("`ethstats_server_params` was renamed `ethstats_params`.")


def _validate_participants_have_validator(participants):
    for p in participants:
        if (
            p.get("kind") == constants.PARTICIPANT_KIND.validator
            and p.get("count", 0) > 0
        ):
            return
    fail("At least one validator participant is required.")


def _validate_participants_have_producing_validator(participants):
    # Stateless-sync validators (el_bor_sync_with_witness=true) have no bor
    # [miner] block and can't seal new blocks. At least one validator must run
    # in normal mode, otherwise the chain has no producers and deadlocks.
    for p in participants:
        if (
            p.get("kind") == constants.PARTICIPANT_KIND.validator
            and p.get("count", 0) > 0
            and not p.get("el_bor_sync_with_witness")
        ):
            return
    fail(
        "At least one validator participant must have `el_bor_sync_with_witness: false` so the network has a block producer."
    )


def _validate_participants_count(participants):
    participants_count = math.sum([p.get("count") for p in participants])
    if participants_count >= len(prefunded_accounts_module.PREFUNDED_ACCOUNTS):
        fail(
            "The total number of participants '{}' exceeds the number of prefunded accounts '{}'. Please generate additional prefunded accounts by following the instructions in 'src/prefunded_accounts/README.md'.".format(
                participants_count, len(prefunded_accounts_module.PREFUNDED_ACCOUNTS)
            )
        )


def _validate_participant(p):
    _validate_str(p, "kind", VALID_PARTICIPANT_KINDS)
    _validate_str(p, "cl_type", VALID_CL_CLIENTS)
    _validate_str(p, "el_type", VALID_EL_CLIENTS)

    # Validate client combination.
    cl_type = p.get("cl_type")
    el_type = p.get("el_type")
    if cl_type in VALID_CLIENT_COMBINATIONS:
        valid_combinations = VALID_CLIENT_COMBINATIONS[cl_type]
        if el_type not in valid_combinations:
            fail(
                'Invalid client combination. The CL client "{}" does not support the EL client "{}". Valid combinations are: "{}".'.format(
                    cl_type, el_type, valid_combinations
                )
            )
    else:
        fail('The CL client "{}" has no valid client combination.'.format(cl_type))

    _validate_str(p, "cl_log_level", VALID_LOG_LEVELS)
    _validate_str(p, "el_log_level", VALID_LOG_LEVELS)
    _validate_str(p, "cl_log_format", VALID_LOG_FORMATS)
    _validate_str(p, "el_log_format", VALID_LOG_FORMATS)
    _validate_strictly_positive_int(p, "count")

    if not p.get("el_bor_sync_with_witness"):
        stateless_parallel_import = p.get("el_bor_stateless_parallel_import")
        if stateless_parallel_import:
            fail(
                'The "el_bor_stateless_parallel_import" parameter can only be enabled when "el_bor_sync_with_witness" is set to true.'
            )


def _validate_validator_config_generator_image(plan, image, heimdall_v2_image):
    # The generator image is tagged without the "v" prefix used by heimdall-v2 (0.14.2 vs v0.14.2),
    # and with an optional revision suffix when only the image changes (0.14.2-r1).
    validator_config_generator_tag = image.split(":")[1].lstrip("v")
    base, sep, revision = validator_config_generator_tag.rpartition("-r")
    if sep and revision.isdigit():
        validator_config_generator_tag = base
    heimdall_v2_tag = heimdall_v2_image.split(":")[1].lstrip("v")
    if validator_config_generator_tag != heimdall_v2_tag:
        plan.print(
            'WARN: The validator_config_generator image tag "{}" does not match the heimdall-v2 image tag "{}".'.format(
                validator_config_generator_tag, heimdall_v2_tag
            )
        )


# The CL environment is used to specify the height for applying specific selection algorithms, span
# overrides, or hardforks. It also determines the default seeds.
def _validate_cl_environment(cl_environment):
    if cl_environment:
        if cl_environment not in VALID_CL_ENVIRONMENTS:
            fail(
                'Invalid CL environment: "{}". Allowed values: {}.'.format(
                    cl_environment, VALID_CL_ENVIRONMENTS
                )
            )


def _validate_str(input, attribute, allowed_values):
    value = input.get(attribute)
    if value and value not in allowed_values:
        fail(
            'Invalid "{}" attribute: "{}". Allowed value(s): {}.'.format(
                attribute, value, allowed_values
            )
        )


def _validate_strictly_positive_int(input, attribute):
    value = input.get(attribute)
    if value == None:
        return
    if type(value) != "int":
        fail(
            'Invalid "{}": must be an integer, got {}: {}.'.format(
                attribute, type(value), repr(value)
            )
        )
    if value <= 0:
        fail(
            'Invalid "{}": must be strictly positive, got: {}.'.format(attribute, value)
        )
