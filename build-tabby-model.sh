#!/usr/bin/env bash
# Builds the code-completion model for the tabby-llama container.
#
# There is no official Q4 build of the Qwen2.5-Coder-1.5B base model, so this downloads
# the pinned Q8 build, verifies it, quantizes it to Q4_K_M (~1.4x faster on CPU) and
# removes the Q8 again. Skips the work when the model already exists, unless --force.

set -euo pipefail

VOLUME="tabby-models"
REPO="ggml-org/Qwen2.5-Coder-1.5B-Q8_0-GGUF"
REVISION="8be1b8a895a84beea772817caaa71eba6b6e0d07"
SOURCE_FILE="qwen2.5-coder-1.5b-q8_0.gguf"
SOURCE_SHA256="29871c94d15727a6e243f79a37113d4ae625a6215b5e800bf41a23af2da32832"
TARGET_FILE="qwen2.5-coder-1.5b-q4_k_m.gguf"
TOOLS_IMAGE="ghcr.io/ggml-org/llama.cpp:full"

force=false
case "${1:-}" in
  --force) force=true ;;
  "") ;;
  *)
    echo "Usage: $0 [--force]" >&2
    exit 2
    ;;
esac

podman volume exists "$VOLUME" || podman volume create "$VOLUME" >/dev/null
models_dir="$(podman volume inspect --format '{{.Mountpoint}}' "$VOLUME")"

if [[ -s "$models_dir/$TARGET_FILE" && "$force" == false ]]; then
  echo "Tabby model already present ($TARGET_FILE), skipping build."
  exit 0
fi

# Hidden temp names: never picked up as a model, cleaned up on any exit.
source_tmp=".$SOURCE_FILE.download"
target_tmp=".$TARGET_FILE.tmp"
log_file="$(mktemp)"
trap 'rm -f "$models_dir/$source_tmp" "$models_dir/$target_tmp" "$log_file"' EXIT

echo "Downloading $SOURCE_FILE (~1.6 GB)..."
curl --fail --location --retry 3 --progress-bar \
  --output "$models_dir/$source_tmp" \
  "https://huggingface.co/$REPO/resolve/$REVISION/$SOURCE_FILE"

echo "Verifying checksum..."
echo "$SOURCE_SHA256  $models_dir/$source_tmp" | sha256sum --check --quiet -

echo "Quantizing to Q4_K_M..."
if ! podman run --rm --volume "$VOLUME:/models" --entrypoint /app/llama-quantize "$TOOLS_IMAGE" \
  --allow-requantize "/models/$source_tmp" "/models/$target_tmp" Q4_K_M >"$log_file" 2>&1; then
  tail -n 20 "$log_file" >&2
  echo "Quantizing failed." >&2
  exit 1
fi

# Atomic swap: a running tabby-llama keeps using the old file until it restarts.
mv "$models_dir/$target_tmp" "$models_dir/$TARGET_FILE"
echo "Tabby model ready: $TARGET_FILE"
