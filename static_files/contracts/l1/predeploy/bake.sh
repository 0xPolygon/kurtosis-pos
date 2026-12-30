#!/usr/bin/env bash
set -euo pipefail

# Bake the L1 state of the live L1 deploy chain once per validator count, on an
# automining anvil, and write <out>/<count>/{alloc.json,contractAddresses.json,validators.js}.
# Runs in the bake stage of docker/pos-contract-deployer.Dockerfile.
# Usage: bake.sh <out-dir>

out="$1"
here="$(cd "$(dirname "$0")" && pwd)"
inputs="${here}/inputs.json"
work="/tmp/bake"
port=8545
export L1_RPC_URL="http://127.0.0.1:${port}"
L1_HARDFORK=$(jq -re '.l1_hardfork' "${inputs}")
CL_CHAIN_ID=$(jq -re '.cl_chain_id' "${inputs}")
PRIVATE_KEY=$(jq -re '.admin_private_key' "${inputs}")
VALIDATOR_BALANCE=$(jq -re '.validator_balance_eth' "${inputs}")
VALIDATOR_STAKE_AMOUNT_ETH=$(jq -re '.validator_stake_amount_eth' "${inputs}")
VALIDATOR_TOP_UP_FEE_AMOUNT_ETH=$(jq -re '.validator_top_up_fee_amount_eth' "${inputs}")
export L1_HARDFORK CL_CHAIN_ID PRIVATE_KEY VALIDATOR_BALANCE VALIDATOR_STAKE_AMOUNT_ETH VALIDATOR_TOP_UP_FEE_AMOUNT_ETH
l1_chain_id=$(jq -re '.l1_chain_id' "${inputs}")
admin_balance_eth=$(jq -re '.admin_balance_eth' "${inputs}")
admin=$(cast wallet address --private-key "${PRIVATE_KEY}")

# Run the four live L1 scripts, in the live order, against a fresh anvil.
# Arguments: validator count, dump file, then "shifted" to start the chain a day
# later and 1000 blocks further, for the time and block number check.
run_chain() {
  local count="$1" dump="$2" shifted="${3:-}"
  local anvil_args=(--chain-id "${l1_chain_id}" --hardfork "${L1_HARDFORK}" --port "${port}"
    --gas-limit 100000000 --dump-state "${dump}")
  if [[ -n "${shifted}" ]]; then
    anvil_args+=(--timestamp "$(($(date +%s) + 86400))")
  fi
  anvil "${anvil_args[@]}" > "${work}/anvil-${count}${shifted}.log" 2>&1 &
  local anvil_pid=$!
  for _ in $(seq 1 50); do
    cast chain-id --rpc-url "${L1_RPC_URL}" > /dev/null 2>&1 && break
    sleep 0.2
  done
  if [[ -n "${shifted}" ]]; then
    cast rpc --rpc-url "${L1_RPC_URL}" anvil_mine 1000 > /dev/null
  fi
  # On the L1 genesis the admin gets admin_balance_eth from prefunded_accounts.
  cast rpc --rpc-url "${L1_RPC_URL}" anvil_setBalance "${admin}" \
    "$(cast to-hex "$(cast to-wei "${admin_balance_eth}")")" > /dev/null

  VALIDATOR_ACCOUNTS=$(jq -re --argjson n "${count}" \
    '.validators[:$n] | map(.address + "," + .public_key) | join(";")' "${inputs}")
  export VALIDATOR_ACCOUNTS
  rm -rf /opt/contracts /opt/data/addresses
  mkdir -p /opt/data/addresses
  local script
  for script in deploy-plasma-bridge migrate-matic-to-pol-token deploy-pos-bridge upgrade-validator-share; do
    bash "/opt/data/l1/${script}.sh" > "${work}/${script}-${count}${shifted}.log" 2>&1 || {
      tail -n 50 "${work}/${script}-${count}${shifted}.log"
      exit 1
    }
    cp /opt/contracts/contractAddresses.json /opt/data/addresses/contractAddresses.json
  done
  # anvil writes --dump-state when it exits.
  kill "${anvil_pid}"
  wait "${anvil_pid}" || true
}

mkdir -p "${work}" "${out}"
counts=$(jq -r '.validator_counts[]' "${inputs}")
for count in ${counts}; do
  start=$(date +%s)
  run_chain "${count}" "${work}/dump-${count}.json"
  mkdir -p "${out}/${count}"
  cp /opt/contracts/contractAddresses.json /opt/contracts/validators.js "${out}/${count}/"
  python3 "${here}/alloc.py" build "${work}/dump-${count}.json" "${admin}" "${admin_balance_eth}" \
    > "${out}/${count}/alloc.json"
  echo "Baked ${count} validators in $(($(date +%s) - start)) s, admin nonce $(jq -r --arg a "${admin,,}" '.[$a].nonce' "${out}/${count}/alloc.json")."
done

# Every deployed code must be a compiled artifact of the image.
for count in ${counts}; do
  python3 "${here}/alloc.py" check-code "${out}/${count}/alloc.json" \
    /opt/pos-contracts-anvil-pos/out /opt/pos-contracts-main/out /opt/pos-portal/out /opt/pol-token/out
done

# Bake the largest count again, a day later and 1000 blocks further: a slot that
# changes holds a bake-time timestamp or block number, which must be allowed in
# alloc-rules.json after showing it is harmless.
largest=$(jq -r '.validator_counts | max' "${inputs}")
run_chain "${largest}" "${work}/dump-${largest}-shifted.json" shifted
python3 "${here}/alloc.py" build "${work}/dump-${largest}-shifted.json" "${admin}" "${admin_balance_eth}" \
  > "${work}/alloc-${largest}-shifted.json"
python3 "${here}/alloc.py" check-time "${out}/${largest}/alloc.json" "${work}/alloc-${largest}-shifted.json" \
  "${out}/${largest}/contractAddresses.json" "${here}/alloc-rules.json"
