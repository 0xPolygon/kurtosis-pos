launcher = import_module("./launcher.star")


def _participant(kind, relay):
    return {
        "kind": kind,
        "cl_type": "heimdall-v2",
        "el_type": "bor",
        "el_bor_archive_mode": False,
        "el_bor_enable_private_tx_relay": relay,
    }


def test_generate_name_marks_the_relayer(plan):
    expect.eq(
        launcher.generate_name(_participant("rpc", True), 3),
        "l2-el-3-bor-heimdall-v2-rpc-private-relay",
    )


def test_generate_name_keeps_the_plain_name_without_relay(plan):
    expect.eq(
        launcher.generate_name(_participant("rpc", False), 3),
        "l2-el-3-bor-heimdall-v2-rpc",
    )
