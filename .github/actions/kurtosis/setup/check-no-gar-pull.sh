#!/usr/bin/env bash
# Fails if the docker pull events recorded in $PULLS_LOG name an image of Google Artifact Registry.
# The log comes from `docker events --filter event=pull --format '{{.Actor.ID}}'`, started before the
# setup action: with a cache hit every image is loaded, so nothing is pulled from GAR, by the setup
# action or by `kurtosis run`.
set -euo pipefail

: "${PULLS_LOG:?}"

# EXPECT_PULLS=1 proves the recorder works: a job that deploys pulls ghcr.io images, so a log
# without one means the recorder saw nothing. The recorder's stderr goes to another file, so an error
# line of a failed start cannot fill the log.
if [[ -n "${EXPECT_PULLS:-}" ]] && ! grep -q '^ghcr\.io/' "$PULLS_LOG"; then
  echo "::error::No ghcr.io pull recorded, the recorder is not working"
  exit 1
fi

echo "Images pulled:"
cat "$PULLS_LOG"

if gar="$(grep -E '[a-z0-9-]+-docker\.pkg\.dev/' "$PULLS_LOG")"; then
  echo "::error::Images were pulled from GAR despite the cache hit:"
  echo "$gar"
  exit 1
fi
echo "No image pulled from GAR"
