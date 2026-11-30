#!/usr/bin/env bash

# A bor node fed by a sequence store answers eth_getTransactionReceipt with a
# preconfirmation receipt (null blockHash) until the block is imported. Forge
# reads that as pending and gives up after three quick retries, with the
# transactions already sent, so resume until the receipts are canonical. When
# the first run died before broadcasting anything there is no deployment to
# resume (Forge says "Deployment not found"), so run the script from scratch
# instead of retrying a resume that can never succeed.
forge_script_l2() {
  forge script "$@" && return 0
  local attempt output
  for attempt in 1 2 3 4 5; do
    echo "forge script did not confirm on L2, resuming (attempt ${attempt}/5)..."
    sleep 3
    if output=$(forge script "$@" --resume 2>&1); then
      printf '%s\n' "${output}"
      return 0
    fi
    printf '%s\n' "${output}"
    if grep -q "Deployment not found for chain" <<< "${output}"; then
      echo "forge script has nothing to resume, running it again (attempt ${attempt}/5)..."
      forge script "$@" && return 0
    fi
  done
  return 1
}
