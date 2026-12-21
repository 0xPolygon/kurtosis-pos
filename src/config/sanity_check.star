constants = import_module("./constants.star")
math = import_module("../math/math.star")
prefunded_accounts_module = import_module("../prefunded_accounts/accounts.star")


POLYGON_POS_PARAMS = {
    "log_level": [],
    "log_format": [],
    "participants": [
        "kind",
        "cl_type",
        "cl_image",
        "cl_log_level",
        "cl_log_format",
        "cl_queue_image",
        "cl_min_retain_blocks",
        "cl_compact_enabled",
        "cl_compaction_interval",
        "cl_storage_pruning_interval",
        "cl_indexer_pruning_enabled",
        "el_type",
        "el_image",
        "el_log_level",
        "el_log_format",
        "el_bor_produce_witness",  # Allow bor to start producing witnesses.
        "el_bor_sync_with_witness",  # Enable bor to sync new blocks using witnesses.
        "el_bor_stateless_parallel_import",  # Enable bor to use parallel import in stateless mode.
        "el_bor_archive_mode",  # Run bor with gcmode=archive for full historical state retention.
        "el_bor_use_sequence_store",  # Render bor's [sequencer] section against the enclave sequence store.
        "el_bor_enable_import_src",  # Enable bor's pipelined state root computation during block import.
        "count",
    ],
    "setup_images": [
        "contract_deployer",
        "el_genesis_builder",
        "validator_config_generator",
    ],
    "network_params": [
        "admin_private_key",
        "preregistered_validator_keys_mnemonic",
        "validator_stake_amount_eth",
        "validator_top_up_fee_amount_eth",
        "cl_environment",
        "cl_span_poll_interval",
        "cl_checkpoint_poll_interval",
        "cl_max_age_num_blocks",
        "cl_avg_checkpoint_length",
        "cl_checkpoint_buffer_time",
        "el_block_interval_seconds",
        "el_sprint_duration",
        "el_span_duration",
        "el_gas_limit",
        "el_setup_transactions",
        # hardforks
        "jaipur_fork_block",
        "delhi_fork_block",
        "indore_fork_block",
        "ahmedabad_fork_block",
        "bhilai_fork_block",
        "rio_fork_block",
        "madhugiri_fork_block",
        "madhugiri_pro_fork_block",
        "dandeli_fork_block",
        "lisovo_fork_block",
        "lisovo_pro_fork_block",
        "giugliano_fork_block",
        "chicago_fork_block",
        "valencia_fork_block",
        "austin_fork_block",
        "hampi_fork_block",
        "uburu_fork_block",
        "salvador_fork_block",
        "native_staking_fork_block",
        "native_staking_contract",
        "native_staking_distributor_contract",
        "native_staking_heimdall_stand_in",
        "native_staking_heimdall_fork_height",
    ],
    "additional_services": [
        getattr(constants.ADDITIONAL_SERVICES, field)
        for field in dir(constants.ADDITIONAL_SERVICES)
    ],
    "sequence_store_params": [
        "image",
        "redpanda_image",
        "redpanda_count",
        "gateway_count",
        "envoy_image",
    ],
    "status_checker_params": [
        "image",
    ],
    "ethstats_server_params": [
        "image",
        "ws_secret",
    ],
    "observability_params": [
        "deploy_panoptichain",
    ],
    "nginx_params": [
        "image",
    ],
    "pos_gateway_params": [
        "image",
    ],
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

VALID_EL_SETUP_TRANSACTION_FIELDS = ["to", "data", "private_key"]

VALID_LOG_FORMATS = [
    constants.LOG_FORMAT.text,
    constants.LOG_FORMAT.json,
]

DEV_PARAMS = [
    "l1_backend",
    "should_deploy_l1",  # boolean
    "l1_rpc_url",
    "should_deploy_matic_contracts",  # boolean
    "l2_el_genesis_filepath",
    "l2_cl_genesis_filepath",
    "matic_contract_addresses_filepath",
]


def sanity_check_polygon_args(plan, input_args):
    # Validate top-level config.
    for param in input_args.keys():
        if param not in POLYGON_POS_PARAMS.keys():
            fail(
                'Invalid parameter: "{}". Allowed fields: {}.'.format(
                    param, POLYGON_POS_PARAMS.keys()
                )
            )

    # Validate keys.
    _validate_str(input_args, "log_level", VALID_LOG_LEVELS)
    _validate_str(input_args, "log_format", VALID_LOG_FORMATS)
    _validate_list_of_dict(input_args, "participants")
    _validate_dict(input_args, "setup_images")
    _validate_dict(input_args, "network_params")
    _validate_list(input_args, "additional_services")

    # Validate values.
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

    _validate_el_setup_transactions(network_params.get("el_setup_transactions"))

    # The parser already rejects store params without an opted-in participant;
    # here we validate the counts themselves.
    sequence_store_params = input_args.get("sequence_store_params", {})
    if sequence_store_params:
        _validate_strictly_positive_int(sequence_store_params, "redpanda_count")
        _validate_strictly_positive_int(sequence_store_params, "gateway_count")

    # Make sure status checker params are defined only if the status checker is deployed.
    additional_services = input_args.get("additional_services", [])
    if constants.ADDITIONAL_SERVICES.status_checker in additional_services:
        _validate_dict(input_args, "status_checker_params")
        status_checker_params = input_args.get("status_checker_params")
        if not "image" in status_checker_params:
            fail(
                '`status_checker_params` must include the "image" field when the status checker is deployed'
            )
    else:
        status_checker_params = input_args.get("status_checker_params", {})
        if status_checker_params:
            fail(
                "`status_checker_params` must be empty when the status checker is not deployed."
            )

    # Make sure ethstats server params are defined only if the ethstats server is deployed.
    if constants.ADDITIONAL_SERVICES.ethstats_server in additional_services:
        _validate_dict(input_args, "ethstats_server_params")
        ethstats_server_params = input_args.get("ethstats_server_params")
        if not "image" in ethstats_server_params:
            fail(
                '`ethstats_server_params` must include the "image" field when the status checker is deployed'
            )
    else:
        ethstats_server_params = input_args.get("ethstats_server_params", {})
        if ethstats_server_params:
            fail(
                "`ethstats_server_params` must be empty when the status checker is not deployed."
            )

    # Make sure nginx params are defined only if nginx is deployed.
    if constants.ADDITIONAL_SERVICES.nginx in additional_services:
        _validate_dict(input_args, "nginx_params")
        nginx_params = input_args.get("nginx_params")
        if not "image" in nginx_params:
            fail(
                '`nginx_params` must include the "image" field when nginx is deployed.'
            )
    else:
        nginx_params = input_args.get("nginx_params", {})
        if nginx_params:
            fail("`nginx_params` must be empty when nginx is not deployed.")

    # Make sure pos_gateway params are defined only if pos_gateway is deployed.
    if constants.ADDITIONAL_SERVICES.pos_gateway in additional_services:
        _validate_dict(input_args, "pos_gateway_params")
        pos_gateway_params = input_args.get("pos_gateway_params")
        if not "image" in pos_gateway_params:
            fail(
                '`pos_gateway_params` must include the "image" field when pos_gateway is deployed.'
            )
    else:
        pos_gateway_params = input_args.get("pos_gateway_params", {})
        if pos_gateway_params:
            fail("`pos_gateway_params` must be empty when pos_gateway is not deployed.")

    # Make sure observability params are defined only if the observability stack is deployed.
    if constants.ADDITIONAL_SERVICES.observability in additional_services:
        _validate_dict(input_args, "observability_params")
    else:
        observability_params = input_args.get("observability_params", {})
        if observability_params:
            fail(
                "`observability_params` must be empty when the observability stack is not deployed."
            )

    plan.print("Sanity check passed")


def sanity_check_dev_args(plan, input_args):
    # Validate top-level config.
    for param in input_args.keys():
        if param not in DEV_PARAMS:
            fail(
                'Invalid parameter: "{}". Allowed fields: {}.'.format(param, DEV_PARAMS)
            )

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


def _validate_list(input_args, category):
    allowed_values = POLYGON_POS_PARAMS[category]
    if category in input_args:
        for item in input_args[category]:
            if item not in allowed_values:
                fail(
                    'Invalid item: "{}" in "{}" list. Allowed items: {}.'.format(
                        item,
                        category,
                        allowed_values,
                    )
                )


def _validate_dict(input_args, category):
    allowed_params = POLYGON_POS_PARAMS[category]
    if category in input_args:
        item = input_args[category]
        if item:
            for param in item.keys():
                if param not in allowed_params:
                    fail(
                        'Invalid key: "{}" in "{}" dict. Allowed keys: {}.'.format(
                            param, category, allowed_params
                        )
                    )


def _validate_list_of_dict(input_args, category):
    allowed_keys = POLYGON_POS_PARAMS[category]
    if category in input_args:
        for item in input_args[category]:
            for key in item.keys():
                if key not in allowed_keys:
                    fail(
                        'Invalid key: "{}" in "{}" list of dict. Allowed keys: {}.'.format(
                            key, category, allowed_keys
                        )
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


def _validate_el_setup_transactions(transactions):
    if not transactions:
        return

    if type(transactions) != "list":
        fail('"el_setup_transactions" must be a list of transactions.')

    for i, transaction in enumerate(transactions):
        if type(transaction) != "dict":
            fail(
                'Invalid transaction {} in "el_setup_transactions": expected a dict.'.format(
                    i
                )
            )
        for field in transaction.keys():
            if field not in VALID_EL_SETUP_TRANSACTION_FIELDS:
                fail(
                    'Invalid field: "{}" in transaction {} of "el_setup_transactions". Allowed fields: {}.'.format(
                        field, i, VALID_EL_SETUP_TRANSACTION_FIELDS
                    )
                )
        if not _is_hex(transaction.get("data")):
            fail(
                'Invalid "data" in transaction {} of "el_setup_transactions": expected a quoted 0x-prefixed hex string.'.format(
                    i
                )
            )
        to = transaction.get("to")
        if to != None and not (_is_hex(to) and len(to) == 42):
            fail(
                'Invalid "to" in transaction {} of "el_setup_transactions": expected a quoted 0x-prefixed address.'.format(
                    i
                )
            )
        private_key = transaction.get("private_key")
        if private_key != None and not (
            _is_hex(private_key) and len(private_key) == 66
        ):
            fail(
                'Invalid "private_key" in transaction {} of "el_setup_transactions": expected a quoted 0x-prefixed 32-byte hex string.'.format(
                    i
                )
            )


def _is_hex(value):
    if type(value) != "string" or value[:2] != "0x" or len(value) <= 2:
        return False

    for c in value[2:].elems():
        if c not in "0123456789abcdefABCDEF":
            return False
    return len(value) % 2 == 0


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
