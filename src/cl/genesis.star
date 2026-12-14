constants = import_module("../config/constants.star")
contract_util = import_module("../contracts/util.star")
heimdall_v2_genesis = import_module("./heimdall_v2/genesis.star")


CL_GENESIS_BUILDER_SCRIPT_FILE_PATH = "../../static_files/cl/genesis/builder.sh"
HEIMDALL_V2_GENESIS_TEMPLATE_FILE_PATH = (
    "../../static_files/cl/heimdall_v2/genesis.json"
)


def generate(
    plan,
    polygon_pos_args,
    participants,
    validator_accounts,
    contract_addresses_artifact,
):
    network_params = polygon_pos_args.get("network_params")
    validators_number = len(validator_accounts)

    # Generate the data for the CL genesis.
    cl_genesis_data = {}
    validator_data = heimdall_v2_genesis.get_validator_data(validator_accounts)
    proposer = []
    if validators_number > 0:
        proposer = validator_data.validator_set[0]

    # Producers are validators without `el_bor_sync_with_witness` (stateless
    # nodes can't execute and seal blocks). Filter the full validator set down
    # to the producing subset and use it for span 0's `selected_producers`.
    # With Rio at genesis (heimdall-v2 >= v0.14.2), span 0 gets only the first
    # one: post-Rio spans have a single producer, so more would all seal from
    # genesis and fork. Later spans rotate across all of them.
    producer_vote_ids = heimdall_v2_genesis.get_producer_vote_val_ids(participants)
    producer_id_set = {v: True for v in producer_vote_ids.split(",") if v}
    producing_validators = [
        v for v in validator_data.validator_set if v["val_id"] in producer_id_set
    ]
    if network_params.get("rio_fork_block") == 0:
        producing_validators = producing_validators[:1]

    # Keep `producer_count` at the full validator set size so the legacy
    # `selectNextProducers` early-returns all validators for any pre-Rio span
    # beyond span 0 (which is genesis-set). With producer_count < validator
    # count the legacy random-subset path can pick stateless validators into
    # SelectedProducers, breaking heimdall's post-Rio milestone author check
    # once IsRio(latestSpan.EndBlock+1) becomes true.
    # VeBlop's producer_set_limit is hardcoded (helper/config.go:699), so this
    # has no effect on post-Rio span sizing.
    cl_genesis_data = {
        "accounts": json.indent(json.encode(validator_data.accounts)),
        "balances": json.indent(json.encode(validator_data.balances)),
        "supply": json.indent(json.encode(validator_data.supply)),
        "dividend_accounts": json.indent(json.encode(validator_data.dividends)),
        "validators": json.indent(json.encode(validator_data.validator_set)),
        "selected_producers": json.indent(json.encode(producing_validators)),
        "proposer": json.indent(json.encode(proposer)),
        "producer_count": len(validator_data.validator_set),
        "total_voting_power": validator_data.total_voting_power,
    }

    # Generate a temporary CL genesis.
    el_span_duration = network_params.get("el_span_duration")
    l1_matic_token_address = contract_util.get_address(
        plan,
        contract_name="l1_matic_token",
        contract_addresses_artifact=contract_addresses_artifact,
    )
    l1_stake_manager_proxy_address = contract_util.get_address(
        plan,
        contract_name="l1_stake_manager_proxy",
        contract_addresses_artifact=contract_addresses_artifact,
    )
    l1_slashing_manager_address = contract_util.get_address(
        plan,
        contract_name="l1_slashing_manager",
        contract_addresses_artifact=contract_addresses_artifact,
    )
    l1_root_chain_proxy_address = contract_util.get_address(
        plan,
        contract_name="l1_root_chain_proxy",
        contract_addresses_artifact=contract_addresses_artifact,
    )
    l1_staking_info_address = contract_util.get_address(
        plan,
        contract_name="l1_staking_info",
        contract_addresses_artifact=contract_addresses_artifact,
    )
    l1_state_sender_address = contract_util.get_address(
        plan,
        contract_name="l1_state_sender",
        contract_addresses_artifact=contract_addresses_artifact,
    )

    cl_genesis_temporary_artifact = plan.render_templates(
        name="l2-cl-genesis-tmp",
        config={
            "genesis-tmp.json": struct(
                template=read_file(HEIMDALL_V2_GENESIS_TEMPLATE_FILE_PATH),
                data={
                    # chain params
                    "cl_chain_id": constants.CL_CHAIN_ID,
                    "cl_max_age_num_blocks": network_params.get(
                        "cl_max_age_num_blocks"
                    ),
                    "el_chain_id": constants.EL_CHAIN_ID,
                    "el_sprint_duration": network_params.get("el_sprint_duration"),
                    "el_span_duration": el_span_duration,
                    "el_first_span_end_block": el_span_duration - 1,
                    "cl_avg_checkpoint_length": network_params.get(
                        "cl_avg_checkpoint_length"
                    ),
                    "cl_checkpoint_buffer_time": network_params.get(
                        "cl_checkpoint_buffer_time"
                    ),
                    # contract addresses
                    "matic_token_address": l1_matic_token_address,
                    "stake_manager_address": l1_stake_manager_proxy_address,
                    "slashing_manager_address": l1_slashing_manager_address,
                    "root_chain_proxy_address": l1_root_chain_proxy_address,
                    "staking_info_address": l1_staking_info_address,
                    "state_sender_address": l1_state_sender_address,
                }
                | cl_genesis_data,
            ),
        },
    )

    # The template that Kurtosis generates is not a valid json thus if you want to check the content
    # of the file artifact, Kurtosis will render an empty file... This is a hack to format the file
    # with jq and get a working artifact.
    cl_genesis_builder_script_artifact = plan.upload_files(
        name="l2-cl-genesis-builder-config",
        src=CL_GENESIS_BUILDER_SCRIPT_FILE_PATH,
    )
    result = plan.run_sh(
        name="l2-cl-genesis-generator",
        description="Generating L2 CL genesis",
        files={
            "/opt/data/genesis": cl_genesis_temporary_artifact,
            "/opt/data/genesis-builder": cl_genesis_builder_script_artifact,
        },
        store=[
            StoreSpec(
                src="/opt/data/genesis/genesis.json",
                name="l2-cl-genesis",
            ),
        ],
        run="sh /opt/data/genesis-builder/builder.sh",
    )
    artifact_count = len(result.files_artifacts)
    if artifact_count != 1:
        fail(
            "The CL genesis generator should have generated 1 artifact, got {}.".format(
                artifact_count
            )
        )
    l2_cl_genesis_artifact = result.files_artifacts[0]
    return l2_cl_genesis_artifact
