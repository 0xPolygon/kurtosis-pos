math = import_module("../math/math.star")

L1_BACKEND = struct(
    anvil="anvil",  # lightweight devnet
    ethereum_package="ethereum-package",  # complete devnet with multi-client support
)

PARTICIPANT_KIND = struct(
    validator="validator",
    rpc="rpc",
)

EL_TYPE = struct(
    bor="bor",
)

CL_TYPE = struct(
    heimdall_v2="heimdall-v2",
)

CL_ENVIRONMENT = struct(
    mainnet="mainnet",
    mumbai="mumbai",
    local="local",
)

LOG_LEVEL = struct(
    error="error",
    warn="warn",
    info="info",
    debug="debug",
    trace="trace",
)

LOG_FORMAT = struct(
    text="text",
    json="json",
)

ADDITIONAL_SERVICES = struct(
    blockscout="blockscout",
    bridge_spammer="bridge_spammer",
    nginx="nginx",
    observability="observability",
    pos_gateway="pos_gateway",
    tx_spammer="tx_spammer",
    status_checker="status_checker",
    ethstats_server="ethstats_server",
)

IMAGES = {
    # layer 1
    "l1_el_image": "ethereum/client-go:v1.17.11",
    "l1_cl_image": "sigp/lighthouse:v8.3.3",
    "l1_anvil_image": "ghcr.io/foundry-rs/foundry:v1.10.1",
    # layer 2
    "l2_cl_heimdall_v2_image": "ghcr.io/0xpolygon/heimdall-v2:v0.14.4",
    "l2_el_bor_image": "ghcr.io/0xpolygon/bor:v2.13.0",
    "l2_cl_queue_image": "rabbitmq:4.4.1",
    # utilities
    "pos_contract_deployer_image": "ghcr.io/0xpolygon/pos-contract-deployer:0.0.8",
    "pos_el_genesis_builder_image": "ghcr.io/0xpolygon/pos-el-genesis-builder:5c006e2-r1",
    "pos_validator_config_generator_image": "ghcr.io/0xpolygon/pos-validator-config-generator:0.14.4-r1",
    "toolbox_image": "europe-west2-docker.pkg.dev/prj-polygonlabs-devtools-dev/public/toolbox:0.0.14",
    # additional services
    "nginx_image": "nginx:1.31.11-alpine",
    "pos_gateway_image": "europe-west3-docker.pkg.dev/prj-polygonlabs-shared-prod/pos-gateway/pos-gateway:v0.2.0",
    "status_checker_image": "ghcr.io/0xpolygon/status-checker:v0.2.10",
    # observability
    "prometheus_image": "ghcr.io/prometheus/prometheus:v3.17.0",
    "grafana_image": "grafana/grafana:13.4.0",
    "panoptichain_image": "ghcr.io/0xpolygon/panoptichain:v8.3.2",
    "ethstats_server_image": "europe-west2-docker.pkg.dev/prj-polygonlabs-devtools-dev/public/ethstats-server:9da2124",
    # sequence store (preconfirmation experiment)
    # Internal package for preconfirmations
    "seqstore_image": "ghcr.io/0xpolygon/sequence-store:v0.1.0",
    "seqstore_redpanda_image": "redpandadata/redpanda:v26.2.2",
    "seqstore_envoy_image": "envoyproxy/envoy:v1.40.2",
}

# Sequence-store service names and gRPC port, shared between the store
# launcher and the bor config template (the [sequencer] endpoints).
SEQSTORE_INGRESS_SERVICE_NAME = "seqstore-ingress"
SEQSTORE_GATEWAY_SERVICE_NAME = "seqstore-gateway"
SEQSTORE_GRPC_PORT_NUMBER = 9550

L1_CHAIN_ID = "3151908"  # 0x301824
# L1 hardfork: anvil runs it and forge simulates L1 scripts with it. Keep in sync with the last L1 fork.
L1_HARDFORK = "amsterdam"
# Anvil block gas limit. Anvil's --load-state replaces the block env, so an empty "block" in the
# genesis gives u64::MAX and gas estimation then fails ("greater than the block gas limit").
L1_ANVIL_BLOCK_GAS_LIMIT = 100000000

# Do NOT change EL_CHAIN_ID / CL_CHAIN_ID — both are baked into pre-built
# artifacts at image-build time:
#   - `pos-el-genesis-builder`: ChainIdMixin.sol (borChainId) + BorValidatorSet.sol
#     (borChainId + heimdallChainId) are rendered from templates and compiled;
#     the resulting bytecode is embedded into the L2 genesis alloc.
#   - `pos-contract-deployer`: ChainIdMixin.sol + TransferWithSigUtils.sol
#     (borChainId) are rendered and compiled into the L1 pos-contracts bytecode.
# Changing these values here would leave the package pointing at contracts
# compiled for a different chain and break every deposit/withdraw. To use
# different chain ids, rebuild both images with matching build args and bump
# the values below.
EL_CHAIN_ID = "4927"
CL_CHAIN_ID = "heimdall-" + EL_CHAIN_ID  # follows "heimdall-<el_chain_id>"
EL_SPRINT_DURATION = 16
EL_SPAN_DURATION = EL_SPRINT_DURATION * 8

ADMIN_BALANCE_ETH = math.pow(10, 18)
VALIDATORS_BALANCE_ETH = math.pow(10, 4)

CL_CLIENT_CONFIG_PATH = "/etc/cl"
EL_CLIENT_CONFIG_PATH = "/etc/el"

RABBITMQ_USERNAME = "guest"
RABBITMQ_PASSWORD = "guest"

CL_MIN_RETAIN_BLOCKS = 0
CL_COMPACT_ENABLED = False
CL_COMPACTION_INTERVAL = 1000
CL_STORAGE_PRUNING_INTERVAL = "10m0s"
CL_INDEXER_PRUNING_ENABLED = False

ETHSTATS_SERVER_PORT_NUMBER = 3000
ETHSTATS_SERVER_WS_SECRET = "sharedsecret"

# EL_HARD_FORK_BLOCKS = {
#     "jaipur": 0,
#     "delhi": 0,
#     "indore": 0,
#     "agra": 0,
#     "napoli": 0,
#     "ahmedabad": 0,
#     "bhilai": 0,
#     # rio must be enabled at block 128 because it's hardcoded in heimdall-v2 codebase
#     # https://github.com/0xPolygon/heimdall-v2/blob/4ff4059d7d83bcadc81e88d513f178ca3ba15fd8/helper/config.go#L488
#     "rio": 128,
#     # hardforks happening after rio should also be enabled at block 128 or later
#     "madhugiri": 128,
#     "madhugiriPro": 128,
#     "dandeli": 128,
#     "lisovo": 128,
#     "lisovoPro": 128,
#     "giugliano": 128,
# }

EL_HARD_FORK_BLOCKS = {
    "jaipur": 0,
    "delhi": 0,
    "indore": 0,
    "ahmedabad": 0,
    "bhilai": 0,
    # rio must match heimdall-v2's local rioHeight (helper/config.go): 0 from v0.14.2
    # (the default image), 128 up to v0.14.0 and with the purley cl-forks patch variant.
    # pos-e2e re-pins it per run (patch-constants-star.sh).
    "rio": 0,
    # Later EL forks keep the 64-block staggered ladder so fork-transition
    # tests get a real activation window per fork (heimdall hardcodes only
    # rio among the EL-coupled heights).  pos-e2e re-pins these per run via
    # patch-constants-star.sh, capped at the minimum bor version in the mix.
    "madhugiri": 256,
    "madhugiriPro": 320,
    "dandeli": 384,
    "lisovo": 448,
    "lisovoPro": 512,
    "giugliano": 576,
    "chicago": 704,  # Simulate activation after Phuket HF on Heimdall.
    # Newest bor EL fork; after Chicago, and after every CL fork (heimdall-v2
    # local runs them all from height 1) so every fork is active by activation.
    # Requires bor >= 2.9.0 (older public bor images ignore the unknown
    # valenciaBlock genesis field).
    "valencia": 896,
    # Austin (bor >= 2.10.0) is DISABLED BY DEFAULT and deliberately kept OFF
    # the 64-block ladder. It changes the header extra-data wire shape —
    # post-Austin blocks drop the TxDependency field — so any bor < 2.10.0
    # hard-rejects every post-Austin header and halts at the boundary. A
    # mixed-version devnet therefore cannot cross it, and no shared topology
    # may schedule it. Callers that want Austin set `austin_fork_block`
    # explicitly in network_params on a single-version bor >= 2.10.0 topology
    # (see pos-e2e scenarios/pos/austin-statesync-gas/params.yml, which pins
    # 320). 999999999 is the same "never" sentinel patch-constants-star.sh
    # writes for version-gated forks.
    "austin": 999999999,
    # Newest bor EL forks. Kept off the ladder like austin: a mixed-version devnet
    # with a bor that does not know the fork must not schedule it.
    "hampi": 999999999,
    "uburu": 999999999,
    "salvador": 999999999,
}

# CL (heimdall-v2) hardfork heights are NOT configured here. The heimdall-v2
# binary hardcodes its local-devnet fork heights in helper/config.go and reads
# nothing from this package for them, so a dict here could only ever be
# documentation. The staggered devnet CL schedule that crosses those forks
# mid-chain in production order is owned by pos-e2e (its patched heimdall-v2
# image and scripts/pos-e2e/patch-constants-star.sh), which is also where it
# is drift-guarded.
