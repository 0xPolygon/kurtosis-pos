#!/usr/bin/env bash

# Sends L1 transactions back to back and then checks every receipt, instead of
# waiting a block for each one. The geth L1 now and then drops its last block for a
# moment, so nonces are counted here from the pending one rather than read from the
# chain, and each transaction is signed once so that resending it cannot land twice.

l1_chain_id=$(cast chain-id --rpc-url "${L1_RPC_URL}")
l1_nonce=$(cast nonce --rpc-url "${L1_RPC_URL}" --block pending "$(cast wallet address --private-key "${PRIVATE_KEY}")")
l1_pending=()

# l1_queue <cast mktx args...>
# The gas limit is fixed because a queued transaction can depend on one that is not
# mined yet, which gas estimation cannot see. The most expensive call, staking a
# validator, uses 7M gas.
l1_queue() {
  local - gas_limit="${L1_GAS_LIMIT:-10000000}" raw
  set +x
  # Pay up to 10x the current gas price: a batch of deployments fills several blocks
  # and raises the base fee while its last transactions wait.
  if [[ ${#l1_pending[@]} -eq 0 ]]; then
    l1_gas_price=$(cast gas-price --rpc-url "${L1_RPC_URL}")
  fi
  raw=$(cast mktx --private-key "${PRIVATE_KEY}" --chain "${l1_chain_id}" --nonce "${l1_nonce}" \
    --gas-limit "${gas_limit}" --gas-price "$((l1_gas_price * 10))" --priority-gas-price "${l1_gas_price}" "$@")
  l1_pending+=("${raw}")
  l1_nonce=$((l1_nonce + 1))
}

# Sends the queued transactions and returns once all of them succeeded.
l1_send_queued() {
  local - raw hash receipt error deadline
  set +x
  echo "Sending ${#l1_pending[@]} L1 transactions..."
  for raw in "${l1_pending[@]}"; do
    # Not fatal: only the receipt tells whether the transaction landed.
    cast publish --async --rpc-url "${L1_RPC_URL}" "${raw}" || true
  done
  for raw in "${l1_pending[@]}"; do
    hash=$(cast keccak "${raw}")
    error=""
    deadline=$((SECONDS + 120))
    until receipt=$(cast receipt --async --json --rpc-url "${L1_RPC_URL}" "${hash}" 2> /dev/null); do
      if ((SECONDS > deadline)); then
        echo "ERROR: no receipt for L1 transaction ${hash} after 120s, last send: ${error}" >&2
        return 1
      fi
      sleep 0.5
      error=$(cast publish --async --rpc-url "${L1_RPC_URL}" "${raw}" 2>&1) || true
    done
    if [[ "$(jq -r .status <<< "${receipt}")" != "0x1" ]]; then
      echo "ERROR: L1 transaction ${hash} reverted: ${receipt}" >&2
      return 1
    fi
  done
  echo "All ${#l1_pending[@]} L1 transactions succeeded."
  l1_pending=()
}

# l1_forge_script <script> [forge script args...]
# Forge only simulates the script; its transactions are sent from the dry-run file.
l1_forge_script() {
  local - attempt txs="" gas nonce value to input
  for attempt in 1 2 3 4 5; do
    if forge script -vvvv --hardfork "${L1_HARDFORK}" --rpc-url "${L1_RPC_URL}" "$@"; then
      set +x
      txs=$(jq -r '.transactions[].transaction | [.gas, .nonce, .value // "0x0", .to // "--create", .input] | join(" ")' \
        "broadcast/$(basename "${1%%:*}")/${l1_chain_id}/dry-run/"*-latest.json)
      read -r gas nonce value to input <<< "${txs}"
      [[ $((nonce)) -eq ${l1_nonce} ]] && break
    fi
    echo "Simulated without the last L1 transactions (attempt ${attempt}/5), expected nonce ${l1_nonce}."
    txs=""
    sleep 2
  done
  if [[ -z "${txs}" ]]; then
    echo "ERROR: could not simulate $1" >&2
    return 1
  fi
  while read -r gas nonce value to input; do
    L1_GAS_LIMIT="$((gas))" l1_queue --value "${value}" "${to}" "${input}"
  done <<< "${txs}"
  l1_send_queued
}
