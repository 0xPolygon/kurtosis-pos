constants = import_module("./constants.star")
math = import_module("../math/math.star")
sanity_check = import_module("./sanity_check.star")


DEV_ARGS = {
    # L1 chain: ethereum-package (geth and lighthouse, with a beacon chain) or
    # anvil (a single lightweight node).
    "l1_backend": constants.L1_BACKEND.ethereum_package,
    # Deploy the L1. When false, dev.l1_rpc_url must point at an existing L1.
    "should_deploy_l1": True,
    # Deploy the contract suite on both layers. When false, the L2 genesis files
    # and the contract addresses must be provided instead.
    "should_deploy_matic_contracts": True,
}


ANVIL_ARGS = {
    "image": constants.IMAGES.get("l1_anvil_image"),
    # Chain id of the L1, kept as a string.
    "network_id": constants.L1_CHAIN_ID,
    # Seconds between blocks. Anvil also mines a block on each transaction.
    "block_time": 1,
    "slots_in_epoch": 2,  # block_time * slots_in_epoch = total seconds to transition a block from latest to safest
}


ETHEREUM_PACKAGE_ARGS = {
    "global_log_level": constants.LOG_LEVEL.info,
    # Custom property to set log format for all clients in the package.
    # Supported log formats are defined in `constants.LOG_FORMAT`.
    "global_log_format": constants.LOG_FORMAT.text,
    "participants": [
        {
            # General
            "count": 1,
            # Consensus client
            "cl_type": "lighthouse",
            "cl_image": constants.IMAGES.get("l1_cl_image"),
            "cl_max_cpu": 2000,  # in milicores (2 cores)
            "cl_max_mem": 4096,  # in megabytes (4 GB)
            # Execution client
            "el_type": "geth",
            "el_image": constants.IMAGES.get("l1_el_image"),
            "el_max_cpu": 3000,  # in milicores (3 cores)
            "el_max_mem": 8192,  # in megabytes (8 GB)
            # Validator client
            "use_separate_vc": True,
            "vc_type": "lighthouse",
            "vc_image": constants.IMAGES.get("l1_cl_image"),
            "vc_max_cpu": 2000,  # in milicores (2 cores)
            "vc_max_mem": 4096,  # in megabytes (4 GB)
            # Fulu hard fork config
            # In PeerDAS, a supernode is a node that custodies and samples all data columns (i.e. holds full awareness
            # of the erasure-coded blob data) and helps with distributed blob building — computing proofs and
            # broadcasting data on behalf of the proposer.
            # Since we don't enable perfect PeerDAS in the config, we need to have at least one supernode.
            "supernode": True,
        },
    ],
    "network_params": {
        "network_id": constants.L1_CHAIN_ID,
        "prefunded_accounts": "",
        # Seconds per L1 slot, which is also the L1 block time.
        "seconds_per_slot": 1,
        # The "minimal" preset is useful for rapid testing and development.
        # It takes 192 seconds to get to finalized epoch vs 1536 seconds with mainnet defaults.
        "preset": "minimal",
        # Ethereum hard fork configurations.
        # Supported fork epochs are documented in `static_files/genesis-generation-config/el-cl/values.env.tmpl`.
        # in the ethereum package repository.
        # Every fork activates at genesis, so the L1 never has to reach a later epoch
        # before contracts can be deployed.
        "altair_fork_epoch": 0,
        "bellatrix_fork_epoch": 0,
        "capella_fork_epoch": 0,
        "deneb_fork_epoch": 0,
        "electra_fork_epoch": 0,
        "fulu_fork_epoch": 0,  # Requires a supernode or perfect PeerDAS to be enabled.
        # Blob parameter only (BPO) forks bump the blob target/max. BPO 3 to 5 stay
        # disabled, as in the ethereum package defaults.
        "bpo_1_epoch": 0,
        "bpo_2_epoch": 0,
        # Glamsterdam: Gloas (CL) + Amsterdam (EL).
        "gloas_fork_epoch": 0,
    },
    # Keep the L1 data in persistent volumes, so it survives a service restart.
    "persistent": True,
}

# Log level and format are not set by default here to allow global log level override.
POLYGON_POS_PARTICIPANT = {
    # A validator signs blocks and takes part in consensus; an rpc node only
    # follows the chain and serves requests.
    "kind": constants.PARTICIPANT_KIND.validator,
    "cl_type": constants.CL_TYPE.heimdall_v2,
    "cl_image": constants.IMAGES.get("l2_cl_heimdall_v2_image"),
    # Message queue the heimdall bridge of a validator uses.
    "cl_queue_image": constants.IMAGES.get("l2_cl_queue_image"),
    # Blocks heimdall keeps below the head when it prunes CometBFT blocks. 0
    # disables the pruning.
    "cl_min_retain_blocks": constants.CL_MIN_RETAIN_BLOCKS,
    # Force a database compaction after pruning, to give the disk space back.
    # Only useful together with cl_min_retain_blocks.
    "cl_compact_enabled": constants.CL_COMPACT_ENABLED,
    # Pruned blocks to accumulate before each compaction.
    "cl_compaction_interval": constants.CL_COMPACTION_INTERVAL,
    # Time between two background pruning runs, as a Go duration.
    "cl_storage_pruning_interval": constants.CL_STORAGE_PRUNING_INTERVAL,
    # Prune the transaction indexer too.
    "cl_indexer_pruning_enabled": constants.CL_INDEXER_PRUNING_ENABLED,
    "el_type": constants.EL_TYPE.bor,
    "el_image": constants.IMAGES.get("l2_el_bor_image"),
    "count": 1,
}

POLYGON_POS_EL_BOR_PARTICIPANT = {
    # Produce a witness for each block, so stateless nodes can follow the chain.
    # Off by default on a participant that syncs with witnesses.
    "el_bor_produce_witness": True,
    # Run as a stateless node: sync blocks with their witnesses instead of
    # executing them against a full state. Such a node has no transaction pool
    # and cannot produce blocks, and at least one other validator must produce.
    "el_bor_sync_with_witness": False,
    # Import the witnesses of a stateless node in parallel. Needs
    # el_bor_sync_with_witness.
    "el_bor_stateless_parallel_import": False,
    # Keep the state of every block (gcmode archive and the whole history), for
    # debug_traceTransaction or eth_call on a past block. Orthogonal to the kind.
    "el_bor_archive_mode": False,
    # Plug the node into the sequence store (preconfirmation experiment). Needs
    # a bor image that supports it, and deploys the store.
    "el_bor_use_sequence_store": False,
    # Compute the state root of a block while the next one executes. Turn it off
    # on a node meant to cross-check the regular import.
    "el_bor_enable_import_src": True,
    # Block-producer side (validators that produce blocks). Accepts
    # eth_sendRawTransactionPrivate from a relayer.
    "el_bor_accept_private_tx": False,
    # Relayer side (rpc participants only). Forwards the private transactions to
    # the block producers below.
    "el_bor_enable_private_tx_relay": False,
    # Block producers the relayer forwards to. Empty means the RPC URL of every
    # block producer with el_bor_accept_private_tx.
    "el_bor_private_tx_bp_endpoints": [],
    # Relayer side, requires the private-tx relay. Accepts transactions for
    # preconfirmations and forwards them to the same block producers.
    "el_bor_enable_preconfs": False,
    # The `pending` block is unavailable. Only for nodes that do not produce
    # blocks (rpc or stateless), since bor ignores it on a block producer.
    "el_bor_disable_pending_block": False,
}

POLYGON_POS_PACKAGE_ARGS = {
    "log_level": constants.LOG_LEVEL.info,
    "log_format": constants.LOG_FORMAT.text,
    # The first participant is a validator and an archive node.
    "participants": [POLYGON_POS_PARTICIPANT | {"el_bor_archive_mode": True}],
    "setup_images": {
        "contract_deployer": constants.IMAGES.get("pos_contract_deployer_image"),
        "el_genesis_builder": constants.IMAGES.get("pos_el_genesis_builder_image"),
        "validator_config_generator": constants.IMAGES.get(
            "pos_validator_config_generator_image"
        ),
    },
    "network_params": {
        # Admin account generated using `cast wallet new`.
        # This private key is used to deploy Polygon PoS contracts on both L1 and L2.
        # It is public: a devnet key, never to be reused.
        "admin_private_key": "0xd40311b5a5ca5eaeb48dfba5403bde4993ece8eccf4190e98e19fcd4754260ea",
        # Validators params.
        # Mnemonic anvil derives its funded accounts from. The ethereum-package
        # backend does not use it and only accepts the default. The validator
        # keys are the package's prefunded accounts, not derived from it.
        "preregistered_validator_keys_mnemonic": "sibling lend brave explain wait orbit mom alcohol disorder message grace sun",
        # Stake each validator locks in the L1 StakeManager at deploy, in ether.
        "validator_stake_amount_eth": 10000,  # in ether
        # Heimdall fee balance each validator funds at deploy, in ether.
        "validator_top_up_fee_amount_eth": 2000,  # in ether
        # "cl_environment": constants.CL_ENVIRONMENT.local,
        # How often the heimdall bridge checks whether a new span is due.
        "cl_span_poll_interval": "5s",
        # How often the heimdall bridge checks whether a checkpoint is due.
        "cl_checkpoint_poll_interval": "5s",
        # Age, in blocks, after which misbehaviour evidence expires (CometBFT
        # genesis). Lower it to prune more aggressively.
        "cl_max_age_num_blocks": 100000,
        # Target number of EL blocks per checkpoint, a string or an integer.
        "cl_avg_checkpoint_length": "8",
        # How long a proposed checkpoint waits in the heimdall buffer for its L1
        # acknowledgement before a new one may replace it (Go duration).
        "cl_checkpoint_buffer_time": "10s",
        # Seconds between EL blocks.
        "el_block_interval_seconds": 1,
        # Blocks per sprint: the producer rotates and the state syncs are
        # committed once per sprint.
        "el_sprint_duration": constants.EL_SPRINT_DURATION,
        # Blocks per span: the set of block producers is chosen once per span, so
        # it has to be at least a sprint.
        "el_span_duration": constants.EL_SPAN_DURATION,
        # Mirrors the amoy BP (200M). Mainnet BP is 120M. Sources:
        #   amoy BP:    pos-ops/roles/deploy-amoy-config/amoy/pos-amoy-london-bp-nvme-01/bor/config.toml#L83
        #   mainnet BP: pos-ops/roles/deploy-mainnet-config/mainnet/anonymous-91/bor/config.toml#L65
        "el_gas_limit": 200000000,
        # Polygon PoS hard fork configurations: the block where each fork
        # activates, 0 meaning from genesis. The rio block has to match the
        # rioHeight of the heimdall-v2 image. A fork needs a bor image that
        # supports it (see the reference for the minimum version).
        "jaipur_fork_block": constants.EL_HARD_FORK_BLOCKS.get("jaipur"),
        "delhi_fork_block": constants.EL_HARD_FORK_BLOCKS.get("delhi"),
        "indore_fork_block": constants.EL_HARD_FORK_BLOCKS.get("indore"),
        "ahmedabad_fork_block": constants.EL_HARD_FORK_BLOCKS.get("ahmedabad"),
        "bhilai_fork_block": constants.EL_HARD_FORK_BLOCKS.get("bhilai"),
        "rio_fork_block": constants.EL_HARD_FORK_BLOCKS.get("rio"),
        "madhugiri_fork_block": constants.EL_HARD_FORK_BLOCKS.get("madhugiri"),
        "madhugiri_pro_fork_block": constants.EL_HARD_FORK_BLOCKS.get("madhugiriPro"),
        "dandeli_fork_block": constants.EL_HARD_FORK_BLOCKS.get("dandeli"),
        "lisovo_fork_block": constants.EL_HARD_FORK_BLOCKS.get("lisovo"),
        "lisovo_pro_fork_block": constants.EL_HARD_FORK_BLOCKS.get("lisovoPro"),
        "giugliano_fork_block": constants.EL_HARD_FORK_BLOCKS.get("giugliano"),
        "chicago_fork_block": constants.EL_HARD_FORK_BLOCKS.get("chicago"),
        "valencia_fork_block": constants.EL_HARD_FORK_BLOCKS.get("valencia"),
        "austin_fork_block": constants.EL_HARD_FORK_BLOCKS.get("austin"),
        "hampi_fork_block": constants.EL_HARD_FORK_BLOCKS.get("hampi"),
        "uburu_fork_block": constants.EL_HARD_FORK_BLOCKS.get("uburu"),
        "salvador_fork_block": constants.EL_HARD_FORK_BLOCKS.get("salvador"),
    },
    "additional_services": [],
}

SEQUENCE_STORE_ARGS = {
    "image": constants.IMAGES.get("seqstore_image"),
    "redpanda_image": constants.IMAGES.get("seqstore_redpanda_image"),
    # Message brokers of the store. With more than one, the topic is replicated
    # on all of them.
    "redpanda_count": 1,
    # Gateways that stream the preconfirmations to the rpc nodes. With more than
    # one, an envoy load balancer sits in front of them.
    "gateway_count": 1,
    "envoy_image": constants.IMAGES.get("seqstore_envoy_image"),
}

STATUS_CHECKER_ARGS = {
    "image": constants.IMAGES.get("status_checker_image"),
}

OBSERVABILITY_ARGS = {
    # Deploy panoptichain alongside prometheus and grafana.
    "deploy_panoptichain": True,
}

ETHSTATS_ARGS = {
    "image": constants.IMAGES.get("ethstats_image"),
    # Secret the nodes use to authenticate when they report to ethstats.
    "ws_secret": constants.ETHSTATS_WS_SECRET,
}

NGINX_ARGS = {
    "image": constants.IMAGES.get("nginx_image"),
}

POS_GATEWAY_ARGS = {
    "image": constants.IMAGES.get("pos_gateway_image"),
}


def input_parser(plan, input_args):
    plan.print("Checking the input args")
    # Reject every unknown key and wrong type before anything deploys.
    sanity_check.check_input(input_args)
    plan.print("Parsing the dev input args")
    dev_input_args = input_args.get("dev", {})
    dev_args = _parse_dev_args(plan, dev_input_args)
    l1_backend = dev_args.get("l1_backend")
    plan.print("Dev input args parsed: {}".format(str(dev_args)))

    plan.print("Parsing the L1 input args")
    l1_args = {}
    if l1_backend == constants.L1_BACKEND.ethereum_package:
        ethereum_input_args = input_args.get("ethereum_package", {})
        l1_args = _parse_ethereum_args(plan, ethereum_input_args)
    elif l1_backend == constants.L1_BACKEND.anvil:
        anvil_input_args = input_args.get("anvil", {})
        l1_args = _parse_anvil_args(plan, anvil_input_args)
    else:
        fail('Unsupported L1 backend: "{}".'.format(l1_backend))
    plan.print("L1 input anvil args parsed: {}".format(str(l1_args)))

    plan.print("Parsing the L2 input args")
    polygon_pos_input_args = input_args.get("polygon_pos_package", {})
    polygon_pos_args = _parse_polygon_pos_args(plan, polygon_pos_input_args)
    plan.print("L2 input args parsed: {}".format(str(polygon_pos_args)))

    return (l1_args, polygon_pos_args, dev_args)


def _parse_anvil_args(plan, anvil_args):
    anvil_args = dict(anvil_args) if anvil_args else {}

    # Set default params if not provided.
    for k, v in ANVIL_ARGS.items():
        anvil_args.setdefault(k, v)

    # The network id is a chain id: keep it a string, as the default is and as
    # the code that compares it expects, whatever the user typed.
    anvil_args["network_id"] = str(anvil_args["network_id"])

    # Sort the dict and return the result.
    return _sort_dict_by_values(anvil_args)


def _parse_ethereum_args(plan, ethereum_args):
    # Create a mutable copy of ethereum_args.
    ethereum_args = dict(ethereum_args) if ethereum_args else {}

    # Set default top-level params if not provided.
    for k, v in ETHEREUM_PACKAGE_ARGS.items():
        if k != "network_params":
            ethereum_args.setdefault(k, v)

    # Set default network_params if not provided.
    network_params = ethereum_args.get("network_params", {})
    for k, v in ETHEREUM_PACKAGE_ARGS.get("network_params", {}).items():
        network_params.setdefault(k, v)
    ethereum_args["network_params"] = network_params

    # Validate global_log_format.
    log_format = ethereum_args.get("global_log_format")
    if log_format not in sanity_check.VALID_LOG_FORMATS:
        fail(
            'Invalid "global_log_format": "{}". Allowed values: {}.'.format(
                log_format, sanity_check.VALID_LOG_FORMATS
            )
        )

    # Sort the dict and return the result.
    return _sort_dict_by_values(ethereum_args)


def _parse_polygon_pos_args(plan, polygon_pos_args):
    polygon_pos_args = dict(polygon_pos_args) if polygon_pos_args else {}

    # Parse the polygon pos input args and set defaults if needed.
    result = {}

    log_level = polygon_pos_args.get("log_level", constants.LOG_LEVEL.info)
    log_format = polygon_pos_args.get("log_format", constants.LOG_FORMAT.text)
    result["log_level"] = log_level
    result["log_format"] = log_format

    participants = polygon_pos_args.get("participants", [])
    result["participants"] = _parse_participants(participants, log_level, log_format)

    setup_images = polygon_pos_args.get("setup_images", {})
    result["setup_images"] = _parse_setup_images(setup_images)

    network_params = polygon_pos_args.get("network_params", {})
    result["network_params"] = _parse_network_params(network_params)

    additional_services = polygon_pos_args.get("additional_services", [])
    result["additional_services"] = _parse_additional_services(additional_services)

    is_status_checker_deployed = (
        constants.ADDITIONAL_SERVICES.status_checker in result["additional_services"]
    )
    status_checker_params = polygon_pos_args.get("status_checker_params", {})
    result["status_checker_params"] = _parse_status_checker_params(
        is_status_checker_deployed, status_checker_params
    )

    is_ethstats_deployed = (
        constants.ADDITIONAL_SERVICES.ethstats in result["additional_services"]
    )
    ethstats_params = polygon_pos_args.get("ethstats_params", {})
    result["ethstats_params"] = _parse_ethstats_params(
        is_ethstats_deployed, ethstats_params
    )

    is_observability_deployed = (
        constants.ADDITIONAL_SERVICES.observability in result["additional_services"]
    )
    observability_params = polygon_pos_args.get("observability_params", {})
    result["observability_params"] = _parse_observability_params(
        is_observability_deployed, observability_params
    )

    is_nginx_deployed = (
        constants.ADDITIONAL_SERVICES.nginx in result["additional_services"]
    )
    nginx_params = polygon_pos_args.get("nginx_params", {})
    result["nginx_params"] = _parse_nginx_params(is_nginx_deployed, nginx_params)

    is_pos_gateway_deployed = (
        constants.ADDITIONAL_SERVICES.pos_gateway in result["additional_services"]
    )
    pos_gateway_params = polygon_pos_args.get("pos_gateway_params", {})
    result["pos_gateway_params"] = _parse_pos_gateway_params(
        is_pos_gateway_deployed, pos_gateway_params
    )

    # The sequence store is deployed iff any participant opts into it.
    is_sequence_store_deployed = any(
        [p.get("el_bor_use_sequence_store") for p in result["participants"]]
    )
    sequence_store_params = polygon_pos_args.get("sequence_store_params", {})
    result["sequence_store_params"] = _parse_sequence_store_params(
        is_sequence_store_deployed, sequence_store_params
    )

    # Sanity check and return the result.
    sanity_check.sanity_check_polygon_args(plan, result)
    return _sort_dict_by_values(result)


def _parse_dev_args(plan, dev_args):
    # Create a mutable copy of dev_args.
    if dev_args:
        dev_args = dict(dev_args)
    else:
        # Set default dev args if not provided.
        dev_args = dict(DEV_ARGS)

    # Set default params if not provided.
    for k, v in DEV_ARGS.items():
        dev_args.setdefault(k, v)

    # Sanity check and return the result.
    sanity_check.sanity_check_dev_args(plan, dev_args)
    return _sort_dict_by_values(dev_args)


def _parse_participants(participants, log_level, log_format):
    participants_with_defaults = []

    # Set default participant if not provided.
    if len(participants) == 0:
        participants = POLYGON_POS_PACKAGE_ARGS.get("participants", [])

    for p in participants:
        # Create a mutable copy of participant.
        p = dict(p)

        # Set default CL image based on `cl_type` if provided
        cl_type = p.get("cl_type", "")
        cl_image = p.get("cl_image", "")
        if cl_type and not cl_image:
            if cl_type == constants.CL_TYPE.heimdall_v2:
                p["cl_image"] = constants.IMAGES.get("l2_cl_heimdall_v2_image")
            else:
                fail("Invalid CL client type: '{}'.".format(cl_type))

        # Set default EL image based on `el_type` if provided.
        el_type = p.get("el_type", "")
        el_image = p.get("el_image", "")
        if el_type and not el_image:
            if el_type == constants.EL_TYPE.bor:
                p["el_image"] = constants.IMAGES.get("l2_el_bor_image")
            else:
                fail("Invalid EL client type: '{}'.".format(el_type))

        # Set log levels to global log level if not provided.
        cl_log_level = p.get("cl_log_level", "")
        el_log_level = p.get("el_log_level", "")
        if log_level:
            if not cl_log_level:
                p["cl_log_level"] = log_level
            if not el_log_level:
                p["el_log_level"] = log_level

        cl_log_format = p.get("cl_log_format", "")
        el_log_format = p.get("el_log_format", "")
        if log_format:
            if not cl_log_format:
                p["cl_log_format"] = log_format
            if not el_log_format:
                p["el_log_format"] = log_format

        # Fill in any missing fields with default values.
        for k, v in POLYGON_POS_PARTICIPANT.items():
            p.setdefault(k, v)

        # Fill in any missing fields with default values for bor participants.
        # Re-read el_type from p so the defaulted value (set just above) is also honoured.
        if p.get("el_type") == constants.EL_TYPE.bor:
            # A stateless node has no state to produce witnesses from.
            if "el_bor_produce_witness" not in p:
                p["el_bor_produce_witness"] = not p.get("el_bor_sync_with_witness")
            for k, v in POLYGON_POS_EL_BOR_PARTICIPANT.items():
                p.setdefault(k, v)

        # Assign the modified dictionary back to the list.
        participants_with_defaults.append(p)

    # Sort each participant dictionary and return the result
    return [_sort_dict_by_values(p) for p in participants_with_defaults]


def _parse_setup_images(setup_images):
    # Create a mutable copy of setup_images.
    if setup_images:
        # Create a mutable copy of setup_images.
        setup_images = dict(setup_images)
    else:
        # Set default matic contracts params if not provided.
        setup_images = dict(POLYGON_POS_PACKAGE_ARGS.get("setup_images", {}))

    for k, v in POLYGON_POS_PACKAGE_ARGS.get("setup_images", {}).items():
        setup_images.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(setup_images)


def _parse_network_params(network_params):
    if network_params:
        # Create a mutable copy of network_params.
        network_params = dict(network_params)
    else:
        # Set default network params if not provided.
        network_params = dict(POLYGON_POS_PACKAGE_ARGS.get("network_params", {}))

    for k, v in POLYGON_POS_PACKAGE_ARGS.get("network_params", {}).items():
        network_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(network_params)


def _parse_additional_services(additional_services):
    # Set default additional services if not provided.
    if len(additional_services) == 0:
        additional_services = POLYGON_POS_PACKAGE_ARGS.get("additional_services", [])
    return additional_services


def _parse_sequence_store_params(is_sequence_store_deployed, sequence_store_params):
    # Store params without a participant opting in would be silently dead
    # config, most likely a mistake.
    if not is_sequence_store_deployed:
        if sequence_store_params:
            fail(
                "`sequence_store_params` requires at least one participant with `el_bor_use_sequence_store: true`."
            )
        return {}

    # Create a mutable copy of sequence_store_params.
    if sequence_store_params:
        sequence_store_params = dict(sequence_store_params)
    else:
        sequence_store_params = {}

    for k, v in SEQUENCE_STORE_ARGS.items():
        sequence_store_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(sequence_store_params)


def _parse_status_checker_params(is_status_checker_deployed, status_checker_params):
    # If the status checker is not deployed, return an empty dict.
    if not is_status_checker_deployed:
        return {}

    # Create a mutable copy of status_checker_params.
    if status_checker_params:
        status_checker_params = dict(status_checker_params)
    else:
        # Set default status checker params if not provided.
        status_checker_params = dict(
            POLYGON_POS_PACKAGE_ARGS.get("status_checker_params", {})
        )

    for k, v in STATUS_CHECKER_ARGS.items():
        status_checker_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(status_checker_params)


def _parse_ethstats_params(is_ethstats_deployed, ethstats_params):
    # If the status checker is not deployed, return an empty dict.
    if not is_ethstats_deployed:
        return {}

    # Create a mutable copy of ethstats_params.
    if ethstats_params:
        ethstats_params = dict(ethstats_params)
    else:
        # Set default status checker params if not provided.
        ethstats_params = dict(POLYGON_POS_PACKAGE_ARGS.get("ethstats_params", {}))

    for k, v in ETHSTATS_ARGS.items():
        ethstats_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(ethstats_params)


def _parse_nginx_params(is_nginx_deployed, nginx_params):
    # If nginx is not deployed, return an empty dict.
    if not is_nginx_deployed:
        return {}

    # Create a mutable copy of nginx_params.
    nginx_params = dict(nginx_params) if nginx_params else {}

    for k, v in NGINX_ARGS.items():
        nginx_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(nginx_params)


def _parse_pos_gateway_params(is_pos_gateway_deployed, pos_gateway_params):
    if not is_pos_gateway_deployed:
        return {}

    pos_gateway_params = dict(pos_gateway_params) if pos_gateway_params else {}

    for k, v in POS_GATEWAY_ARGS.items():
        pos_gateway_params.setdefault(k, v)

    return _sort_dict_by_values(pos_gateway_params)


def _parse_observability_params(is_observability_deployed, observability_params):
    # If the observability stack is not deployed, return an empty dict.
    if not is_observability_deployed:
        return {}

    # Create a mutable copy of observability_params.
    observability_params = dict(observability_params) if observability_params else {}

    for k, v in OBSERVABILITY_ARGS.items():
        observability_params.setdefault(k, v)

    # Sort the dict and return the result.
    return _sort_dict_by_values(observability_params)


def _sort_dict_by_values(d):
    sorted_items = sorted(d.items(), key=lambda x: x[0])
    return {k: v for k, v in sorted_items}
