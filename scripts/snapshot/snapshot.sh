#!/usr/bin/env bash
set -euo pipefail

# Source logging library
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/log.sh"

# Snapshot a kurtosis enclave running the ethereum-package.
# The script will generate a docker-compose and snapshot running containers, allowing to restore the devnet in a few seconds.
# WARNING: This script will stop the enclave!

##############################################################################
# UTILITY FUNCTIONS
##############################################################################

# Polls all L2 EL RPC endpoints until every node has reached the target block.
wait_for_rpcs_to_reach_block() {
  local enclave_name="$1"
  local target_block="$2"

  # Get all L2 EL service names (strip UUID suffix)
  mapfile -t l2_el_services < <(docker ps --filter "network=kt-$enclave_name" --format "{{.Names}}" |
    grep l2-el | sort | awk -F'--' '{print $1}')

  # Resolve RPC URLs once — they don't change between checks
  declare -A rpc_urls
  for service in "${l2_el_services[@]}"; do
    rpc_urls[$service]=$(kurtosis port print "$enclave_name" "$service" rpc)
  done

  # Poll each service until all have reached the target block
  local num_steps=50
  for step in $(seq 1 "$num_steps"); do
    log_info "Check ${step}/${num_steps}"
    local all_ready=true
    for service in "${l2_el_services[@]}"; do
      local block_number status
      block_number=$(cast bn --rpc-url "${rpc_urls[$service]}")
      if [[ "$block_number" -lt "$target_block" ]]; then
        status="NOT READY"
        all_ready=false
      else
        status="OK"
      fi
      log_info "- $service: $block_number/$target_block - $status"
    done

    if $all_ready; then
      log_info "All L2 RPCs reached block $target_block"
      return 0
    fi
    log_info "Not all L2 RPCs reached block $target_block, retrying in 10s..."
    sleep 10
  done
  log_error "Not all L2 RPCs reached block $target_block after $num_steps steps"
  return 1
}

# List enclave containers, excluding kurtosis internals and ephemeral jobs.
# Usage: get_enclave_containers <enclave_name> [--all]
get_enclave_containers() {
  local enclave_name="$1"
  local extra_args="${2:-}"
  docker ps $extra_args --filter "network=kt-$enclave_name" --format "{{.Names}}" |
    grep -Ev "kurtosis|files-artifacts-expander|validator-key-generation|matic-to-pol-migration|validator-share-upgrade|read|run|reader|deriver|deployer|generator|monitor"
}

##############################################################################
# DOCKER VOLUMES BACKUP
##############################################################################

backup_docker_volumes() {
  local enclave_name="$1"
  local volume_folder_path="$2"

  mkdir -p "$volume_folder_path"

  # Build mapping: original_volume_name -> sanitized_volume_name
  declare -A volume_mapping
  local temp_mounts=$(mktemp)
  trap "rm -f '$temp_mounts'" EXIT

  # Get all containers (including stopped ones) for this enclave
  mapfile -t CONTAINERS < <(get_enclave_containers "$enclave_name" --all)

  # Extract volume mounts from all containers
  for container in "${CONTAINERS[@]}"; do
    # Get container's clean service name (remove UUID suffix)
    clean_service=$(echo "$container" | sed 's/--[a-f0-9]\{32\}$//')

    # Get all volume mounts for this container
    docker inspect "$container" --format '{{json .Mounts}}' | jq -r '.[] | select(.Type == "volume") | "\(.Name)|\(.Destination)"' | while IFS='|' read -r volume_name mount_path; do
      # Determine sanitized volume name based on volume type
      if [[ "$volume_name" == data-* ]]; then
        # L1 pattern: data-X-Y-Z--UUID -> enclave-X-Y-Z-data
        sanitized_name="${enclave_name}-${clean_service}-data"
      elif [[ "$volume_name" =~ -data--[a-f0-9]{32}$ ]]; then
        # L2 pattern: X-Y-Z-data--UUID -> enclave-X-Y-Z-data
        # Remove the UUID suffix to get the base name
        base_name=$(echo "$volume_name" | sed 's/--[a-f0-9]\{32\}$//')
        sanitized_name="${enclave_name}-${base_name}"
      elif [[ "$volume_name" == files-artifact-expansion-* ]]; then
        # files-artifact-expansion--UUID1--UUID2 -> enclave-service-mountpath
        clean_mount=$(echo "$mount_path" | sed 's|^/||' | sed 's|/|-|g')
        sanitized_name="${enclave_name}-${clean_service}-${clean_mount}"
      else
        # Fallback: remove UUID and prefix with enclave name
        base_name=$(echo "$volume_name" | sed 's/--[a-f0-9]\{32\}$//')
        sanitized_name="${enclave_name}-${base_name}"
      fi

      # Store mapping
      echo "${volume_name}|${sanitized_name}" >> "$temp_mounts"
    done
  done

  # Load mappings into associative array
  while IFS='|' read -r original sanitized; do
    volume_mapping["$original"]="$sanitized"
  done < "$temp_mounts"
  rm -f "$temp_mounts"

  # Alpine image pinned by digest so backup output is reproducible across runs.
  # Build a derived image once with zstd preinstalled. The pinned alpine doesn't
  # ship zstd; doing apk add inside every parallel worker would hammer the apk
  # mirror and serialize on its lock. Build-once, reuse-many is the same pattern
  # as the original docker pull, just one layer up.
  local alpine_image="${SNAPSHOT_ALPINE_IMAGE:-alpine@sha256:5b10f432ef3da1b8d4c7eb6c487f2f5a8f096bc91145e68878dd4a5019afde11}"
  local alpine_zstd_image="kurtosis-pos-alpine-zstd:local"
  if ! docker image inspect "$alpine_zstd_image" > /dev/null 2>&1; then
    docker build --quiet --tag "$alpine_zstd_image" - << EOF > /dev/null
FROM $alpine_image
RUN apk add --no-cache zstd
EOF
  fi

  # Backup volumes using sanitized names.
  # cometBFT's addrbook.json is excluded: it captures peer IPs from the original kurtosis
  # network (172.16.0.x), but after restore the new docker-compose network assigns different
  # IPs (172.18.0.x). Dialing the stale entries fails. cometBFT bootstraps fine from
  # persistent_peers (resolved via Docker DNS aliases) when addrbook is absent.
  #
  # Archives are tar piped through `zstd -19` (long-range disabled — the per-volume
  # window is small enough that --long buys nothing here, but using the same encoder
  # everywhere keeps restore simple). Switching from gzip drops the dominant heimdall
  # config-data tarballs from ~4.5 MB to ~2.5 MB each; overall snapshot image size is
  # roughly 40% smaller than the gzip baseline.
  for v in "${!volume_mapping[@]}"; do
    (
      sanitized_v="${volume_mapping[$v]}"
      echo "$sanitized_v"
      backup_file="$volume_folder_path/$(echo "$sanitized_v" | sed 's/--/_/g').tar.zst"
      docker run --rm \
        -v "$v":/data:ro \
        -v "$volume_folder_path":/backup \
        "$alpine_zstd_image" sh -c "tar cf - --exclude='./addrbook.json' -C /data . | zstd -19 -T0 -q -o /backup/$(basename "$backup_file")"
    ) &
  done
  wait

  # The alpine container runs as root, so the tar.zst files are root-owned.
  # Fix ownership so they can be cleaned up without sudo.
  docker run --rm \
    -v "$volume_folder_path":/backup \
    "$alpine_zstd_image" chown -R "$(id -u):$(id -g)" /backup
}

##############################################################################
# DOCKER COMPOSE GENERATION AND SANITIZATION
##############################################################################

generate_docker_compose() {
  local enclave_name="$1"
  local docker_compose_file="$2"

  # Store container names in an array
  mapfile -t CONTAINERS < <(get_enclave_containers "$enclave_name" --all)

  # Generate docker-compose using docker-autocompose.
  # Use array expansion to pass each element as a separate argument
  # Otherwise bash performs word splitting on the result, and since each container name is on its own line
  # (separated by newlines), each becomes a separate argument
  docker run --rm \
    --volume /var/run/docker.sock:/var/run/docker.sock \
    ghcr.io/red5d/docker-autocompose@sha256:4d878dbda37b77ec6babea06d398095ff46054b06ee507abbb3f1e71eef2e868 \
    "${CONTAINERS[@]}" > "$docker_compose_file"
}

configure_networks() {
  local docker_compose_file="$1"

  # Replace networks section with single network named after enclave, on a
  # fixed subnet so every service can be pinned to a static address (see
  # add_network_aliases).
  yq --in-place --yaml-output \
    --arg new_network "$enclave_name" \
    --arg prefix "$subnet_prefix" '
        .networks = {($new_network): {
            name: $new_network,
            ipam: {config: [{subnet: ($prefix + ".0/24"), gateway: ($prefix + ".1")}]}
        }}
    ' "$docker_compose_file"

  # Update all service network references to use enclave name
  yq --in-place --yaml-output \
    --arg new_network "$enclave_name" \
    '.services[].networks = [$new_network]' "$docker_compose_file"

  # Remove unnecessary fields from all services
  yq --in-place --yaml-output 'del(.version, .services[].ports, .services[].labels, .services[].logging, .services[].stdin_open, .services[].ipc, .services[].hostname)' "$docker_compose_file"
}

sanitize_service_names() {
  local docker_compose_file="$1"

  # Remove UUID suffixes from service names and add enclave prefix
  yq --in-place --yaml-output \
    --arg enclave_prefix "${enclave_name}-" '
        .services |= (
            to_entries |
            map(.key |= ($enclave_prefix + (. | sub("--[a-f0-9]{32}$"; "")))) |
            from_entries
        )
    ' "$docker_compose_file"

  # Update container_name fields: remove UUID suffix and add enclave prefix
  yq --in-place --yaml-output \
    --arg enclave_prefix "${enclave_name}-" '
        .services[].container_name |= ($enclave_prefix + (. | sub("--[a-f0-9]{32}$"; "")))
    ' "$docker_compose_file"
}

sanitize_volume_names() {
  local docker_compose_file="$1"

  # Remove UUID suffixes from top-level volume names and add enclave prefix
  yq --in-place --yaml-output \
    --arg enclave_prefix "${enclave_name}-" '
        .volumes |= (
            to_entries |
            map(.key |= ($enclave_prefix + (. | sub("--[a-f0-9]{32}$"; "")))) |
            from_entries
        )
    ' "$docker_compose_file"

  # Update volume references in service volume mounts
  yq --in-place --yaml-output \
    --arg enclave_prefix "${enclave_name}-" '
        .services[].volumes[]? |= (
            if contains(":") then
                (split(":") | .[0] |= ($enclave_prefix + (. | sub("--[a-f0-9]{32}$"; "")))) | join(":")
            elif contains("files-artifact-expansion_") then
                sub("files-artifact-expansion_[a-f0-9]{32}_[a-f0-9]{32}"; $enclave_prefix + "files-artifact")
            else
                .
            end
        )
    ' "$docker_compose_file"

  # Rename file-artifact volumes based on service name and mount path
  rename_file_artifact_volumes "$docker_compose_file"

  # Rename L1 data volumes to move -data suffix to end
  rename_data_volumes "$docker_compose_file"

  # Sort volumes alphabetically
  yq --in-place --yaml-output '.volumes = (.volumes | to_entries | sort_by(.key) | from_entries)' "$docker_compose_file"

  # docker-autocompose declares every volume `external`, which `down --volumes`
  # never removes. Let compose own them under their fixed names instead.
  yq --in-place --yaml-output '.volumes |= with_entries(.value = {name: .key})' "$docker_compose_file"
}

rename_file_artifact_volumes() {
  local docker_compose_file="$1"

  mapping_file=$(mktemp)
  yq '.services | to_entries[] | .key as $service | .value.volumes[]? | select(. | type == "string" and contains("files-artifact-expansion")) | split(":") | "\(.[0])|\($service)|\(.[1])"' "$docker_compose_file" | tr -d '"' > "$mapping_file"

  declare -A volume_mapping
  while IFS='|' read -r old_volume service mount_path; do
    if [[ -n "${volume_mapping[$old_volume]:-}" ]]; then
      continue
    fi
    clean_path=$(echo "$mount_path" | sed 's|^/||' | sed 's|/|-|g')
    new_volume="${service}-${clean_path}"
    volume_mapping["$old_volume"]="$new_volume"
  done < "$mapping_file"

  for old_vol in "${!volume_mapping[@]}"; do
    new_vol="${volume_mapping[$old_vol]}"
    yq --in-place --yaml-output \
      --arg old "$old_vol" \
      --arg new "$new_vol" '
            .volumes = (.volumes | to_entries | map(if .key == $old then {key: $new, value: .value} else . end) | from_entries)
        ' "$docker_compose_file"
    sed -i "s|${old_vol}:|${new_vol}:|g" "$docker_compose_file"
  done
  rm -f "$mapping_file"
}

rename_data_volumes() {
  local docker_compose_file="$1"

  for old_vol in $(yq '.volumes | keys | .[] | select(startswith("'${enclave_name}'-data-"))' "$docker_compose_file" | tr -d '"'); do
    new_vol=$(echo "$old_vol" | sed "s/^${enclave_name}-data-/${enclave_name}-/" | sed 's/$/-data/')
    yq --in-place --yaml-output \
      --arg old "$old_vol" \
      --arg new "$new_vol" '
            .volumes = (.volumes | to_entries | map(if .key == $old then {key: $new, value: .value} else . end) | from_entries)
        ' "$docker_compose_file"
    sed -i "s|${old_vol}:|${new_vol}:|g" "$docker_compose_file"
  done
}

add_network_aliases() {
  local docker_compose_file="$1"

  # Static addresses: heimdall validators crash-restart at startup (see
  # configure_service_dependencies), and a restarted container would otherwise
  # get a new IP. cometBFT resolves persistent_peers once and keeps redialing
  # the old IP, so an RPC node that started earlier ends up peerless forever.
  yq --in-place --yaml-output \
    --arg new_network "$enclave_name" \
    --arg enclave_prefix "${enclave_name}-" \
    --arg prefix "$subnet_prefix" '
        if (.services | length) > 240 then error("too many services for a /24 subnet") else . end |
        .services |= (to_entries | sort_by(.key) | to_entries | map(
            .key as $i | .value |
            .value.networks = {
                ($new_network): {
                    aliases: [.key | sub("^" + $enclave_prefix; "")],
                    ipv4_address: ($prefix + "." + (($i + 10) | tostring))
                }
            }
        ) | from_entries)
    ' "$docker_compose_file"
}

configure_service_dependencies() {
  local docker_compose_file="$1"

  # L2: CL (validator) depends on its paired RabbitMQ being healthy.
  # Since heimdall-v2 v0.14.2 the bridge connector returns the AMQP dial error
  # instead of panicking: the REST and gRPC servers shut down but the process
  # stays up, so `restart: unless-stopped` never fires and heimdall stays
  # unhealthy forever. Rabbit's healthcheck is fast, so waiting for it only
  # costs a few seconds.
  #
  # L2: CL (rpc/archive) DOES depend on a validator CL — forces RPCs to start
  # AFTER the validator's container is up, so Docker's embedded DNS has
  # registered every l2-cl-* alias by the time cometBFT on the RPC tries to
  # resolve persistent_peers. Without this, RPC nodes hit "server
  # misbehaving" DNS errors at startup, never retry, and stay peerless
  # forever.
  #
  # We use `service_started` rather than `service_healthy` here: heimdall's
  # first-boot panic (nil-deref in cometbft buildLastCommitInfoFromStore)
  # makes the validator transiently `unhealthy` even though
  # `restart: unless-stopped` heals it within a second or two. With
  # `service_healthy`, `docker compose up` itself aborts the moment the
  # validator goes unhealthy. `service_started` only blocks until the
  # validator container exists; restore.sh's poll loop handles the rest.
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        (.services | keys) as $all_services |
        # Find a reference validator CL (any with a rabbitmq sibling)
        ([$all_services[] | select(test("^" + $enclave_name + "-l2-cl-[0-9]+-") and (test("rabbitmq") | not))
          | (capture("^" + $enclave_name + "-l2-cl-(?<idx>[0-9]+)-")) as $m
          | select($all_services | index($enclave_name + "-l2-cl-" + $m.idx + "-rabbitmq"))
         ] | .[0]) as $ref_validator_cl |
        .services |= with_entries(
            if (.key | test("^" + $enclave_name + "-l2-cl-[0-9]+-")) and (.key | test("rabbitmq") | not) then
                (.key | capture("^" + $enclave_name + "-l2-cl-(?<idx>[0-9]+)-")) as $match |
                ($enclave_name + "-l2-cl-" + $match.idx + "-rabbitmq") as $rmq |
                if ($all_services | index($rmq)) then
                    # Has its own rabbitmq → this is a validator. Wait for it, the
                    # bridge no longer recovers from an early AMQP failure.
                    .value.depends_on = {($rmq): {"condition": "service_healthy"}}
                elif $ref_validator_cl != null and .key != $ref_validator_cl then
                    # No rabbitmq sibling → this is rpc/archive. Keep the
                    # dependency on a validator-CL for DNS warm-up.
                    .value.depends_on = {($ref_validator_cl): {"condition": "service_started"}}
                else . end
            else . end
        )
    ' "$docker_compose_file"

  # L2: EL depends on CL with matching index. Bor talks to heimdall at
  # startup; without this dependency they can hit DNS-misbehaving errors
  # before heimdall registers its alias. Same `service_started` rationale as
  # above — heimdall may transiently flap during first boot, and bor has its
  # own retry loop for heimdall RPC anyway.
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        (.services | keys) as $all_services |
        .services |= with_entries(
            if .key | test("^" + $enclave_name + "-l2-el-[0-9]+-") then
                (.key | capture("^" + $enclave_name + "-l2-el-(?<idx>[0-9]+)-")) as $match |
                ($all_services[] | select((test("^" + $enclave_name + "-l2-cl-" + $match.idx + "-")) and (test("rabbitmq") | not))) as $cl_service |
                .value.depends_on = {($cl_service): {"condition": "service_started"}}
            else . end
        )
    ' "$docker_compose_file"
}

add_health_checks() {
  local docker_compose_file="$1"

  # All probes use start_interval=250ms (Docker 25+) so the first probe fires
  # ~250ms after container start instead of waiting for `interval`. This is
  # the dominant lever for restore time — without it each `depends_on:
  # service_healthy` link in the chain rabbitmq → heimdall → bor burns ~5s
  # of slack on top of actual service boot. 250ms is the sweet spot: fast
  # enough that no link burns measurable slack, slow enough that we don't
  # hammer the JSON-RPC probes on bor during start_period.
  #
  # `interval` is the steady-state probe cadence after the container is
  # already healthy — it does not affect restore. Keep it at 5s for cheap
  # long-running devnets.

  # RabbitMQ health check — /dev/tcp probe (1ms) instead of `rabbitmqctl
  # status` which spins up an Erlang VM each call (~0.9s).
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if .key | test("^" + $enclave_name + "-l2-cl-[0-9]+-rabbitmq") then
                .value.healthcheck = {
                    "test": ["CMD-SHELL", "bash -c \"exec 3<>/dev/tcp/localhost/5672 && exec 3>&-\""],
                    "interval": "5s",
                    "start_interval": "250ms",
                    "timeout": "10s",
                    "retries": 5,
                    "start_period": "10s"
                }
            else . end
        )
    ' "$docker_compose_file"

  # Heimdall health check. The spans endpoint is served from local state, so
  # also require cometBFT to have left blocksync: a peerless node never does.
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if .key | test("^" + $enclave_name + "-l2-cl-[0-9]+-heimdall") then
                .value.healthcheck = {
                    "test": ["CMD-SHELL", "wget --spider -q -T 5 http://localhost:1317/bor/spans/latest && wget -q -T 5 -O - http://localhost:26657/status | grep -Eq \"\\\"catching_up\\\": ?false\""],
                    "interval": "5s",
                    "start_interval": "250ms",
                    "timeout": "10s",
                    "retries": 10,
                    "start_period": "20s"
                }
            else . end
        )
    ' "$docker_compose_file"

  # Bor (L2 EL) health check — bor image ships wget but not curl or bash.
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if (.key | test("^" + $enclave_name + "-l2-el-[0-9]+-")) and (.key | test("bor")) then
                .value.healthcheck = {
                    "test": ["CMD-SHELL", "wget --quiet --timeout=5 --post-data=\"{\\\"method\\\":\\\"eth_blockNumber\\\",\\\"params\\\":[],\\\"id\\\":1,\\\"jsonrpc\\\":\\\"2.0\\\"}\" --header=\"Content-Type: application/json\" --output-document=- http://localhost:8545 | grep -q result"],
                    "interval": "5s",
                    "start_interval": "250ms",
                    "timeout": "10s",
                    "retries": 12,
                    "start_period": "30s"
                }
            else . end
        )
    ' "$docker_compose_file"
}

configure_ports() {
  local docker_compose_file="$1"

  # L1 CL (consensus layer) - beacon API on port 4000 + (index - 1)
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if (.key | test("^" + $enclave_name + "-cl-[0-9]+-")) and (.key | test("-l2-") | not) then
                (.key | capture("^" + $enclave_name + "-cl-(?<idx>[0-9]+)-")) as $match |
                .value.ports = [(($match.idx | tonumber) + 4000 - 1 | tostring) + ":4000"]
            else . end
        )
    ' "$docker_compose_file"

  # L1 EL (execution layer) - JSON-RPC on port 8545 + (index - 1)
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if (.key | test("^" + $enclave_name + "-el-[0-9]+-")) and (.key | test("-l2-") | not) then
                (.key | capture("^" + $enclave_name + "-el-(?<idx>[0-9]+)-")) as $match |
                .value.ports = [(($match.idx | tonumber) + 8545 - 1 | tostring) + ":8545"]
            else . end
        )
    ' "$docker_compose_file"

  # L1 EL via `l1_backend: anvil` - the single `anvil` service stands in for
  # `el-1-geth-lighthouse` and serves the same JSON-RPC on 8545, but its name
  # carries no `-el-N-` segment so the L1 EL block above skips it, leaving the
  # published compose with no host binding for anvil. Bind it to host 8545 to
  # match the geth mapping. anvil and el-1-geth-lighthouse are mutually
  # exclusive (one L1 backend per enclave), so this is a no-op under the
  # ethereum-package backend.
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if .key | test("^" + $enclave_name + "-anvil") then
                .value.ports = ["8545:8545"]
            else . end
        )
    ' "$docker_compose_file"

  # L2 CL (consensus layer) - both the REST API (port 1317) and the cometBFT
  # RPC (port 26657) are mapped to the host. REST is what bridge tests and
  # checkpoint/milestone monitors hit; cometBFT RPC is what the heimdall
  # block-height monitor hits (it parses .result.sync_info.latest_block_height
  # from /status, only available on cometBFT RPC). Each port range is offset
  # by (idx - 1).
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if (.key | test("^" + $enclave_name + "-l2-cl-[0-9]+-")) and (.key | test("rabbitmq") | not) then
                (.key | capture("^" + $enclave_name + "-l2-cl-(?<idx>[0-9]+)-")) as $match |
                .value.ports = [
                    (($match.idx | tonumber) + 1317 - 1 | tostring) + ":1317",
                    (($match.idx | tonumber) + 26657 - 1 | tostring) + ":26657"
                ]
            else . end
        )
    ' "$docker_compose_file"

  # L2 EL (execution layer) - JSON-RPC on port 9545 + (index - 1)
  yq --in-place --yaml-output \
    --arg enclave_name "$enclave_name" '
        .services |= with_entries(
            if .key | test("^" + $enclave_name + "-l2-el-[0-9]+-") then
                (.key | capture("^" + $enclave_name + "-l2-el-(?<idx>[0-9]+)-")) as $match |
                .value.ports = [(($match.idx | tonumber) + 9545 - 1 | tostring) + ":8545"]
            else . end
        )
    ' "$docker_compose_file"
}

# Heimdall RPC/archive containers run init steps (heimdalld init, cp genesis/keys) before heimdalld start.
# These steps fail on a second boot because /tmp/init-data/config/genesis.json already exists.
# After restore, all init outputs already live in /etc/heimdall, so we guard the init prefix on
# whether the restored state file exists. First boot (no state) → init+start; restored boot → start only.
make_heimdall_commands_idempotent() {
  local docker_compose_file="$1"
  yq --in-place --yaml-output '
        .services |= with_entries(
            if (.value.command | type == "array")
               and (.value.command | length == 1)
               and (.value.command[0] | type == "string")
               and (.value.command[0] | test("heimdalld init"))
            then
                (.value.command[0] | capture("(?<start>/usr/local/share/container-proc-manager.sh heimdalld start.*$)").start) as $start_cmd |
                .value.command = [
                    "[ -f /etc/heimdall/data/priv_validator_state.json ] && " + $start_cmd
                    + " || ( " + .value.command[0] + " )"
                ]
            else . end
        )
    ' "$docker_compose_file"
}

# Add restart: unless-stopped to all services, so a container that exits (e.g. a
# heimdall panic at startup) comes back on its own.
add_restart_policy() {
  local docker_compose_file="$1"
  yq --in-place --yaml-output '.services[] |= (.restart = "unless-stopped")' "$docker_compose_file"
}

# Strip the Polygon-private GAR cache prefix from image references.
#
# In CI, .github/actions/kurtosis/setup/add-registry-prefix.py rewrites public
# Docker Hub images in constants.star to point at our private GAR "virtual"
# cache (europe-west2-docker.pkg.dev/prj-polygonlabs-devtools-dev/virtual/...)
# to dodge Docker Hub rate-limiting. docker-autocompose then captures those
# rewritten names from the running enclave, so the compose embedded in the
# published snapshot ends up referencing a registry only Polygon engineers
# can pull from. Strip the prefix here so external consumers of the public
# snapshot get plain Docker Hub coordinates.
#
# Only the GAR `virtual/` prefix is stripped — `public/` GAR images and any
# other registry refs are passed through untouched. ghcr.io images that were
# rewritten upstream lose their original ghcr.io/ prefix in the process and
# would resolve to Docker Hub here; this is fine today because the long-lived
# services captured in the snapshot (bor, heimdall, client-go, lighthouse,
# rabbitmq) all originate on Docker Hub. Revisit if a ghcr.io image becomes
# part of the running set.
strip_private_registry_prefix() {
  local docker_compose_file="$1"
  local gar_prefix="europe-west2-docker.pkg.dev/prj-polygonlabs-devtools-dev/virtual/"
  yq --in-place --yaml-output \
    --arg prefix "$gar_prefix" '
        .services[] |= (
            if (.image | startswith($prefix)) then
                .image |= sub("^" + $prefix; "")
            else
                .
            end
        )
    ' "$docker_compose_file"
}

sanitize_docker_compose() {
  local docker_compose_file="$1"
  configure_networks "$docker_compose_file"
  sanitize_service_names "$docker_compose_file"
  sanitize_volume_names "$docker_compose_file"
  add_network_aliases "$docker_compose_file"
  configure_service_dependencies "$docker_compose_file"
  add_health_checks "$docker_compose_file"
  configure_ports "$docker_compose_file"
  make_heimdall_commands_idempotent "$docker_compose_file"
  add_restart_policy "$docker_compose_file"
  strip_private_registry_prefix "$docker_compose_file"
}

##############################################################################
# MAIN WORKFLOW
##############################################################################

default_enclave_name="pos"
enclave_name=${1:-"$default_enclave_name"}
if [[ -z "$enclave_name" ]]; then
  log_error "Enclave name cannot be empty"
  exit 1
fi
log_info "Using enclave name: $enclave_name"

# Left as a compose variable so a restore can move the /24 if it overlaps a
# local network: POS_DEVNET_SUBNET_PREFIX=10.99.7 ./scripts/snapshot/restore.sh
# shellcheck disable=SC2016
subnet_prefix='${POS_DEVNET_SUBNET_PREFIX:-10.86.42}'

# Rio is active from block 0; wait 32 blocks (2 sprints) before snapshotting.
target_block=32
log_info "Waiting for L2 to reach block $target_block"
wait_for_rpcs_to_reach_block "$enclave_name" "$target_block"

# Extract kurtosis file artifacts that post-restore e2e tests need.
# `kurtosis files inspect` only works on a live enclave, so we have to grab
# them now and ship them inside the snapshot image alongside the volumes and
# compose. Two artifacts are needed:
#   - pos-contract-addresses/contractAddresses.json: every L1/L2 bridge,
#     predicate, and dummy-token address (used by every bridge/withdraw test).
#   - l2-el-genesis/genesis.json: contains config.bor.stateReceiverContract
#     (L2_STATE_RECEIVER_ADDRESS, used by state-sync helpers).
contract_addresses_tmp=$(mktemp)
l2_genesis_tmp=$(mktemp)
anvil_state_tmp=""
trap 'rm -f "$contract_addresses_tmp" "$l2_genesis_tmp" "$anvil_state_tmp"' EXIT
log_info "Extracting kurtosis file artifacts"
# kurtosis files inspect prepends a "File contents:" banner. Strip everything
# before the first '{' and re-format with jq so the output is canonical JSON.
kurtosis files inspect "$enclave_name" pos-contract-addresses contractAddresses.json |
  sed -n '/^{/,$p' | jq . > "$contract_addresses_tmp"
kurtosis files inspect "$enclave_name" l2-el-genesis genesis.json |
  sed -n '/^{/,$p' | jq . > "$l2_genesis_tmp"
log_info "File artifacts extracted (contractAddresses.json: $(wc -c < "$contract_addresses_tmp") bytes, l2-genesis.json: $(wc -c < "$l2_genesis_tmp") bytes)"

stop_tier() {
  local tier_name="$1"
  shift
  local containers=("$@")
  [[ ${#containers[@]} -eq 0 ]] && return
  log_info "Stopping ${tier_name} (${#containers[@]} containers)"
  for c in "${containers[@]}"; do
    docker stop --timeout=120 "$c" &
  done
  wait
  log_info "${tier_name} stopped"
}

mapfile -t all_containers < <(get_enclave_containers "$enclave_name")

l1_containers=()
cl_containers=()
el_containers=()
rabbitmq_containers=()
other_containers=()
for c in "${all_containers[@]}"; do
  case "$c" in
    anvil--* | el-[0-9]*-* | cl-[0-9]*-* | vc-[0-9]*-*) l1_containers+=("$c") ;;
    *l2-cl-*heimdall*) cl_containers+=("$c") ;;
    *l2-el-*) el_containers+=("$c") ;;
    *l2-cl-*rabbitmq*)
      rabbitmq_containers+=("$c")
      other_containers+=("$c")
      ;;
    *) other_containers+=("$c") ;;
  esac
done

# Every L1 <-> heimdall flow (checkpoints, acks, state syncs) runs through
# heimdall's bridge, and a snapshot taken mid-flow restores into a devnet that
# can never finish it (e.g. a checkpoint buffered in heimdall but never
# submitted: on restore it has expired, a new proposal replaces it, the bridge
# still pushes the old one to L1 and the mismatching ack stalls checkpoints).
#
# bor blocks are the only trigger for new checkpoints: the bridge proposes on
# new bor headers, and validators vote NO on any proposal while bor is down.
# In-flight work does not need bor: submitting an approved checkpoint and
# voting on its ack only read heimdall and L1. So stop bor, then let heimdall
# and L1 run until every flow is drained. Nothing can start a new flow after
# that, so the state no longer depends on when each container stops.
wait_for_cross_chain_drain() {
  local enclave_name="$1"

  local cl_api_url root_chain_proxy state_sender l1_rpc_url cl_service
  # Pick the first L2 CL validator regardless of el/cl flavour or archive suffix.
  # `validator` is a `kind`, so the suffix is always `-validator` or `-validator-archive`.
  cl_service=$(docker ps --filter "network=kt-$enclave_name" --format "{{.Names}}" |
    awk -F'--' '{print $1}' |
    grep -E '^l2-cl-[0-9]+-.*-validator(-archive)?$' |
    sort | head -n1)
  if [[ -z "$cl_service" ]]; then
    log_error "No L2 CL validator service found in enclave '$enclave_name'"
    return 1
  fi
  cl_api_url=$(kurtosis port print "$enclave_name" "$cl_service" http)
  # `l1_backend` chooses between a single-node `anvil` service and the
  # ethereum-package's `el-1-geth-lighthouse`. Both expose `rpc`. Probe
  # the anvil name first; only one of the two services exists in any
  # given enclave.
  l1_rpc_url=$(kurtosis port print "$enclave_name" anvil rpc 2> /dev/null ||
    kurtosis port print "$enclave_name" el-1-geth-lighthouse rpc)
  root_chain_proxy=$(jq -r '.root.RootChainProxy' "$contract_addresses_tmp")
  state_sender=$(jq -r '.root.StateSender' "$contract_addresses_tmp")
  # Without a queue to read, the bridge task check below would always pass.
  if [[ ${#rabbitmq_containers[@]} -eq 0 ]]; then
    log_error "No L2 CL rabbitmq container found in enclave '$enclave_name'"
    return 1
  fi
  local queue_counts_dir
  queue_counts_dir=$(mktemp -d)

  # A checkpoint buffered when a no-ack rotates the proposer is orphaned: no
  # bridge submits it, and only a new proposal, which needs bor, replaces it
  # once the buffer time expires. Fail fast when the same checkpoint outlives
  # that by a margin, instead of waiting for the generic timeout.
  local buffer_time_seconds orphan_timeout_seconds="" buffered_since="" previous_buffered_end_block=""
  buffer_time_seconds=$(curl -sf "$cl_api_url/checkpoints/params" 2> /dev/null |
    jq -r '.params.checkpoint_buffer_time // empty | select(test("^[0-9]+s$")) | rtrimstr("s")' || true)
  if [[ -n "$buffer_time_seconds" ]]; then
    orphan_timeout_seconds=$((buffer_time_seconds + 60))
  else
    log_warn "Could not read the checkpoint buffer time, the orphaned checkpoint check is off"
  fi

  # A proposal or ack voted YES in heimdall block N is only applied in block
  # N+1, so a drained reading must still hold a few blocks later.
  local settle_blocks=3
  local timeout_seconds=600 previous_state="" drained_since_height=""
  # Highest record id up to which heimdall holds every state sync. Committed
  # records stay, so each poll only probes the ids above it.
  local committed_state_syncs=0
  local deadline=$((SECONDS + timeout_seconds)) step=0
  while ((SECONDS < deadline)); do
    step=$((step + 1))
    local l1_header_block l1_acks l1_state_syncs heimdall_acks heimdall_state_syncs buffered_end_block queued_tasks height state
    # `currentHeaderBlock()` returns the next-slot id (multiples of
    # ChildChainBlockInterval=10000); divide to get the count of acks on L1.
    l1_header_block=$(cast call --rpc-url "$l1_rpc_url" "$root_chain_proxy" "currentHeaderBlock()(uint256)" 2> /dev/null | awk 'NR==1 {print $1}' || true)
    l1_state_syncs=$(cast call --rpc-url "$l1_rpc_url" "$state_sender" "counter()(uint256)" 2> /dev/null | awk 'NR==1 {print $1}' || true)
    heimdall_acks=$(curl -sf "$cl_api_url/checkpoints/count" 2> /dev/null | jq -r '.ack_count // "0"' || true)
    # Probe each record id: `/clerk/event-records/latest-id` returns L1's
    # StateSender counter, and `/clerk/event-records/count` the highest id
    # heimdall holds, which hides a gap below it. A missing record or a failed
    # read stops the probe, so it can only make the drain wait longer.
    while [[ -n "$l1_state_syncs" ]] && ((committed_state_syncs < l1_state_syncs)) &&
      curl -sf -o /dev/null "$cl_api_url/clerk/event-records/$((committed_state_syncs + 1))" 2> /dev/null; do
      committed_state_syncs=$((committed_state_syncs + 1))
    done
    heimdall_state_syncs=$committed_state_syncs
    # An empty buffer is returned as a zero-value checkpoint.
    buffered_end_block=$(curl -sf "$cl_api_url/checkpoints/buffer" 2> /dev/null | jq -r '.checkpoint.end_block // "0"' || true)
    height=$(curl -sf "$cl_api_url/cosmos/base/tendermint/v1beta1/blocks/latest" 2> /dev/null | jq -r '.block.header.height // empty' || true)
    # Bridge tasks waiting in rabbitmq, including delayed ones (acks are queued
    # with a delay): a task lost with the queue would be lost for good.
    # The worker consumes `machinery_tasks`; `machinery_task` gets a copy of
    # every task that nothing consumes, and `task_*` queues hold task results.
    # Each `rabbitmqctl` call takes about a second, so query them in parallel.
    rm -f "$queue_counts_dir"/*
    # A failed call leaves no count file behind.
    for c in "${rabbitmq_containers[@]}"; do
      (
        queues=$(docker exec "$c" rabbitmqctl list_queues --quiet --no-table-headers name messages 2> /dev/null) &&
          awk '$1 == "machinery_tasks" || $1 ~ /^delay\./ {s += $2} END {print s + 0}' <<< "$queues" > "$queue_counts_dir/$c"
      ) &
    done
    wait
    queued_tasks=0
    for c in "${rabbitmq_containers[@]}"; do
      local n
      n=$(cat "$queue_counts_dir/$c" 2> /dev/null || true)
      if [[ -z "$n" ]]; then
        queued_tasks=""
        break
      fi
      queued_tasks=$((queued_tasks + n))
    done
    # A failed read must not pass for an idle value.
    if [[ -z "$l1_header_block" || -z "$l1_state_syncs" || -z "$heimdall_acks" || -z "$heimdall_state_syncs" || -z "$buffered_end_block" || -z "$height" || -z "$queued_tasks" ]]; then
      log_info "Drain check ${step}: read failed, retrying"
      drained_since_height=""
      sleep 1
      continue
    fi
    l1_acks=$((l1_header_block / 10000))

    if [[ "$buffered_end_block" == "0" ]]; then
      buffered_since=""
    elif [[ "$buffered_end_block" != "$previous_buffered_end_block" ]]; then
      buffered_since=$SECONDS
    fi
    previous_buffered_end_block=$buffered_end_block
    if [[ -n "$orphan_timeout_seconds" && -n "$buffered_since" ]] &&
      ((SECONDS - buffered_since > orphan_timeout_seconds)); then
      rm -r "$queue_counts_dir"
      log_error "Orphaned buffered checkpoint: end_block=${buffered_end_block} stayed buffered for more than ${orphan_timeout_seconds}s (buffer time ${buffer_time_seconds}s + 60s) with bor stopped, so no new proposal can replace it"
      return 1
    fi

    state="L1 acks=${l1_acks}, heimdall ack_count=${heimdall_acks}, buffered end_block=${buffered_end_block}, L1 state syncs=${l1_state_syncs}, heimdall state syncs=${heimdall_state_syncs}, queued bridge tasks=${queued_tasks}"
    if [[ "$state" != "$previous_state" ]]; then
      log_info "Drain check ${step} (heimdall height ${height}): ${state}"
      previous_state="$state"
      drained_since_height=""
    fi
    if [[ "$heimdall_acks" -ge 1 && "$heimdall_acks" == "$l1_acks" && "$buffered_end_block" == "0" &&
      "$heimdall_state_syncs" == "$l1_state_syncs" && "$queued_tasks" == "0" ]]; then
      drained_since_height=${drained_since_height:-$height}
      if [[ "$((height - drained_since_height))" -ge "$settle_blocks" ]]; then
        log_info "Cross-chain flows drained and stable for ${settle_blocks} heimdall blocks (${state})"
        drained_l1_acks="$l1_acks"
        rm -r "$queue_counts_dir"
        return 0
      fi
    else
      drained_since_height=""
    fi
    sleep 1
  done
  rm -r "$queue_counts_dir"
  log_error "Cross-chain flows did not drain within ${timeout_seconds}s"
  return 1
}

stop_tier "L2 EL (bor)" "${el_containers[@]}"
log_info "Waiting for cross-chain flows to drain"
wait_for_cross_chain_drain "$enclave_name"

# Persist the anvil L1 backend's post-deploy state into the snapshot. anvil
# boots `--load-state /opt/anvil/genesis.json --dump-state /tmp/state_dump.json`
# (src/l1/anvil.star): /tmp is not captured, AND anvil writes that dump only on
# SIGINT (not the SIGTERM the stop sequence below sends) — so without
# intervention the deployed L1 contracts and checkpoint state are lost on
# restore and the restored devnet comes up on bare genesis. Capture the live
# state via the `anvil_dumpState` RPC and bake it into the snapshot IMAGE as
# /anvil-state.hex (the same image-file bake contractAddresses.json uses — a
# `docker cp` into the live /opt/anvil files-artifact volume does NOT survive
# volume capture). restore.sh replays it via `anvil_loadState`. Captured after
# the drain so it's consistent with heimdall's acked checkpoints. No-op under
# the ethereum-package L1 backend, which has no anvil service.
anvil_rpc_url=$(kurtosis port print "$enclave_name" anvil rpc 2> /dev/null || true)
if [[ -n "$anvil_rpc_url" ]]; then
  log_info "Capturing anvil L1 state via ${anvil_rpc_url} (anvil_dumpState)"
  anvil_state_tmp=$(mktemp)
  # `jq -j` (not -r): emit the hex with NO trailing newline. restore.sh splices
  # the file contents straight into a JSON string, so a trailing newline would
  # produce an invalid anvil_loadState request body.
  curl -fsSL -X POST -H 'Content-Type: application/json' \
    --data '{"jsonrpc":"2.0","method":"anvil_dumpState","params":[],"id":1}' \
    "$anvil_rpc_url" | jq -j '.result // empty' > "$anvil_state_tmp"
  if [[ "$(wc -c < "$anvil_state_tmp")" -lt 100 ]]; then
    log_error "anvil_dumpState returned an unexpectedly short result ($(wc -c < "$anvil_state_tmp") bytes)"
    exit 1
  fi
  log_info "Captured $(wc -c < "$anvil_state_tmp") bytes of anvil state for /anvil-state.hex"
  # The dump, not the container stop, freezes the restored L1: an ack mined
  # since the drain would reach heimdall but be missing from the dump.
  root_chain_proxy=$(jq -r '.root.RootChainProxy' "$contract_addresses_tmp")
  l1_header_block_after_dump=$(cast call --rpc-url "$anvil_rpc_url" "$root_chain_proxy" "currentHeaderBlock()(uint256)" | awk '{print $1}')
  if [[ "$((l1_header_block_after_dump / 10000))" != "$drained_l1_acks" ]]; then
    log_error "A checkpoint ack landed on L1 during the anvil state dump (acks: ${drained_l1_acks} -> $((l1_header_block_after_dump / 10000)))"
    exit 1
  fi
fi

# Flows are drained and bor is down, so nothing can change cross-chain state
# any more: the stop order no longer matters for consistency. heimdall still
# goes before rabbitmq, which it panics without.
stop_tier "L1" "${l1_containers[@]}"
stop_tier "L2 CL (heimdall)" "${cl_containers[@]}"
stop_tier "remaining containers" "${other_containers[@]}"
log_info "All containers stopped"

# `kurtosis enclave stop` takes a few seconds per service, even when its container is
# already stopped. Stop what is left of the enclave at once instead. Select it by label:
# the network also holds the reverse proxy, which every enclave shares.
log_info "Stopping the kurtosis enclave"
enclave_uuid=$(kurtosis enclave inspect "$enclave_name" --full-uuids | awk '/^UUID:/ {print $2}')
docker ps --quiet --filter "label=com.kurtosistech.enclave-id=${enclave_uuid:?}" | xargs -r docker stop --timeout=0 > /dev/null
log_info "Kurtosis enclave stopped"

# Create a temporary directory to store snapshot data
tmp_dir=$(mktemp -d)
log_info "Created temporary directory: $tmp_dir"

log_info "Backing up docker volumes"
volume_folder_path="$tmp_dir/volumes"
backup_docker_volumes "$enclave_name" "$volume_folder_path"
log_info "Backups completed"

# Move the previously-extracted file artifacts into the snapshot tree.
mv "$contract_addresses_tmp" "$tmp_dir/contractAddresses.json"
mv "$l2_genesis_tmp" "$tmp_dir/l2-genesis.json"
# Stage the captured anvil state (anvil backend only) for baking into the image.
if [[ -n "$anvil_state_tmp" ]]; then
  mv "$anvil_state_tmp" "$tmp_dir/anvil-state.hex"
fi

log_info "Generating docker-compose"
docker_compose_file_path="$tmp_dir/docker-compose.yaml"
generate_docker_compose "$enclave_name" "$docker_compose_file_path"
sanitize_docker_compose "$docker_compose_file_path"
log_info "Docker-compose generated and sanitized"

log_info "Packaging snapshot into docker image"
# Create a Dockerfile
pushd "$tmp_dir"
cat > "Dockerfile" << 'EOF'
FROM scratch
COPY volumes/*.tar.zst /volumes/
COPY docker-compose.yaml /docker-compose.yaml
COPY contractAddresses.json /contractAddresses.json
COPY l2-genesis.json /l2-genesis.json
EOF
# Bake the captured anvil L1 state (anvil backend only) so restore.sh can
# replay it; absent under the ethereum-package backend.
if [[ -f "anvil-state.hex" ]]; then
  echo "COPY anvil-state.hex /anvil-state.hex" >> "Dockerfile"
fi
# Build the docker image
image_name="pos-devnet"
docker build --tag "$image_name" .
popd
log_info "Snapshot image built: $image_name"

log_info "Cleaning up temporary folder"
rm -rf "$tmp_dir"
log_info "Temporary folder cleaned up"
