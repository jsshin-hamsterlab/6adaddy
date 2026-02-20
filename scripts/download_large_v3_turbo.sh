#!/usr/bin/env bash
set -euo pipefail

MODEL_DIR="${HOME}/Library/Application Support/6adaddyFnDictation/models"
mkdir -p "${MODEL_DIR}"

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "${TMP_DIR}"; }
trap cleanup EXIT

echo "[setup] Cloning whisper.cpp helper scripts..."
git clone --depth=1 https://github.com/ggml-org/whisper.cpp.git "${TMP_DIR}/whisper.cpp"

pushd "${TMP_DIR}/whisper.cpp/models" >/dev/null
echo "[setup] Downloading ggml-large-v3-turbo..."
./download-ggml-model.sh large-v3-turbo
popd >/dev/null

cp "${TMP_DIR}/whisper.cpp/models/ggml-large-v3-turbo.bin" "${MODEL_DIR}/ggml-large-v3-turbo.bin"

echo "[done] Model saved to:"
echo "  ${MODEL_DIR}/ggml-large-v3-turbo.bin"
