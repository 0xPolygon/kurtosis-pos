#!/usr/bin/env bash
# Tests save-images.sh with a fake docker: a clean save, a failing docker save and an unknown image.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/repo/.github/actions/kurtosis/setup" "$work/tmp"
cp "$script/images.txt" "$work/repo/.github/actions/kurtosis/setup/images.txt"
printf '%s\n' registry.example/a:1 registry.example/b:1 > "$work/repo/modified-images.txt"
printf '%s\n' gar.example/public/c:1 > "$work/repo/gar-images.txt"

# Both names of one line share an ID, so they must end up in one tar.
cat > "$work/bin/docker" << 'EOF'
#!/usr/bin/env bash
case "$1" in
image)
  [[ -n "${FAKE_NO_ID:-}" && "${!#}" == registry.example/b:1 ]] && exit 0
  echo "sha256:$(printf '%s' "${!#}" | md5sum | cut -c1-12)"
  ;;
save)
  [[ -n "${FAKE_SAVE_FAILS:-}" ]] && {
    echo "no space left on device" >&2
    exit 1
  }
  echo saved >"${!#}"
  ;;
esac
EOF
chmod +x "$work/bin/docker"

run() {
  (cd "$work/repo" && env "$@" PATH="$work/bin:$PATH" CACHE_FOLDER="$work/out" RUNNER_TEMP="$work/tmp" \
    bash "$script/save-images.sh" > "$work/log" 2>&1)
}

fail() {
  echo "FAIL: $1"
  cat "$work/log"
  exit 1
}

run X=1 || fail "a clean save must succeed"
expected=$(($(grep -cvE '^\s*(#|$)' "$work/repo/.github/actions/kurtosis/setup/images.txt") + 3))
count=$(find "$work/out" -name '*.tar' | wc -l)
[[ "$count" -eq "$expected" ]] || fail "expected $expected tars, got $count"

run FAKE_SAVE_FAILS=1 && fail "a failing docker save must fail the script"
grep -q "docker save failed" "$work/log" || fail "the failing save must say so"

run FAKE_NO_ID=1 && fail "an unknown image must fail the script"
grep -q "No image ID for registry.example/b:1" "$work/log" || fail "the unknown image must be named"

echo "ok"
