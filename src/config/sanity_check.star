constants = import_module("./constants.star")
math = import_module("../math/math.star")
prefunded_accounts_module = import_module("../prefunded_accounts/accounts.star")


# The allowed-key tree and expected leaf types of the args file, for check_input
# below. A dict node is a mapping of allowed keys; ["list_of_dicts", schema] is a
# list whose entries are checked against schema; ["items", [names]] is a list
# whose entries must be one of names; None delegates the subtree to the package
# that owns it (ethereum_package is validated by the pinned upstream). Leaf
# types are "bool", "int", "str" and "list_str" (a list of non-empty strings).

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
    "el_bor_accept_private_tx": "bool",
    "el_bor_enable_private_tx_relay": "bool",
    "el_bor_private_tx_bp_endpoints": "list_str",
    "el_bor_enable_preconfs": "bool",
    "el_bor_disable_pending_block": "bool",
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
    "cl_avg_checkpoint_length": "int_str",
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
        "predeploy_l1_contracts": "bool",
    },
    # The ethereum-package validates its own args (its sanity_check rejects an
    # unknown key); kurtosis-pos passes the section through untouched.
    "ethereum_package": None,
    "anvil": {
        "image": "str",
        # A chain id: a positive integer or a string of digits (the default is
        # the quoted string "3151908").
        "network_id": "int_str",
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

# Value-check bounds and formats, for check_input. INT64_MAX is the largest gas
# limit bor accepts; the sprint/span durations are bounded generously, the point
# being to catch a zero or an obviously mistyped order of magnitude.
INT64_MAX = 9223372036854775807
MAX_BLOCK_INTERVAL_SECONDS = 3600
MAX_DURATION = 100000

HEX_DIGITS = "0123456789abcdefABCDEF"
DIGITS = "0123456789"
# "us" and "µs" are the same Go unit, both accepted.
DURATION_UNITS = ["ns", "us", "µs", "ms", "s", "m", "h"]
URL_PREFIXES = ["http://", "https://", "ws://", "wss://"]
MNEMONIC_WORD_COUNTS = [12, 15, 18, 21, 24]
MNEMONIC_ALPHABET = "abcdefghijklmnopqrstuvwxyz"
IMAGE_REFERENCE_CHARS = (
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/:@"
)

# Participant keys that hold an image reference, and the service-param sections
# that hold one too.
PARTICIPANT_IMAGE_KEYS = ["cl_image", "el_image", "cl_queue_image"]
SERVICE_IMAGE_KEYS = ["image", "redpanda_image", "envoy_image"]


def check_input(input_args):
    """Reject every unknown key and invalid value, in one error.

    Runs on the raw args, before parsing: the parser rebuilds
    polygon_pos_package from known keys, so the checks would never see an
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
            _check_dev_values(input_args["dev"], problems)
        if "anvil" in input_args:
            _check_mapping(
                input_args["anvil"], INPUT_SCHEMA["anvil"], "anvil", problems
            )
            _check_anvil_values(input_args["anvil"], problems)
        if "polygon_pos_package" in input_args:
            _check_polygon_pos(input_args["polygon_pos_package"], problems)
            _check_polygon_pos_values(input_args["polygon_pos_package"], problems)
        _check_l1_backend_sections(input_args, problems)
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
    if expected == "list_str":
        if type(value) != "list":
            problems.append(_type_problem(path, "list", value))
            return
        for index in range(len(value)):
            item = value[index]
            if type(item) != "string" or len(item) == 0:
                problems.append(
                    "{}[{}]: must be a non-empty string, got {}.".format(
                        path, index, repr(item)
                    )
                )
        return
    if expected == "int_str":
        # A chain id or a count that the package renders as a string: accept a
        # positive integer or a string of digits, nothing else.
        if _is_positive_int_or_digits(value):
            return
        problems.append(
            "{}: must be a positive integer or a string of digits, got {}.".format(
                path, repr(value)
            )
        )
        return
    if _type_name(value) != expected:
        problems.append(_type_problem(path, expected, value))


def _is_positive_int_or_digits(value):
    if type(value) == "int":
        return value >= 1
    if type(value) == "string":
        return _is_positive_digits(value)
    return False


def _is_positive_digits(value):
    if len(value) == 0:
        return False
    positive = False
    for index in range(len(value)):
        if value[index] not in DIGITS:
            return False
        if value[index] != "0":
            positive = True
    return positive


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
    # A non-list is already reported by the type check; a substring test on a
    # string would misreport which services are deployed.
    if type(additional_services) != "list":
        return
    for key in ADDITIONAL_SERVICE_PARAMS.keys():
        service = ADDITIONAL_SERVICE_PARAMS[key]
        if polygon_pos_args.get(key) and service not in additional_services:
            problems.append(
                "polygon_pos_package.{}: `{}` must be empty when {} is not deployed.".format(
                    key, key, service
                )
            )


def _check_l1_backend_sections(input_args, problems):
    # The effective backend is dev.l1_backend when set, else the parser's
    # default, constants.L1_BACKEND.ethereum_package (input_parser.DEV_ARGS). A
    # section that does not match the backend is dead config, most likely a
    # leftover. Only a section that is present is reported.
    effective_backend = constants.L1_BACKEND.ethereum_package
    dev_args = input_args.get("dev")
    if type(dev_args) == "dict" and "l1_backend" in dev_args:
        effective_backend = dev_args["l1_backend"]
    if "anvil" in input_args and effective_backend != constants.L1_BACKEND.anvil:
        problems.append(
            'anvil: the section is set but dev.l1_backend is "{}"; set dev.l1_backend to "{}" or remove the anvil section.'.format(
                effective_backend, constants.L1_BACKEND.anvil
            )
        )
    if (
        "ethereum_package" in input_args
        and effective_backend == constants.L1_BACKEND.anvil
    ):
        problems.append(
            'ethereum_package: the section is set but dev.l1_backend is "{}"; set dev.l1_backend to "{}" or remove the ethereum_package section.'.format(
                constants.L1_BACKEND.anvil, constants.L1_BACKEND.ethereum_package
            )
        )


def _check_dev_values(dev_args, problems):
    if type(dev_args) != "dict":
        return
    if "l1_rpc_url" in dev_args:
        _check_url(problems, "dev.l1_rpc_url", dev_args["l1_rpc_url"])


def _check_anvil_values(anvil_args, problems):
    if type(anvil_args) != "dict":
        return
    if "image" in anvil_args:
        _check_image(problems, "anvil.image", anvil_args["image"])
    if "block_time" in anvil_args:
        _check_range(
            problems,
            "anvil.block_time",
            anvil_args["block_time"],
            1,
            MAX_BLOCK_INTERVAL_SECONDS,
        )
    if "slots_in_epoch" in anvil_args:
        _check_range(
            problems,
            "anvil.slots_in_epoch",
            anvil_args["slots_in_epoch"],
            1,
            MAX_DURATION,
        )


def _check_polygon_pos_values(polygon_pos_args, problems):
    if type(polygon_pos_args) != "dict":
        return
    participants = polygon_pos_args.get("participants")
    if type(participants) == "list":
        for index in range(len(participants)):
            _check_participant_values(
                participants[index],
                "polygon_pos_package.participants[{}]".format(index),
                problems,
            )
    network_params = polygon_pos_args.get("network_params")
    if type(network_params) == "dict":
        _check_network_params_values(network_params, problems)
    setup_images = polygon_pos_args.get("setup_images")
    if type(setup_images) == "dict":
        for key in [
            "contract_deployer",
            "el_genesis_builder",
            "validator_config_generator",
        ]:
            if key in setup_images:
                _check_image(
                    problems,
                    "polygon_pos_package.setup_images." + key,
                    setup_images[key],
                )
    for section in [
        "sequence_store_params",
        "status_checker_params",
        "ethstats_params",
        "nginx_params",
        "pos_gateway_params",
    ]:
        params = polygon_pos_args.get(section)
        if type(params) != "dict":
            continue
        for key in SERVICE_IMAGE_KEYS:
            if key in params:
                _check_image(
                    problems,
                    "polygon_pos_package.{}.{}".format(section, key),
                    params[key],
                )
    _check_duplicate_items(
        polygon_pos_args.get("additional_services"),
        "polygon_pos_package.additional_services",
        problems,
    )


def _check_participant_values(participant, path, problems):
    if type(participant) != "dict":
        return
    if "count" in participant:
        _check_range(problems, path + ".count", participant["count"], 1, None)
    for key in PARTICIPANT_IMAGE_KEYS:
        if key in participant:
            _check_image(problems, path + "." + key, participant[key])
    endpoints = participant.get("el_bor_private_tx_bp_endpoints")
    if type(endpoints) == "list":
        for index in range(len(endpoints)):
            _check_url(
                problems,
                "{}.el_bor_private_tx_bp_endpoints[{}]".format(path, index),
                endpoints[index],
            )
    if "cl_storage_pruning_interval" in participant:
        _check_duration(
            problems,
            path + ".cl_storage_pruning_interval",
            participant["cl_storage_pruning_interval"],
        )


def _check_network_params_values(network_params, problems):
    prefix = "polygon_pos_package.network_params."
    if "el_gas_limit" in network_params:
        # A positive gas limit that fits an int64.
        _check_range(
            problems,
            prefix + "el_gas_limit",
            network_params["el_gas_limit"],
            1,
            INT64_MAX,
        )
    if "el_block_interval_seconds" in network_params:
        _check_range(
            problems,
            prefix + "el_block_interval_seconds",
            network_params["el_block_interval_seconds"],
            1,
            MAX_BLOCK_INTERVAL_SECONDS,
        )
    if "el_sprint_duration" in network_params:
        _check_range(
            problems,
            prefix + "el_sprint_duration",
            network_params["el_sprint_duration"],
            1,
            MAX_DURATION,
        )
    if "el_span_duration" in network_params:
        _check_range(
            problems,
            prefix + "el_span_duration",
            network_params["el_span_duration"],
            1,
            MAX_DURATION,
        )
    if "el_span_duration" in network_params and "el_sprint_duration" in network_params:
        span = network_params["el_span_duration"]
        sprint = network_params["el_sprint_duration"]
        if type(span) == "int" and type(sprint) == "int" and span < sprint:
            problems.append(
                "{}el_span_duration: must be at least el_sprint_duration ({}), got {}.".format(
                    prefix, sprint, span
                )
            )
    if "validator_stake_amount_eth" in network_params:
        _check_range(
            problems,
            prefix + "validator_stake_amount_eth",
            network_params["validator_stake_amount_eth"],
            1,
            None,
        )
    if "validator_top_up_fee_amount_eth" in network_params:
        _check_range(
            problems,
            prefix + "validator_top_up_fee_amount_eth",
            network_params["validator_top_up_fee_amount_eth"],
            0,
            None,
        )
    if "admin_private_key" in network_params:
        _check_hex_key(
            problems, prefix + "admin_private_key", network_params["admin_private_key"]
        )
    for key in [
        "cl_span_poll_interval",
        "cl_checkpoint_poll_interval",
        "cl_checkpoint_buffer_time",
    ]:
        if key in network_params:
            _check_duration(problems, prefix + key, network_params[key])
    if "preregistered_validator_keys_mnemonic" in network_params:
        _check_mnemonic(
            problems,
            prefix + "preregistered_validator_keys_mnemonic",
            network_params["preregistered_validator_keys_mnemonic"],
        )


def _check_range(problems, path, value, minimum, maximum):
    # The type check already reports a non-int, and a bool is a separate type.
    if type(value) != "int":
        return
    if minimum != None and value < minimum:
        problems.append("{}: must be at least {}, got {}.".format(path, minimum, value))
    if maximum != None and value > maximum:
        problems.append("{}: must be at most {}, got {}.".format(path, maximum, value))


def _check_hex_key(problems, path, value):
    if not _is_checkable_string(value):
        return
    if not _is_hex_key(value):
        problems.append(
            "{}: must be 64 hex characters, optionally prefixed with 0x.".format(path)
        )


def _check_duration(problems, path, value):
    if not _is_checkable_string(value):
        return
    if not _is_duration(value):
        problems.append(
            "{}: must be a duration such as 5s, 10m0s or 1h30m.".format(path)
        )


def _check_image(problems, path, value):
    if not _is_checkable_string(value):
        return
    if not _is_image(value):
        problems.append("{}: must be a valid image reference.".format(path))


def _check_url(problems, path, value):
    if not _is_checkable_string(value):
        return
    if not _is_http_url(value):
        problems.append("{}: must be an http(s) or ws(s) URL.".format(path))


def _check_mnemonic(problems, path, value):
    if not _is_checkable_string(value):
        return
    if not _is_mnemonic(value):
        problems.append("{}: must be a 12/15/18/21/24-word mnemonic.".format(path))


def _check_duplicate_items(value, path, problems):
    if type(value) != "list":
        return
    counts = {}
    for item in value:
        if type(item) != "string":
            continue
        if item in counts:
            counts[item] += 1
        else:
            counts[item] = 1
    for item in counts.keys():
        if counts[item] > 1:
            problems.append('{}: "{}" appears more than once.'.format(path, item))


def _is_checkable_string(value):
    # A non-string is already reported by the type check. A value with an
    # unresolved "${...}" template is filled in at runtime, so its final form is
    # unknown here.
    return type(value) == "string" and "${" not in value


def _is_hex_key(value):
    # main.star normalizes the key with hex.normalize ("0x" + removeprefix), so
    # the package accepts it with or without the 0x prefix.
    digits = value
    if value[:2] == "0x":
        digits = value[2:]
    if len(digits) != 64:
        return False
    for index in range(len(digits)):
        if digits[index] not in HEX_DIGITS:
            return False
    return True


def _is_duration(value):
    # A Go duration: one or more <number><unit> groups, e.g. "5s", "10m0s",
    # "1h30m". Starlark has no while loop, so the scan is a for over the length
    # with a manual index.
    length = len(value)
    index = 0
    groups = 0
    for _ in range(length + 1):
        if index >= length:
            break
        start = index
        dots = 0
        for position in range(index, length):
            char = value[position]
            if char in "0123456789":
                index = position + 1
            elif char == "." and dots == 0:
                dots += 1
                index = position + 1
            else:
                break
        if index == start:
            return False
        unit_length = _duration_unit_length(value[index:])
        if unit_length == 0:
            return False
        index += unit_length
        groups += 1
    return groups > 0 and index == length


def _duration_unit_length(value):
    for unit in DURATION_UNITS:
        if value[: len(unit)] == unit:
            return len(unit)
    return 0


def _is_image(value):
    # A Docker reference: an optional registry host with an optional port, a
    # repository path, an optional tag and an optional digest. A missing tag or
    # digest is valid (Docker reads "nginx" and "localhost:5000/bor" as
    # ":latest"), so this is a shape check, not a "must pin" rule.
    if len(value) == 0:
        return False
    for index in range(len(value)):
        if value[index] not in IMAGE_REFERENCE_CHARS:
            return False
    # No leading or trailing separator, and no empty segment.
    if value[0] in "/:@" or value[len(value) - 1] in "/:@":
        return False
    for separator in ["//", "::", ":@", "@:"]:
        if separator in value:
            return False
    return True


def _is_http_url(value):
    for prefix in URL_PREFIXES:
        if value[: len(prefix)] == prefix:
            return True
    return False


def _is_mnemonic(value):
    words = value.split(" ")
    if len(words) not in MNEMONIC_WORD_COUNTS:
        return False
    for word in words:
        if len(word) == 0:
            return False
        for index in range(len(word)):
            if word[index] not in MNEMONIC_ALPHABET:
                return False
    return True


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
    _validate_relayers_follow_producers(participants)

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


def _validate_relayers_follow_producers(participants):
    # Bor's relay dials its endpoints once, at boot, and drops the ones that do
    # not answer for good: participants launch in list order, so a relayer must
    # come after every participant that accepts private transactions. An
    # explicit endpoint override is the operator's to order.
    for index in range(len(participants)):
        p = participants[index]
        if not p.get("el_bor_enable_private_tx_relay"):
            continue
        if p.get("el_bor_private_tx_bp_endpoints"):
            continue
        for later in participants[index + 1 :]:
            if later.get("el_bor_accept_private_tx"):
                fail(
                    'Participant {} sets "el_bor_enable_private_tx_relay" but a participant that sets "el_bor_accept_private_tx" is listed after it: the relayer would start before its block producers and drop them for good. List the relayer last.'.format(
                        index + 1
                    )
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

    if p.get("el_bor_private_tx_bp_endpoints") and not p.get(
        "el_bor_enable_private_tx_relay"
    ):
        fail(
            '"el_bor_private_tx_bp_endpoints" is set but "el_bor_enable_private_tx_relay" is false: the endpoints would be ignored.'
        )
    is_block_producer = p.get(
        "kind"
    ) == constants.PARTICIPANT_KIND.validator and not p.get("el_bor_sync_with_witness")
    if p.get("el_bor_accept_private_tx") and not is_block_producer:
        fail(
            '"el_bor_accept_private_tx" only applies to block producers (a validator without "el_bor_sync_with_witness"): a relayer takes users\' private transactions without it, and any other node would never mine them.'
        )
    if p.get("el_bor_enable_private_tx_relay") and p.get("el_bor_sync_with_witness"):
        fail(
            '"el_bor_enable_private_tx_relay" cannot be set with "el_bor_sync_with_witness": a stateless node has no transaction pool.'
        )
    if p.get("el_bor_disable_pending_block") and is_block_producer:
        fail(
            '"el_bor_disable_pending_block" has no effect on a block producer (a validator without "el_bor_sync_with_witness"): bor only applies it to nodes that do not produce blocks.'
        )
    if p.get("el_bor_enable_preconfs") and not p.get("el_bor_enable_private_tx_relay"):
        fail(
            '"el_bor_enable_preconfs" requires "el_bor_enable_private_tx_relay": preconfirmations are forwarded to the block producers the relay resolves.'
        )
    if (
        p.get("el_bor_enable_private_tx_relay")
        and p.get("kind") != constants.PARTICIPANT_KIND.rpc
    ):
        fail(
            '"el_bor_enable_private_tx_relay" is only valid on rpc participants: the relayer is a separate role from the block producer.'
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
