#!/usr/bin/env bash
# Saves exactly the images of modified-images.txt, gar-images.txt and images.txt into $CACHE_FOLDER, one tar per
# image ID. Consumer-built images and the leftovers of a fallback restore never get in: the folder
# is emptied first because a fallback restore filled it. Fails if any image or any save fails.
# Run from the kurtosis-pos checkout, after the images are pulled.
set -euo pipefail

: "${CACHE_FOLDER:?}" "${RUNNER_TEMP:?}"

rm -rf "$CACHE_FOLDER"
mkdir -p "$CACHE_FOLDER"

# "<image id> <image>" lines, one image per line, failing on an unknown image.
: > "$RUNNER_TEMP/image-ids.txt"
while IFS= read -r image; do
  id="$(docker image inspect --format '{{.Id}}' "$image")"
  [[ -n "$id" ]] || {
    echo "::error::No image ID for $image"
    exit 1
  }
  echo "$id $image" >> "$RUNNER_TEMP/image-ids.txt"
done < <({
  cat modified-images.txt gar-images.txt
  awk '!/^[[:space:]]*(#|$)/ {print ($2 != "" ? $2 : $1)}' .github/actions/kurtosis/setup/images.txt
} | sort -u)

pids=()
while read -r id refs; do
  read -ra tags <<< "$refs"
  docker save "${tags[@]}" -o "$CACHE_FOLDER/${id#sha256:}.tar" &
  pids+=("$!")
done < <(awk '{tags[$1] = tags[$1] " " $2} END {for (id in tags) print id tags[id]}' "$RUNNER_TEMP/image-ids.txt")

# A plain `wait` returns 0 whatever the children return.
for pid in "${pids[@]}"; do
  wait "$pid" || {
    echo "::error::docker save failed"
    exit 1
  }
done

echo "Size: $(du -sh "$CACHE_FOLDER" | awk '{print $1}')"
echo "Number of images: $(find "$CACHE_FOLDER" -maxdepth 1 -name '*.tar' | wc -l)"
