#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_DISPLAY_NAME="${APP_DISPLAY_NAME:-6adaddyFnDictation}"
DIST_DIR="${DIST_DIR:-${ROOT_DIR}/dist}"
APP_PATH="${APP_PATH:-${DIST_DIR}/${APP_DISPLAY_NAME}.app}"
DMG_NAME="${DMG_NAME:-${APP_DISPLAY_NAME}-macos-arm64.dmg}"
DMG_PATH="${DMG_PATH:-${DIST_DIR}/${DMG_NAME}}"
VOLUME_NAME="${VOLUME_NAME:-${APP_DISPLAY_NAME}}"

if [[ ! -d "${APP_PATH}" ]]; then
  echo "[error] App bundle not found: ${APP_PATH}" >&2
  echo "        Run ./scripts/build_release_app.sh first." >&2
  exit 1
fi

mkdir -p "${DIST_DIR}"
rm -f "${DMG_PATH}"

STAGING_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "${STAGING_DIR}"
}
trap cleanup EXIT

cp -R "${APP_PATH}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "[dmg] Creating ${DMG_PATH}"
hdiutil create \
  -volname "${VOLUME_NAME}" \
  -srcfolder "${STAGING_DIR}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}" >/dev/null

echo "[done] DMG packaged: ${DMG_PATH}"
