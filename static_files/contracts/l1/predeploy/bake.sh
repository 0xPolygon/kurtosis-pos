#!/usr/bin/env bash
set -euo pipefail

# Bake the L1 state of the live L1 deploy chain for the package to predeploy it in the
# L1 genesis. Runs in the bake stages of docker/pos-contract-deployer.Dockerfile.
#
# Usage:
#   bake.sh run <count> <out-dir> [shifted]
#       Run the four live L1 scripts, in the live order, for <count> validators on an
#       automining anvil, and write alloc.json, contractAddresses.json and validators.js
#       to <out-dir>. With "shifted", start the chain a day later and 1000 blocks further.
#   bake.sh check <predeploy-dir> <shifted-dir>
#       Check every baked count, and compare the largest one with its shifted bake.

here="$(cd "$(dirname "$0")" && pwd)"
inputs="${here}/inputs.json"
PRIVATE_KEY=$(jq -re '.admin_private_key' "${inputs}")
admin=$(cast wallet address --private-key "${PRIVATE_KEY}")
admin_balance_eth=$(jq -re '.admin_balance_eth' "${inputs}")

run() {
  local count="$1" out="$2" shifted="${3:-}"
  L1_HARDFORK=$(jq -re '.l1_hardfork' "${inputs}")
  CL_CHAIN_ID=$(jq -re '.cl_chain_id' "${inputs}")
  VALIDATOR_BALANCE=$(jq -re '.validator_balance_eth' "${inputs}")
  VALIDATOR_STAKE_AMOUNT_ETH=$(jq -re '.validator_stake_amount_eth' "${inputs}")
  VALIDATOR_TOP_UP_FEE_AMOUNT_ETH=$(jq -re '.validator_top_up_fee_amount_eth' "${inputs}")
  VALIDATOR_ACCOUNTS=$(jq -re --argjson n "${count}" \
    '.validators[:$n] | map(.address + "," + .public_key) | join(";")' "${inputs}")
  # The bake stages run at the same time and may share the network of the build daemon.
  local port=$((8545 + count))
  if [[ -n "${shifted}" ]]; then
    port=$((port + 100))
  fi
  L1_RPC_URL="http://127.0.0.1:${port}"
  export PRIVATE_KEY L1_HARDFORK CL_CHAIN_ID VALIDATOR_BALANCE VALIDATOR_STAKE_AMOUNT_ETH \
    VALIDATOR_TOP_UP_FEE_AMOUNT_ETH VALIDATOR_ACCOUNTS L1_RPC_URL
  local work="/tmp/bake"
  mkdir -p "${work}" "${out}" /opt/data/addresses

  local anvil_args=(--chain-id "$(jq -re '.l1_chain_id' "${inputs}")" --hardfork "${L1_HARDFORK}"
  --port "${port}" --gas-limit 100000000 --dump-state "${work}/dump.json")
  if [[ -n "${shifted}" ]]; then
    anvil_args+=(--timestamp "$(($(date +%s) + 86400))")
  fi
  anvil "${anvil_args[@]}" > "${work}/anvil.log" 2>&1 &
  local anvil_pid=$!
  for _ in $(seq 1 50); do
    cast chain-id --rpc-url "${L1_RPC_URL}" > /dev/null 2>&1 && break
    sleep 0.2
  done
  if [[ -n "${shifted}" ]]; then
    cast rpc --rpc-url "${L1_RPC_URL}" anvil_mine 1000 > /dev/null
  fi
  # On the L1 genesis the admin gets admin_balance_eth from prefunded_accounts.
  cast rpc --rpc-url "${L1_RPC_URL}" anvil_setBalance "${admin}" "$(cast to-hex "$(cast to-wei "${admin_balance_eth}")")" > /dev/null

  local start script
  start=$(date +%s)
  for script in deploy-plasma-bridge migrate-matic-to-pol-token deploy-pos-bridge upgrade-validator-share; do
    if ! bash "/opt/data/l1/${script}.sh" > "${work}/${script}.log" 2>&1; then
      echo "${script}.sh failed:"
      tail -n 50 "${work}/${script}.log"
      exit 1
    fi
    cp /opt/contracts/contractAddresses.json /opt/data/addresses/contractAddresses.json
  done
  # anvil writes --dump-state when it exits.
  kill "${anvil_pid}"
  wait "${anvil_pid}" || true
  python3 "${here}/alloc.py" build "${work}/dump.json" "${admin}" "${admin_balance_eth}" > "${out}/alloc.json"
  cp /opt/contracts/contractAddresses.json /opt/contracts/validators.js "${out}/"
  echo "Baked ${count} validators${shifted:+ (shifted)} in $(($(date +%s) - start)) s, admin nonce $(jq -r --arg a "${admin,,}" '.[$a].nonce' "${out}/alloc.json")."
}

check() {
  local predeploy="$1" shifted="$2" count
  local expected baked
  expected=$(jq -r '.validator_counts | map(tostring) | sort | join(" ")' "${inputs}")
  baked=$(find "${predeploy}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | xargs)
  if [[ "${baked}" != "${expected}" ]]; then
    echo "The Dockerfile bakes the counts ${baked}, inputs.json lists ${expected}: add or remove a bake stage."
    exit 1
  fi
  for count in ${expected}; do
    # Every deployed code must be a compiled artifact of the image.
    python3 "${here}/alloc.py" check-code "${predeploy}/${count}/alloc.json" \
      /opt/pos-contracts-anvil-pos/out /opt/pos-contracts-main/out /opt/pos-portal/out /opt/pol-token/out
  done
  # The shifted bake starts anvil a day later (--timestamp) and mines 1000 blocks before
  # the scripts, so a slot that differs holds a bake-time timestamp, block number or block
  # hash, which alloc-rules.json must allow after showing it is harmless. Only the largest
  # count is shifted: the smaller counts run the same code, the staking loop fewer times.
  # A script branch that depends on the count would need its own shifted bake.
  local largest
  largest=$(jq -r '.validator_counts | max' "${inputs}")
  python3 "${here}/alloc.py" check-time "${predeploy}/${largest}/alloc.json" "${shifted}/alloc.json" \
    "${predeploy}/${largest}/contractAddresses.json" "${here}/alloc-rules.json"
}

case "$1" in
  run) run "${@:2}" ;;
  check) check "${@:2}" ;;
  *)
    echo "Usage: bake.sh run <count> <out-dir> [shifted] | check <predeploy-dir> <shifted-dir>"
    exit 1
    ;;
esac
