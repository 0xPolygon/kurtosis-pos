launcher = import_module("./launcher.star")


def test_bp_rpc_endpoints_unused_without_relay(plan):
    participant = {"el_bor_enable_private_tx_relay": False}
    expect.eq(
        launcher.resolve_bp_rpc_endpoints("rpc-1", participant, ["http://bp:8545"]), []
    )


def test_bp_rpc_endpoints_default_to_the_accepting_producers(plan):
    participant = {"el_bor_enable_private_tx_relay": True}
    expect.eq(
        launcher.resolve_bp_rpc_endpoints("rpc-1", participant, ["http://bp:8545"]),
        ["http://bp:8545"],
    )


def test_bp_rpc_endpoints_override_wins(plan):
    participant = {
        "el_bor_enable_private_tx_relay": True,
        "el_bor_private_tx_bp_endpoints": ["http://other:8545"],
    }
    expect.eq(
        launcher.resolve_bp_rpc_endpoints("rpc-1", participant, ["http://bp:8545"]),
        ["http://other:8545"],
    )


def test_bp_rpc_endpoints_fail_when_no_producer_accepts(plan):
    participant = {"el_bor_enable_private_tx_relay": True}
    expect.fails(
        lambda: launcher.resolve_bp_rpc_endpoints("rpc-1", participant, []),
        "no other participant has el_bor_accept_private_tx enabled",
    )


def test_bp_rpc_endpoints_exclude_the_relayer_itself(plan):
    participant = {"el_bor_enable_private_tx_relay": True}
    expect.eq(
        launcher.resolve_bp_rpc_endpoints(
            "rpc-1", participant, ["http://bp:8545", "http://rpc-1:8545"]
        ),
        ["http://bp:8545"],
    )


def test_bp_rpc_endpoints_fail_when_only_the_relayer_accepts(plan):
    participant = {"el_bor_enable_private_tx_relay": True}
    expect.fails(
        lambda: launcher.resolve_bp_rpc_endpoints(
            "rpc-1", participant, ["http://rpc-1:8545"]
        ),
        "no other participant has el_bor_accept_private_tx enabled",
    )
