constants = import_module("../../config/constants.star")
shared = import_module("../shared.star")

# The folder where the bor template config is stored in the repository.
BOR_TEMPLATE_CONFIG_FILE_PATH = "../../../static_files/el/bor/config.toml"

# The folder where bor configs are stored inside the service.
BOR_CONFIG_FOLDER_PATH = "/etc/bor"
# The folder where bor app stores data inside the service.
BOR_APP_DATA_FOLDER_PATH = "/var/lib/bor"


def launch(
    plan,
    el_node_name,
    id,
    participant,
    network_params,
    el_genesis_artifact,
    el_keys_artifact,
    cl_api_urls,
    cl_ws_rpc_urls,
    el_account,
    el_static_nodes,
    el_private_tx_bp_rpc_urls,
    container_proc_manager_artifact,
    ethstats_params,
):
    ethstats_secret = ""
    if ethstats_params:
        ethstats_secret = ethstats_params.get("ws_secret")

    # Bor supports comma-separated Heimdall endpoints natively via
    # eth/ethconfig/config.go::parseURLs — the [heimdall].url field
    # accepts the list and MultiHeimdallClient cascades on failure.
    # When a single URL is passed (the common case), this produces the
    # same string as the pre-multi-Heimdall code path.
    bp_rpc_endpoints = resolve_bp_rpc_endpoints(
        el_node_name, participant, el_private_tx_bp_rpc_urls
    )
    cl_api_url = ",".join(cl_api_urls) if cl_api_urls else ""
    cl_ws_rpc_url = ",".join(cl_ws_rpc_urls) if cl_ws_rpc_urls else ""

    bor_node_config_artifact = plan.render_templates(
        name="{}-config".format(el_node_name),
        config={
            "config.toml": struct(
                template=read_file(BOR_TEMPLATE_CONFIG_FILE_PATH),
                data={
                    # node params
                    "node_name": el_node_name,
                    "config_folder_path": BOR_CONFIG_FOLDER_PATH,
                    "data_folder_path": BOR_APP_DATA_FOLDER_PATH,
                    "kind": participant.get("kind"),
                    "address": el_account.eth_tendermint.address,
                    "cl_api_url": cl_api_url,
                    "cl_ws_rpc_url": cl_ws_rpc_url,
                    "log_level_to_int": log_level_to_int(
                        participant.get("el_log_level")
                    ),
                    "json_log_enabled": participant.get("el_log_format")
                    == constants.LOG_FORMAT.json,
                    "extradata": "bor-{}".format(id),
                    "produce_witness": participant.get("el_bor_produce_witness"),
                    "sync_with_witness": participant.get("el_bor_sync_with_witness"),
                    "stateless_parallel_import": participant.get(
                        "el_bor_stateless_parallel_import"
                    ),
                    "archive_mode": participant.get("el_bor_archive_mode"),
                    "enable_import_src": participant.get("el_bor_enable_import_src"),
                    "accept_private_tx": participant.get("el_bor_accept_private_tx"),
                    "enable_private_tx_relay": participant.get(
                        "el_bor_enable_private_tx_relay"
                    ),
                    "enable_preconfs": participant.get("el_bor_enable_preconfs"),
                    "disable_pending_block": participant.get(
                        "el_bor_disable_pending_block"
                    ),
                    "bp_rpc_endpoints": str(bp_rpc_endpoints),
                    # network params
                    "static_nodes": str(el_static_nodes),
                    "el_gas_limit": network_params.get("el_gas_limit"),
                    "el_block_interval_seconds": network_params.get(
                        "el_block_interval_seconds"
                    ),
                    "use_sequence_store": participant.get("el_bor_use_sequence_store"),
                    "sequence_store_publisher_endpoint": "{}:{}".format(
                        constants.SEQSTORE_INGRESS_SERVICE_NAME,
                        constants.SEQSTORE_GRPC_PORT_NUMBER,
                    ),
                    "sequence_store_consumer_endpoint": "{}:{}".format(
                        constants.SEQSTORE_GATEWAY_SERVICE_NAME,
                        constants.SEQSTORE_GRPC_PORT_NUMBER,
                    ),
                    "ethstats_secret": ethstats_secret,
                    # ports
                    "rpc_port_number": shared.RPC_PORT_NUMBER,
                    "ws_port_number": shared.WS_PORT_NUMBER,
                    "discovery_port_number": shared.DISCOVERY_PORT_NUMBER,
                    "metrics_port_number": shared.METRICS_PORT_NUMBER,
                    "pprof_port_number": shared.PPROF_PORT_NUMBER,
                    "grpc_port_number": shared.GRPC_PORT_NUMBER,
                    "ethstats_port_number": constants.ETHSTATS_PORT_NUMBER,
                },
            ),
        },
    )

    bor_cmds = [
        # Copy genesis file.
        "cp /opt/data/genesis/genesis.json {}/genesis.json".format(
            BOR_CONFIG_FOLDER_PATH
        ),
        # Copy keys.
        "cp /opt/data/keys/password.txt {}".format(BOR_CONFIG_FOLDER_PATH),
        "mkdir -p {}".format(BOR_APP_DATA_FOLDER_PATH),
        "cp /opt/data/keys/nodekey {}/nodekey".format(BOR_APP_DATA_FOLDER_PATH),
        "cp -r /opt/data/keys/keystore {}".format(BOR_APP_DATA_FOLDER_PATH),
        # Start bor using the container proc manager script.
        "/usr/local/share/container-proc-manager.sh bor server --config {}/config.toml".format(
            BOR_CONFIG_FOLDER_PATH
        ),
    ]

    return plan.add_service(
        name=el_node_name,
        config=ServiceConfig(
            image=participant.get("el_image"),
            # All port checks are disabled, see the comment above.
            ports={
                shared.RPC_PORT_ID: PortSpec(
                    number=shared.RPC_PORT_NUMBER,
                    application_protocol="http",
                ),
                shared.WS_PORT_ID: PortSpec(
                    number=shared.WS_PORT_NUMBER,
                    application_protocol="ws",
                ),
                shared.DISCOVERY_PORT_ID: PortSpec(
                    number=shared.DISCOVERY_PORT_NUMBER,
                    application_protocol="http",
                ),
                shared.METRICS_PORT_ID: PortSpec(
                    number=shared.METRICS_PORT_NUMBER,
                    application_protocol="http",
                ),
                shared.PPROF_PORT_ID: PortSpec(
                    number=shared.PPROF_PORT_NUMBER,
                    application_protocol="http",
                ),
                shared.GRPC_PORT_ID: PortSpec(
                    number=shared.GRPC_PORT_NUMBER,
                    application_protocol="grpc",
                ),
            },
            files={
                # app data
                BOR_APP_DATA_FOLDER_PATH: Directory(
                    persistent_key="{}-data".format(el_node_name)
                ),
                # config
                BOR_CONFIG_FOLDER_PATH: bor_node_config_artifact,
                "/opt/data/genesis": el_genesis_artifact,
                "/opt/data/keys": el_keys_artifact,
                # utils scripts
                "/usr/local/share": container_proc_manager_artifact,
            },
            entrypoint=["sh", "-c"],
            cmd=[" && ".join(bor_cmds)],
            max_cpu=shared.MAX_CPU,
            max_memory=shared.MAX_MEM,
        ),
    )


# The block producers a relayer forwards private transactions to: the
# participant's override, otherwise the other participants that accept them (a
# relayer that accepts private transactions does not forward to itself).
def resolve_bp_rpc_endpoints(el_node_name, participant, el_private_tx_bp_rpc_urls):
    if not participant.get("el_bor_enable_private_tx_relay"):
        return []
    endpoints = list(participant.get("el_bor_private_tx_bp_endpoints") or [])
    if len(endpoints) == 0:
        own_url = "http://{}:{}".format(el_node_name, shared.RPC_PORT_NUMBER)
        endpoints = [u for u in el_private_tx_bp_rpc_urls if u != own_url]
    if len(endpoints) == 0:
        fail(
            "Participant '{}' has el_bor_enable_private_tx_relay enabled but no other participant has el_bor_accept_private_tx enabled and no el_bor_private_tx_bp_endpoints override was provided.".format(
                el_node_name
            )
        )
    return endpoints


# Bor log level must be specified using an integer instead of a string.
# https://github.com/0xPolygon/bor/blob/ceb62bb9d3b91b57579f674f5823f7becbd01df8/internal/cli/server/server.go#L86
def log_level_to_int(log_level):
    map_log_level_to_int = {
        "trace": 5,
        "debug": 4,
        "info": 3,
        "warn": 2,
        "error": 1,
        "crit": 0,
    }
    if log_level not in map_log_level_to_int:
        fail("Invalid log level: " + log_level)
    return map_log_level_to_int.get(log_level)
