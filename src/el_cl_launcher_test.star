el_cl_launcher = import_module("./el_cl_launcher.star")


def _participant(kind, accept):
    return {
        "kind": kind,
        "count": 1,
        "cl_type": "heimdall-v2",
        "el_type": "bor",
        "el_bor_archive_mode": False,
        "el_bor_accept_private_tx": accept,
        "el_bor_enable_private_tx_relay": False,
    }


def test_private_tx_endpoints_list_only_accepting_participants(plan):
    data = el_cl_launcher._prepare_network_data(
        [
            _participant("validator", True),
            _participant("validator", False),
            _participant("rpc", False),
        ]
    )
    expect.eq(
        data.el_private_tx_bp_rpc_urls,
        ["http://l2-el-1-bor-heimdall-v2-validator:8545"],
    )


def test_private_tx_endpoints_empty_when_no_participant_accepts(plan):
    data = el_cl_launcher._prepare_network_data([_participant("validator", False)])
    expect.eq(data.el_private_tx_bp_rpc_urls, [])
