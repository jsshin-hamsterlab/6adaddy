#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_DISPLAY_NAME="${APP_DISPLAY_NAME:-6adaddyFnDictation}"
DIST_DIR="${DIST_DIR:-${ROOT_DIR}/dist}"
APP_PATH="${DIST_DIR}/${APP_DISPLAY_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_DISPLAY_NAME}-macos-arm64.dmg"
SHA256_PATH="${DIST_DIR}/SHA256SUMS.txt"

infer_version() {
  if [[ -n "${RELEASE_VERSION:-}" ]]; then
    echo "${RELEASE_VERSION}"
    return 0
  fi

  if [[ -n "${GITHUB_REF_NAME:-}" ]]; then
    echo "${GITHUB_REF_NAME#v}"
    return 0
  fi

  if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    local tag
    tag="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    if [[ -n "${tag}" ]]; then
      echo "${tag#v}"
      return 0
    fi
  fi

  echo "1.0.0"
}

resolve_signing_identity() {
  if [[ -n "${SIXADADDY_CODESIGN_IDENTITY:-}" ]]; then
    echo "${SIXADADDY_CODESIGN_IDENTITY}"
    return 0
  fi
  if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    echo "${SIGN_IDENTITY}"
    return 0
  fi
  return 1
}

notarize_dmg_if_possible() {
  local dmg_path="${1}"
  local sign_identity="${2:-}"
  local apple_id="${APPLE_ID:-}"
  local app_password="${APPLE_APP_PASSWORD:-${APP_PASSWORD:-}}"
  local team_id="${APPLE_TEAM_ID:-${TEAM_ID:-}}"

  if [[ -z "${sign_identity}" ]]; then
    echo "[notary] Signing identity not configured; skipping notarization."
    return 0
  fi

  if [[ -z "${apple_id}" || -z "${app_password}" || -z "${team_id}" ]]; then
    echo "[notary] APPLE_ID / APPLE_APP_PASSWORD / APPLE_TEAM_ID not fully configured; skipping notarization."
    return 0
  fi

  if ! xcrun --find notarytool >/dev/null 2>&1; then
    echo "[notary] notarytool not found; skipping notarization."
    return 0
  fi

  echo "[notary] Submitting DMG for notarization..."
  xcrun notarytool submit "${dmg_path}" \
    --apple-id "${apple_id}" \
    --password "${app_password}" \
    --team-id "${team_id}" \
    --wait

  echo "[notary] Stapling notarization ticket..."
  xcrun stapler staple "${dmg_path}"
}

VERSION="$(infer_version)"

echo "[release] Building release artifacts for version ${VERSION}"
RELEASE_VERSION="${VERSION}" ./scripts/build_release_app.sh
./scripts/package_dmg.sh

SIGN_IDENTITY="$(resolve_signing_identity || true)"
if [[ -n "${SIGN_IDENTITY}" ]]; then
  echo "[sign] Signing DMG with identity: ${SIGN_IDENTITY}"
  codesign --force --sign "${SIGN_IDENTITY}" "${DMG_PATH}"
  codesign --verify --verbose=2 "${DMG_PATH}"
else
  echo "[sign] No identity provided. DMG will remain unsigned."
fi

notarize_dmg_if_possible "${DMG_PATH}" "${SIGN_IDENTITY}"

(
  cd "${DIST_DIR}"
  shasum -a 256 "$(basename "${DMG_PATH}")" > "$(basename "${SHA256_PATH}")"
)

echo "[done] Release artifacts"
echo "  App: ${APP_PATH}"
echo "  DMG: ${DMG_PATH}"
echo "  SHA256: ${SHA256_PATH}"
