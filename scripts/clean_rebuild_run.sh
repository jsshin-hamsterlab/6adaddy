#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CLEAN_ONLY=false
WITH_DERIVED_DATA=false
CLEAN_SIBLINGS=true

usage() {
  cat <<USAGE
Usage: ./scripts/clean_rebuild_run.sh [options]

Options:
  --clean-only         Clean caches only (do not build/run app)
  --with-derived-data  Also remove Xcode DerivedData for this project
  --no-sibling-clean   Do not clean sibling Swift workspaces
  -h, --help           Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --clean-only)
      CLEAN_ONLY=true
      ;;
    --with-derived-data)
      WITH_DERIVED_DATA=true
      ;;
    --no-sibling-clean)
      CLEAN_SIBLINGS=false
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[error] Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
  shift
done

echo "[fix] Workspace: ${ROOT_DIR}"

echo "[fix] Clearing local SwiftPM build cache (.build)"
rm -rf .build

echo "[fix] Resetting SwiftPM checkout/cache state"
swift package reset || true

if [[ "${CLEAN_SIBLINGS}" == "true" ]]; then
  PARENT_DIR="$(dirname "$ROOT_DIR")"
  while IFS= read -r sibling; do
    [[ "$sibling" == "$ROOT_DIR" ]] && continue
    if [[ -d "$sibling/.build" ]]; then
      echo "[fix] Removing sibling cache: $sibling/.build"
      rm -rf "$sibling/.build"
    fi
  done < <(
    find "$PARENT_DIR" -mindepth 1 -maxdepth 1 -type d \
      -exec test -f "{}/Package.swift" \; \
      -print
  )
fi

if [[ "${WITH_DERIVED_DATA}" == "true" ]]; then
  echo "[fix] Removing Xcode DerivedData (SixadaddyFnDictation)"
  rm -rf "$HOME/Library/Developer/Xcode/DerivedData/SixadaddyFnDictation-"*
fi

if [[ "${CLEAN_ONLY}" == "true" ]]; then
  echo "[done] Cache cleanup complete."
  exit 0
fi

echo "[fix] Building with module-cache env vars disabled"
env -u SWIFT_BUILD_DIR \
    -u SWIFTPM_MODULECACHE_OVERRIDE \
    -u CLANG_MODULE_CACHE_PATH \
    swift build

echo "[fix] Rebuilding and launching app bundle"
env -u SWIFT_BUILD_DIR \
    -u SWIFTPM_MODULECACHE_OVERRIDE \
    -u CLANG_MODULE_CACHE_PATH \
    ./scripts/run_app_bundle.sh --rebuild

echo "[done] Completed."
echo "      If your shell exported module-cache vars, clear once with:"
echo "      unset SWIFT_BUILD_DIR SWIFTPM_MODULECACHE_OVERRIDE CLANG_MODULE_CACHE_PATH"
