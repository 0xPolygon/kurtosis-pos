#!/usr/bin/env bash

# Runs a forge script broadcast to L2, given as the full command, until its
# receipts are canonical. A bor node built from bor's sequencer branch and fed
# by a sequence store answers eth_getTransactionReceipt with a preconfirmation
# receipt (null blockHash) until the block is imported; stock bor never does.
# Forge v1.8.5 counts such a receipt as pending and gives up after three retries
# 500 ms apart (check_tx_status in crates/script/src/receipts.rs), with the
# transactions already sent; no forge flag changes that, --slow and --timeout
# included. So resume until the receipts are canonical. When the first run died
# before broadcasting anything there is no deployment to resume (Forge says
# "Deployment not found"), so run the command from scratch instead of retrying a
# resume that can never succeed.
forge_script_until_canonical() {
  "$@" && return 0
  local attempt output
  for attempt in 1 2 3 4 5; do
    echo "forge script did not confirm on L2, resuming (attempt ${attempt}/5)..."
    sleep 3
    if output=$("$@" --resume 2>&1); then
      printf '%s\n' "${output}"
      return 0
    fi
    printf '%s\n' "${output}"
    if grep -q "Deployment not found for chain" <<< "${output}"; then
      echo "forge script has nothing to resume, running it again (attempt ${attempt}/5)..."
      "$@" && return 0
    fi
  done
  return 1
}
