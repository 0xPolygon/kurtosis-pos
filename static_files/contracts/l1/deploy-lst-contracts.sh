#!/usr/bin/env bash
set -euxo pipefail

source /opt/data/l2/forge-script-until-canonical.sh

# cast send for the L1 calls that follow a receipt. geth's pool resets asynchronously after a new
# block, so the next send can pick the nonce of the transaction just mined and be rejected. The
# rejected transaction was never accepted, so resending is safe. Any other error fails at once.
send_l1() {
  local attempt out
  for attempt in 1 2 3 4 5; do
    if out=$(cast send "$@" 2>&1); then
      echo "${out}"
      return 0
    fi
    if [[ "${out}" != *"replacement transaction underpriced"* && "${out}" != *"nonce too low"* ]]; then
      echo "${out}" >&2
      return 1
    fi
    echo "L1 send rejected on the nonce (attempt ${attempt}/5), retrying: ${out}" >&2
    sleep "${SEND_L1_RETRY_DELAY:-2}"
  done
  echo "${out}" >&2
  return 1
}

# Deploy sPOL/LST contracts to L1 and L2 using the kurtosis PoS devnet addresses.
# Runs inside the pos-contract-deployer image, which bundles the spol-contracts
# source, soldeer deps, and a warm forge cache at /opt/spol-contracts
# (alongside pos-contracts and pos-portal).

cd /opt/spol-contracts

# Read addresses from the accumulated PoS artifact. By the time this step runs,
# main.star has executed: plasma-bridge L1 → matic-to-pol migration → pos-bridge
# L1 → plasma-bridge L2 → pos-bridge L2, so PolygonMigration and the
# RootChainManager proxy are real on-chain contracts (no mocks needed).
STAKE_MANAGER=$(jq -re '.root.StakeManagerProxy' /opt/data/pos-addresses/contractAddresses.json)
MATIC_TOKEN_L1=$(jq -re '.root.tokens.MaticToken' /opt/data/pos-addresses/contractAddresses.json)
POL_TOKEN_L1=$(jq -re '.root.tokens.PolToken' /opt/data/pos-addresses/contractAddresses.json)
POLYGON_MIGRATION=$(jq -re '.root.tokens.PolygonMigration' /opt/data/pos-addresses/contractAddresses.json)
WITHDRAW_MANAGER=$(jq -re '.root.WithdrawManagerProxy' /opt/data/pos-addresses/contractAddresses.json)
DEPOSIT_MANAGER=$(jq -re '.root.DepositManagerProxy' /opt/data/pos-addresses/contractAddresses.json)
STATE_SENDER_L1=$(jq -re '.root.StateSender' /opt/data/pos-addresses/contractAddresses.json)
CHECKPOINT_MANAGER=$(jq -re '.root.RootChainProxy' /opt/data/pos-addresses/contractAddresses.json)
ROOT_CHAIN_MANAGER=$(jq -re '.root.posBridge.RootChainManagerProxy' /opt/data/pos-addresses/contractAddresses.json)
# pos-portal ChildChainManager (the one sPOLChild.initialize authorizes), NOT the
# legacy plasma .child.ChildChain. With the wrong address the migration-completion
# deposit reverts AddressUnauthorized in sPOLChild.deposit, so onGoingMigration
# never flips and the migration never completes on L2.
CHILD_CHAIN_MANAGER=$(jq -re '.child.posBridge.ChildChainManagerProxy' /opt/data/pos-addresses/contractAddresses.json)

# The migration touches both bridges, so each leg needs its own ERC20 predicate
# (conflating them reverts the other leg — both traced on a live devnet):
#   * ERC20_PREDICATE -> erc20predicate: plasma ERC20PredicateBurnOnly, used by
#     polBridger.exitPOL's startExitWithBurntTokens (pos-portal predicate has no
#     such fn -> ~226-gas revert).
#   * RCM_ERC20_PREDICATE -> rcmERC20Predicate: pos-portal predicate, the spender
#     the messenger approves sPOL to and that depositFor pulls through. Derived
#     live from typeToPredicate so it's exactly that spender (plasma predicate ->
#     depositFor reverts ERC20InsufficientAllowance 0xfb8f41b2).
ERC20_PREDICATE=$(jq -re '.root.predicates.ERC20Predicate' /opt/data/pos-addresses/contractAddresses.json)
RCM_ERC20_PREDICATE=$(cast call --rpc-url "${L1_RPC_URL}" \
  "${ROOT_CHAIN_MANAGER}" "typeToPredicate(bytes32)(address)" "$(cast keccak "ERC20")")
STATE_SYNCER_L2="0x0000000000000000000000000000000000001001"
POL_TOKEN_L2="0x0000000000000000000000000000000000001010"
FEE_RECEIVER_VALUE="${FEE_RECEIVER:-$ADMIN_ADDRESS}"
export DEPLOYER_PRIVATE_KEY="${PRIVATE_KEY}"

# Build the kurtosis-devnet scenario and write it under the "ethereum-polygon"
# top-level key. loadConfigFromJson reads addresses from whatever top-level key
# matches the scenario name we pass, but it has a hardcoded existence check
# against ".ethereum-polygon"; using that key satisfies the check without
# needing a change in spol-contracts.
jq -n \
  --arg saltPrefix "kurtosis-" \
  --argjson chainIdL1 "${L1_CHAIN_ID}" \
  --argjson chainIdL2 "${L2_CHAIN_ID}" \
  --arg polTokenL1 "${POL_TOKEN_L1}" \
  --arg polTokenL2 "${POL_TOKEN_L2}" \
  --arg maticTokenL1 "${MATIC_TOKEN_L1}" \
  --arg polygonMigration "${POLYGON_MIGRATION}" \
  --arg stakeManager "${STAKE_MANAGER}" \
  --arg admin "${ADMIN_ADDRESS}" \
  --arg feeReceiver "${FEE_RECEIVER_VALUE}" \
  --argjson rewardFee "${REWARD_FEE:-50}" \
  --argjson maxDivergence "${MAX_DIVERGENCE:-10}" \
  --arg withdrawManager "${WITHDRAW_MANAGER}" \
  --arg erc20predicate "${ERC20_PREDICATE}" \
  --arg childChainManager "${CHILD_CHAIN_MANAGER}" \
  --arg rootChainManager "${ROOT_CHAIN_MANAGER}" \
  --arg rcmERC20Predicate "${RCM_ERC20_PREDICATE}" \
  --arg depositManager "${DEPOSIT_MANAGER}" \
  --arg stateSenderL1 "${STATE_SENDER_L1}" \
  --arg checkpointManager "${CHECKPOINT_MANAGER}" \
  --arg stateSyncerL2 "${STATE_SYNCER_L2}" \
  '{
    "ethereum-polygon": {
      scenarioName: "kurtosis-devnet",
      saltPrefix: $saltPrefix,
      chainIdL1: $chainIdL1,
      chainIdL2: $chainIdL2,
      polTokenL1: $polTokenL1,
      polTokenL2: $polTokenL2,
      maticTokenL1: $maticTokenL1,
      polygonMigration: $polygonMigration,
      stakeManager: $stakeManager,
      admin: $admin,
      feeReceiver: $feeReceiver,
      rewardFee: $rewardFee,
      maxDivergence: $maxDivergence,
      withdrawManager: $withdrawManager,
      erc20predicate: $erc20predicate,
      childChainManager: $childChainManager,
      rootChainManager: $rootChainManager,
      rcmERC20Predicate: $rcmERC20Predicate,
      depositManager: $depositManager,
      stateSenderL1: $stateSenderL1,
      checkpointManager: $checkpointManager,
      stateSyncerL2: $stateSyncerL2
    }
  }' > script/input.json

# Deploy sPOL contracts on L1, then L2, in separate forge runs so that only the
# L1 run simulates with Amsterdam gas pricing. Each run writes
# script/deployment.json with the other chain's addresses zeroed, so keep both.
# --slow sends each transaction once the previous one is confirmed. Without it,
# a slow or failed send to geth makes Forge resend a transaction that already
# landed, and it aborts on "nonce too low" with the rest of the batch mined.
forge script --hardfork "${L1_HARDFORK}" script/deployPerChain.s.sol:DeployPerChain \
  --sig 'runL1(string)' 'ethereum-polygon' \
  --rpc-url "${L1_RPC_URL}" --broadcast --slow --legacy
mv script/deployment.json script/deployment-l1.json
SPOL_MESSENGER_PROXY=$(jq -re '.sPOL_L1.sPOLMessengerProxy' script/deployment-l1.json)
forge_script_until_canonical forge script script/deployPerChain.s.sol:DeployPerChain \
  --sig 'runL2(string,address)' 'ethereum-polygon' "${SPOL_MESSENGER_PROXY}" \
  --rpc-url "${L2_RPC_URL}" --broadcast --legacy
jq -s '{sPOL_L1: .[0].sPOL_L1, sPOL_L2: .[1].sPOL_L2}' \
  script/deployment-l1.json script/deployment.json > script/deployment-merged.json
mv script/deployment-merged.json script/deployment.json

# Merge LST addresses into the accumulated contractAddresses.json so a single
# artifact carries plasma + matic-to-pol + pos-bridge + spol. Upstream's
# script/deployment.json has sPOL_L1 / sPOL_L2 top-level keys; nest them under
# .root.spol / .child.spol to match the existing root/child layout.
mkdir -p /opt/contracts
jq -s '.[0] as $pos | .[1] as $spol
  | $pos
  | .root.spol = $spol.sPOL_L1
  | .child.spol = $spol.sPOL_L2' \
  /opt/data/pos-addresses/contractAddresses.json script/deployment.json \
  > /opt/contracts/contractAddresses.json
echo "LST contracts deployed. Updated contractAddresses.json:"
cat /opt/contracts/contractAddresses.json

# Map sPOL in RootChainManager — the deploy ran the sPOL contracts but never
# mapped the token, so the migration's receiveMessage -> depositFor(sPOL) reverts
# TOKEN_NOT_MAPPED. Map under keccak256("ERC20") (plain ERC20), NOT MintableERC20:
# deploy-pos-bridge registered ERC20Predicate under keccak256("ERC20") and that's
# the spender the messenger approves, so the MintableERC20 type routes through an
# unapproved predicate -> ERC20InsufficientAllowance (0xfb8f41b2). Matches the
# canonical governance step (BridgeMappingCalldata.s.sol — its "MintableERC20"
# comment is a mislabel; the literal is keccak256("ERC20")) and the migration
# integration tests. mapToken state-syncs the L2 CCM side too; ADMIN holds MAPPER_ROLE.
SPOL_L1=$(jq -re '.sPOL_L1.sPOLProxy' script/deployment.json)
SPOL_CHILD_L2=$(jq -re '.sPOL_L2.sPOLChildProxy' script/deployment.json)
ERC20_TYPE=$(cast keccak "ERC20")
# Idempotency: the cl-el-genesis re-deploy runs this step twice; mapToken
# reverts ALREADY_MAPPED on the second pass, so skip when already pointing at
# the expected child (and fail loud if it points elsewhere — stale routing).
spol_current_child=$(cast call --rpc-url "${L1_RPC_URL}" \
  "${ROOT_CHAIN_MANAGER}" "rootToChildToken(address)(address)" "${SPOL_L1}")
if [[ "${spol_current_child}" == "0x0000000000000000000000000000000000000000" ]]; then
  echo "Mapping sPOL (${SPOL_L1} <-> ${SPOL_CHILD_L2}) as ERC20 on RootChainManager..."
  send_l1 --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy \
    "${ROOT_CHAIN_MANAGER}" "mapToken(address,address,bytes32)" \
    "${SPOL_L1}" "${SPOL_CHILD_L2}" "${ERC20_TYPE}"
elif [[ "${spol_current_child,,}" == "${SPOL_CHILD_L2,,}" ]]; then
  echo "sPOL already mapped on RootChainManager to ${spol_current_child} — skipping"
else
  echo "ERROR: sPOL (${SPOL_L1}) is mapped to ${spol_current_child} on RootChainManager but" \
    "this deploy produced ${SPOL_CHILD_L2}. L1 routes to a stale child contract." >&2
  exit 1
fi

# The messenger calls StateSender.syncState directly (no FxRoot), so it must be
# registered for sPOLChild or every L1 -> L2 message reverts "Invalid sender".
echo "Registering sPOLMessenger on StateSender for sPOLChild..."
send_l1 --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy \
  "${STATE_SENDER_L1}" "register(address,address)" "${SPOL_MESSENGER_PROXY}" "${SPOL_CHILD_L2}"

# Setup initial validators. Mirrors mainnet's canonical
# spol-contracts/script/SetupInitialValidators.s.sol but ranges over kurtosis'
# sequential validator ids (1..VALIDATOR_COUNT) rather than the mainnet/testnet
# ids (188, 92) it hardcodes. Inlined here in bash to keep all kurtosis-specific
# orchestration in one place — the upstream forge scripts in script/ are only
# used when a forge multi-step deploy genuinely needs Solidity (e.g. the CREATE2
# deploys in Deploy.s.sol).
for v in VALIDATOR_COUNT INITIAL_DEPOSIT_WEI ADMIN_ADDRESS; do
  if [[ -z "${!v:-}" ]]; then
    echo "Error: ${v} is not set"
    exit 1
  fi
done

CONTROLLER=$(jq -re '.sPOL_L1.sPOLControllerProxy' script/deployment.json)
SPOL_TOKEN=$(jq -re '.sPOL_L1.sPOLProxy' script/deployment.json)
DEAD="0x000000000000000000000000000000000000dEaD"

# 1. Add every kurtosis-registered validator (ids are 1..N, sequential).
for ((i = 1; i <= VALIDATOR_COUNT; i++)); do
  send_l1 "${CONTROLLER}" "addValidator(uint16)" "$i" \
    --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy > /dev/null
  echo "Validator added: $i"
done

# 2. Distribute deposit shares equally. Remainder from integer division goes to
# validator 1 so the shares always sum to 100.
base_share=$((100 / VALIDATOR_COUNT))
remainder=$((100 - base_share * VALIDATOR_COUNT))
val_ids="1"
shares="$((base_share + remainder))"
for ((i = 2; i <= VALIDATOR_COUNT; i++)); do
  val_ids="${val_ids},${i}"
  shares="${shares},${base_share}"
done
send_l1 "${CONTROLLER}" "updateValidatorTargetShare(uint16[],uint8[])" \
  "[${val_ids}]" "[${shares}]" \
  --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy > /dev/null
echo "Deposit shares set across ${VALIDATOR_COUNT} validators (base=${base_share}%, validator-1=$((base_share + remainder))%)"

# 3. Bootstrap deposit so the controller has non-zero state when the e2e tests
# start. Mirrors mainnet's bootstrap (sPOL-contracts/script/SetupInitialValidators.s.sol).
POL_TOKEN=$(cast call "${CONTROLLER}" "polToken()(address)" --rpc-url "${L1_RPC_URL}")
send_l1 "${POL_TOKEN}" "approve(address,uint256)" "${CONTROLLER}" "${INITIAL_DEPOSIT_WEI}" \
  --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy > /dev/null
send_l1 "${CONTROLLER}" "buySPOL(uint256)" "${INITIAL_DEPOSIT_WEI}" \
  --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy > /dev/null
spol_minted=$(cast call "${SPOL_TOKEN}" "balanceOf(address)(uint256)" "${ADMIN_ADDRESS}" --rpc-url "${L1_RPC_URL}" | awk '{print $1}')
echo "sPOL minted to deployer: ${spol_minted}"

# 4. Lock the bootstrap sPOL at 0xdead — it is not meant to be redeemed.
send_l1 "${SPOL_TOKEN}" "transfer(address,uint256)" "${DEAD}" "${spol_minted}" \
  --rpc-url "${L1_RPC_URL}" --private-key "${PRIVATE_KEY}" --legacy > /dev/null
echo "sPOL locked at 0xdead: ${spol_minted}"

# Verify state.
dead_balance=$(cast call "${SPOL_TOKEN}" "balanceOf(address)(uint256)" "${DEAD}" --rpc-url "${L1_RPC_URL}" | awk '{print $1}')
deployer_balance=$(cast call "${SPOL_TOKEN}" "balanceOf(address)(uint256)" "${ADMIN_ADDRESS}" --rpc-url "${L1_RPC_URL}" | awk '{print $1}')
if [[ "${dead_balance}" == "0" ]]; then
  echo "Error: bootstrap sPOL not at dead address"
  exit 1
fi
if [[ "${deployer_balance}" != "0" ]]; then
  echo "Error: deployer should hold 0 sPOL after lock, got ${deployer_balance}"
  exit 1
fi
echo "Kurtosis devnet validator setup complete!"
