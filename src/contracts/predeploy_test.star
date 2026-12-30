constants = import_module("../config/constants.star")
hex = import_module("../hex/hex.star")
input_parser = import_module("../config/input_parser.star")
predeploy = import_module("./predeploy.star")
prefunded_accounts_module = import_module("../prefunded_accounts/accounts.star")

DEFAULT_NETWORK_PARAMS = input_parser.POLYGON_POS_PACKAGE_ARGS.get("network_params")


def test_inputs_match_package_defaults(plan):
    inputs = predeploy.load_inputs()
    expect.eq(
        inputs["admin_private_key"],
        DEFAULT_NETWORK_PARAMS.get("admin_private_key"),
    )
    expect.eq(
        inputs["validator_stake_amount_eth"],
        DEFAULT_NETWORK_PARAMS.get("validator_stake_amount_eth"),
    )
    expect.eq(
        inputs["validator_top_up_fee_amount_eth"],
        DEFAULT_NETWORK_PARAMS.get("validator_top_up_fee_amount_eth"),
    )
    expect.eq(inputs["admin_balance_eth"], constants.ADMIN_BALANCE_ETH)
    expect.eq(inputs["validator_balance_eth"], constants.VALIDATORS_BALANCE_ETH)
    expect.eq(inputs["l1_chain_id"], constants.L1_CHAIN_ID)
    expect.eq(inputs["l1_hardfork"], constants.L1_HARDFORK)
    expect.eq(inputs["cl_chain_id"], constants.CL_CHAIN_ID)


def test_inputs_validators_are_the_first_default_accounts(plan):
    inputs = predeploy.load_inputs()
    validators = inputs["validators"]
    expect.eq(len(validators), max(inputs["validator_counts"]))
    for i, v in enumerate(validators):
        account = prefunded_accounts_module.PREFUNDED_ACCOUNTS[i].eth_tendermint
        expect.eq(v["address"], account.address)
        expect.eq(v["public_key"], account.public_key)


def test_inputs_validator_counts(plan):
    expect.eq(predeploy.load_inputs()["validator_counts"], [1, 2, 3, 4, 5, 6])


def _validators(n):
    return [prefunded_accounts_module.PREFUNDED_ACCOUNTS[i] for i in range(n)]


def _select(plan, args={}, validator_accounts=None):
    (l1_args, polygon_pos_args, dev_args) = input_parser.input_parser(plan, args)
    if validator_accounts == None:
        validator_accounts = _validators(1)
    return predeploy.select(
        predeploy.load_inputs(),
        l1_args,
        polygon_pos_args,
        dev_args,
        validator_accounts,
    )


def test_select_default_config(plan):
    result = _select(plan)
    expect.eq(result.validator_count, 1)


def test_select_each_baked_count(plan):
    for n in [1, 2, 3, 4, 5, 6]:
        result = _select(plan, validator_accounts=_validators(n))
        expect.eq(result.validator_count, n)


def test_select_live_on_an_unbaked_count(plan):
    result = _select(plan, validator_accounts=_validators(7))
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "7 validators, the baked counts are [1, 2, 3, 4, 5, 6]")


def test_select_live_on_other_validator_keys(plan):
    # An RPC participant before the validators shifts their default accounts.
    accounts = prefunded_accounts_module.PREFUNDED_ACCOUNTS
    result = _select(plan, validator_accounts=[accounts[1], accounts[2]])
    expect.eq(result.validator_count, None)
    expect.eq(
        result.reason,
        "the validators are not the first 2 default accounts in participant order",
    )


def test_select_live_when_disabled(plan):
    result = _select(plan, {"dev": {"predeploy_l1_contracts": False}})
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "dev.predeploy_l1_contracts is false")


def test_select_live_on_anvil(plan):
    result = _select(plan, {"dev": {"l1_backend": constants.L1_BACKEND.anvil}})
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "the L1 backend is anvil")


def test_select_live_on_an_external_l1(plan):
    result = _select(
        plan,
        {"dev": {"should_deploy_l1": False, "l1_rpc_url": "http://l1:8545"}},
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "the L1 is external")


def test_select_live_on_another_admin_key(plan):
    result = _select(
        plan,
        {
            "polygon_pos_package": {
                "network_params": {
                    "admin_private_key": "0x2a4ae8c4c250917781d38d95dafbb0abe87ae2c9aea02ed7c7524685358e49c2"
                }
            }
        },
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "the admin key is not the default one")


def test_select_admin_key_without_prefix(plan):
    key = DEFAULT_NETWORK_PARAMS.get("admin_private_key").removeprefix("0x")
    result = _select(
        plan,
        {"polygon_pos_package": {"network_params": {"admin_private_key": key}}},
    )
    expect.eq(result.validator_count, 1)


def test_select_live_on_another_stake(plan):
    result = _select(
        plan,
        {"polygon_pos_package": {"network_params": {"validator_stake_amount_eth": 1}}},
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "validator_stake_amount_eth is not the default one")


def test_select_live_on_another_top_up_fee(plan):
    result = _select(
        plan,
        {
            "polygon_pos_package": {
                "network_params": {"validator_top_up_fee_amount_eth": 1}
            }
        },
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "validator_top_up_fee_amount_eth is not the default one")


def test_select_live_on_another_contract_deployer_image(plan):
    result = _select(
        plan,
        {
            "polygon_pos_package": {
                "setup_images": {"contract_deployer": "pos-contract-deployer:local"}
            }
        },
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "the contract deployer image is not the default one")


def test_select_live_on_another_l1_chain_id(plan):
    result = _select(
        plan,
        {"ethereum_package": {"network_params": {"network_id": "1337"}}},
    )
    expect.eq(result.validator_count, None)
    expect.eq(result.reason, "the L1 chain ID is not the default one")


def test_select_live_on_user_preloaded_contracts(plan):
    result = _select(
        plan,
        {
            "ethereum_package": {
                "network_params": {"additional_preloaded_contracts": "{}"}
            }
        },
    )
    expect.eq(result.validator_count, None)
    expect.eq(
        result.reason,
        "ethereum_package.network_params.additional_preloaded_contracts is set",
    )
