#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

source "${ROOT_DIR}/scripts/lib_whisper_bundle.sh"

APP_DISPLAY_NAME="${APP_DISPLAY_NAME:-6adaddyFnDictation}"
APP_BINARY_NAME="${APP_BINARY_NAME:-SixadaddyFnDictation}"
BUNDLE_ID="${SIXADADDY_BUNDLE_ID:-${BUNDLE_ID:-so.6adaddy.local.6adaddyFnDictation}}"
VERSION="${RELEASE_VERSION:-${VERSION:-1.0.0}}"
BUILD_CONFIGURATION="${BUILD_CONFIGURATION:-release}"
DIST_DIR="${DIST_DIR:-${ROOT_DIR}/dist}"
APP_PATH="${APP_PATH:-${DIST_DIR}/${APP_DISPLAY_NAME}.app}"

CONTENTS_PATH="${APP_PATH}/Contents"
MACOS_PATH="${CONTENTS_PATH}/MacOS"
RESOURCES_PATH="${CONTENTS_PATH}/Resources"

resolve_signing_identity() {
  if [[ -n "${SIXADADDY_CODESIGN_IDENTITY:-}" ]]; then
    echo "${SIXADADDY_CODESIGN_IDENTITY}"
    return 0
  fi
  if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    echo "${SIGN_IDENTITY}"
    return 0
  fi

  local sha
  sha="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Developer ID Application/ {print $2; exit}')"
  if [[ -n "${sha}" ]]; then
    echo "${sha}"
    return 0
  fi

  return 1
}

sign_app_bundle() {
  local identity="${1:-}"
  local nested_sign_identity="${identity:-"-"}"
  local requirements
  requirements="designated => identifier \"${BUNDLE_ID}\""

  if [[ -x "${MACOS_PATH}/whisper-cli" ]]; then
    codesign --force --sign "${nested_sign_identity}" "${MACOS_PATH}/whisper-cli"
  fi
  if [[ -d "${CONTENTS_PATH}/lib" ]]; then
    shopt -s nullglob
    for dylib in "${CONTENTS_PATH}/lib/"*.dylib; do
      codesign --force --sign "${nested_sign_identity}" "${dylib}"
    done
    shopt -u nullglob
  fi

  if [[ -n "${identity}" ]]; then
    echo "[sign] Signing app with identity: ${identity}"
    codesign --force --sign "${identity}" "${MACOS_PATH}/${APP_BINARY_NAME}"
    codesign --force --sign "${identity}" --options runtime "${APP_PATH}"
  else
    echo "[sign] No signing identity provided; using ad-hoc signature."
    printf '%s\n' "${requirements}" | codesign --force --sign - \
      --identifier "${BUNDLE_ID}" \
      -r - \
      "${APP_PATH}"
  fi

  codesign --verify --deep --strict --verbose=2 "${APP_PATH}"
}

copy_optional_icon() {
  local icon_candidates=(
    "${ROOT_DIR}/Sources/SixadaddyFnDictation/Resources/AppIcon.icns"
    "${ROOT_DIR}/assets/AppIcon.icns"
  )

  for icon_path in "${icon_candidates[@]}"; do
    if [[ -f "${icon_path}" ]]; then
      cp "${icon_path}" "${RESOURCES_PATH}/AppIcon.icns"
      echo "[bundle] App icon copied from ${icon_path}"
      return 0
    fi
  done

  echo "[bundle] App icon not found (AppIcon.icns). Using default macOS app icon."
  return 1
}

echo "[build] Building ${APP_BINARY_NAME} (${BUILD_CONFIGURATION})..."
swift build -c "${BUILD_CONFIGURATION}"

BIN_DIR="$(swift build -c "${BUILD_CONFIGURATION}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_BINARY_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
  echo "[error] Built binary not found: ${BIN_PATH}" >&2
  exit 1
fi

echo "[bundle] Creating app bundle at ${APP_PATH}"
mkdir -p "${DIST_DIR}"
rm -rf "${APP_PATH}"
mkdir -p "${MACOS_PATH}" "${RESOURCES_PATH}"
cp "${BIN_PATH}" "${MACOS_PATH}/${APP_BINARY_NAME}"
chmod +x "${MACOS_PATH}/${APP_BINARY_NAME}"

shopt -s nullglob
for bundle in "${BIN_DIR}/${APP_BINARY_NAME}"_*.bundle; do
  ditto "${bundle}" "${RESOURCES_PATH}/$(basename "${bundle}")"
  echo "[bundle] Resource bundle copied: $(basename "${bundle}")"
done
shopt -u nullglob

s6d_bundle_whisper_runtime "${MACOS_PATH}" "${CONTENTS_PATH}"

ICON_KEY_BLOCK=""
if copy_optional_icon; then
  ICON_KEY_BLOCK=$(cat <<'ICON'
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
ICON
)
fi

cat > "${CONTENTS_PATH}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_BINARY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>음성을 텍스트로 변환하기 위해 마이크 접근이 필요합니다.</string>
${ICON_KEY_BLOCK}
</dict>
</plist>
PLIST

SIGN_IDENTITY="$(resolve_signing_identity || true)"
sign_app_bundle "${SIGN_IDENTITY}"

echo "[done] App bundle created: ${APP_PATH}"
if [[ -n "${SIGN_IDENTITY}" ]]; then
  echo "[done] Signed with identity: ${SIGN_IDENTITY}"
else
  echo "[done] Signed ad-hoc (no notarization-ready identity)."
fi
