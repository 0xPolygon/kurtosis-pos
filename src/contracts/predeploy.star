constants = import_module("../config/constants.star")
hex = import_module("../hex/hex.star")
input_parser = import_module("../config/input_parser.star")

# The inputs the deployer image bakes the L1 state with. The image build copies this
# file, so changing it requires a new image tag (scripts/setup-images/images.py check).
INPUTS_FILE = "../../static_files/contracts/l1/predeploy/inputs.json"


def load_inputs():
    return json.decode(read_file(src=INPUTS_FILE))


def select(inputs, l1_args, polygon_pos_args, dev_args, validator_accounts):
    """Pick the baked L1 state matching the config, if any.

    Returns a struct with validator_count, the baked count to use or None for the
    live path, and reason, why the live path is taken.
    """
    if not dev_args.get("predeploy_l1_contracts"):
        return _live("dev.predeploy_l1_contracts is false")
    if not dev_args.get("should_deploy_l1"):
        return _live("the L1 is external")
    if dev_args.get("l1_backend") != constants.L1_BACKEND.ethereum_package:
        return _live("the L1 backend is {}".format(dev_args.get("l1_backend")))

    l1_network_params = l1_args.get("network_params", {})
    if str(l1_network_params.get("network_id")) != inputs["l1_chain_id"]:
        return _live("the L1 chain ID is not the default one")
    if l1_network_params.get("additional_preloaded_contracts", "") not in ["", {}]:
        return _live(
            "ethereum_package.network_params.additional_preloaded_contracts is set"
        )

    setup_images = polygon_pos_args.get("setup_images")
    if setup_images.get("contract_deployer") != constants.IMAGES.get(
        "pos_contract_deployer_image"
    ):
        return _live("the contract deployer image is not the default one")

    network_params = polygon_pos_args.get("network_params")
    if hex.normalize(network_params.get("admin_private_key")) != hex.normalize(
        inputs["admin_private_key"]
    ):
        return _live("the admin key is not the default one")
    for param in ["validator_stake_amount_eth", "validator_top_up_fee_amount_eth"]:
        if network_params.get(param) != inputs[param]:
            return _live("{} is not the default one".format(param))

    count = len(validator_accounts)
    if count not in inputs["validator_counts"]:
        return _live(
            "{} validators, the baked counts are {}".format(
                count, inputs["validator_counts"]
            )
        )
    for i, account in enumerate(validator_accounts):
        if account.eth_tendermint.address != inputs["validators"][i]["address"]:
            return _live(
                "the validators are not the first {} default accounts in participant order".format(
                    count
                )
            )
    return struct(validator_count=count, reason="")


def _live(reason):
    return struct(validator_count=None, reason=reason)


def extract(plan, contract_deployer_image, validator_count):
    """Store the baked L1 state for a count and serve its alloc to the L1 genesis.

    Returns the alloc URL to pass as additional_preloaded_contracts, and the
    contractAddresses.json and validators.js artifacts the live scripts would write.
    """
    directory = "{}/{}".format(constants.PREDEPLOY_DIR, validator_count)
    result = plan.run_sh(
        name="l1-predeploy-extract",
        description="Extracting the L1 state baked for {} validators".format(
            validator_count
        ),
        image=contract_deployer_image,
        run="ls {}".format(directory),
        store=[
            StoreSpec(src="{}/alloc.json".format(directory), name="l1-predeploy-alloc"),
            StoreSpec(
                src="{}/contractAddresses.json".format(directory),
                name="plasma-bridge-l1-addresses",
            ),
            StoreSpec(
                src="{}/validators.js".format(directory),
                name="l2-validators-config",
            ),
        ],
    )
    # The genesis generator only takes the alloc as a plan-time string or a URL it
    # fetches: a run-time value is inserted unescaped into its JSON template.
    plan.add_service(
        name=ALLOC_SERVER_NAME,
        config=ServiceConfig(
            image=constants.IMAGES.get("nginx_image"),
            ports={
                "http": PortSpec(number=80, application_protocol="http"),
            },
            files={"/usr/share/nginx/html": result.files_artifacts[0]},
        ),
    )
    return struct(
        alloc_url="http://{}:80/alloc.json".format(ALLOC_SERVER_NAME),
        alloc_artifact=result.files_artifacts[0],
        contract_addresses_artifact=result.files_artifacts[1],
        validator_config_artifact=result.files_artifacts[2],
    )


def remove_alloc_server(plan):
    plan.remove_service(name=ALLOC_SERVER_NAME)


def verify(plan, contract_deployer_image, l1_rpc_url, admin_address, predeployed):
    """Fail the run if the L1 genesis does not hold the baked state."""
    plan.run_sh(
        name="l1-predeploy-verify",
        description="Checking that the L1 genesis holds the baked contracts",
        image=contract_deployer_image,
        env_vars={
            "L1_RPC_URL": l1_rpc_url,
            "ADMIN_ADDRESS": admin_address,
        },
        files={
            "/opt/verify/alloc": predeployed.alloc_artifact,
            "/opt/verify/addresses": predeployed.contract_addresses_artifact,
        },
        run=VERIFY_SCRIPT.strip(),
    )


ALLOC_SERVER_NAME = "l1-predeploy-alloc-server"

# run_sh runs /bin/sh, so this is POSIX shell.
VERIFY_SCRIPT = """set -eu
admin=$(echo "${ADMIN_ADDRESS}" | tr '[:upper:]' '[:lower:]')
expected=$(cast to-dec "$(jq -re --arg a "${admin}" '.[$a].nonce' /opt/verify/alloc/alloc.json)")
actual=$(cast nonce --rpc-url "${L1_RPC_URL}" "${admin}")
if [ "${expected}" != "${actual}" ]; then
  echo "The admin nonce on L1 is ${actual}, the baked state expects ${expected}."
  exit 1
fi
for address in $(jq -r '[.. | strings | select(test("^0x[0-9a-fA-F]{40}$"))] | unique | .[]' /opt/verify/addresses/contractAddresses.json); do
  if [ "$(cast code --rpc-url "${L1_RPC_URL}" "${address}")" = "0x" ]; then
    echo "No code at ${address} on L1."
    exit 1
  fi
done
"""
