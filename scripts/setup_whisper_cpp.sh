#!/usr/bin/env bash
set -euo pipefail

echo "[setup] Installing whisper.cpp (Homebrew)..."
if ! command -v brew >/dev/null 2>&1; then
  echo "[error] Homebrew is required. Install from https://brew.sh"
  exit 1
fi

brew install whisper-cpp

echo "[done] whisper-cli path:"
command -v whisper-cli
