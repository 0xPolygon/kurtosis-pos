constants = import_module("../config/constants.star")
contract_util = import_module("../contracts/util.star")
shared = import_module("./shared.star")
wallet_module = import_module("../wallet/wallet.star")

TX_SPAMMER_SCRIPT_NAME = "loadtest.sh"


def launch(
    plan,
    l1_context,
    l2_context,
    l2_network_params,
):
    # Get rpc urls and funder private key.
    l1_rpc_url = l1_context.rpc_url
    l2_rpc_url = l2_context.all_participants[0].el_context.rpc_http_url
    funder_private_key = l2_network_params.get("admin_private_key")

    # Generate a new wallet and fund it with ETH on L1.
    l1_wallet = wallet_module.new(plan)
    wallet_module.fund(
        plan,
        receiver_address=l1_wallet.address,
        rpc_url=l1_rpc_url,
        funder_private_key=funder_private_key,
    )

    # Start the tx spammer service on L1.
    tx_spammer_artifact = plan.upload_files(
        name="tx-spammer-script",
        src="../../static_files/additional_services/tx-spammer/{}".format(
            TX_SPAMMER_SCRIPT_NAME
        ),
    )
    _start_tx_spammer_service(
        plan,
        name="l1-tx-spammer",
        script_artifact=tx_spammer_artifact,
        private_key=l1_wallet.private_key,
        rpc_url=l1_rpc_url,
    )

    # Generate a new wallet and fund it with ETH on L2.
    l2_wallet = wallet_module.new(plan)
    # TEMPORARY PROBE (#905): revert once the large-config failure is diagnosed.
    # One line per command: run_sh joins the lines of a multi-line script with ";".
    probe_cmds = [
        'echo "funder address: $(cast wallet address --private-key ${PRIVATE_KEY})"',
        'echo "funding value: 1000000ether = $(cast to-wei 1000000 ether) wei"',
    ]
    for p in l2_context.all_participants:
        url = p.el_context.rpc_http_url
        funder = "$(cast wallet address --private-key ${PRIVATE_KEY})"
        probe_cmds.append('echo "== {}"'.format(url))
        probe_cmds.append(
            'echo "block: $(cast block-number --rpc-url {} 2>&1)"'.format(url)
        )
        probe_cmds.append(
            'echo "balance (wei): $(cast balance {} --rpc-url {} 2>&1)"'.format(
                funder, url
            )
        )
        probe_cmds.append(
            'echo "balance pending (wei): $(cast balance {} --block pending --rpc-url {} 2>&1)"'.format(
                funder, url
            )
        )
        probe_cmds.append(
            'echo "nonce: $(cast nonce {} --rpc-url {} 2>&1)"'.format(funder, url)
        )
    probe_cmds.append("true")
    plan.run_sh(
        name="l2-funder-probe",
        description="Probe the L2 funder balance on every participant",
        image=constants.IMAGES.get("toolbox_image"),
        run=" ; ".join(probe_cmds),
        env_vars={"PRIVATE_KEY": funder_private_key},
    )
    wallet_module.fund(
        plan,
        receiver_address=l2_wallet.address,
        rpc_url=l2_rpc_url,
        funder_private_key=funder_private_key,
        # Note: Explicitly set the gas price on L2 because zero gas price transactions are not accepted.
        extra_flags="--priority-gas-price 50gwei --gas-price 50gwei",
    )

    # Start the tx spammer service on L2.
    _start_tx_spammer_service(
        plan,
        name="l2-tx-spammer",
        script_artifact=tx_spammer_artifact,
        private_key=l2_wallet.private_key,
        rpc_url=l2_rpc_url,
    )


def _start_tx_spammer_service(plan, name, script_artifact, private_key, rpc_url):
    plan.add_service(
        name=name,
        config=ServiceConfig(
            image=constants.IMAGES.get("toolbox_image"),
            files={
                "/opt": script_artifact,
            },
            env_vars={
                "PRIVATE_KEY": private_key,
                "RPC_URL": rpc_url,
            },
            entrypoint=["bash", "-c"],
            cmd=["chmod +x /opt/{0} && /opt/{0}".format(TX_SPAMMER_SCRIPT_NAME)],
            max_cpu=shared.MAX_CPU,
            max_memory=shared.MAX_MEM,
        ),
    )
