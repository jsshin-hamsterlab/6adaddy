#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

source "${ROOT_DIR}/scripts/lib_whisper_bundle.sh"

REBUILD="${1:-}"

APP_DISPLAY_NAME="6adaddyFnDictation"
APP_BINARY_NAME="SixadaddyFnDictation"
BUNDLE_ID="${SIXADADDY_BUNDLE_ID:-so.6adaddy.local.6adaddyFnDictation}"

# For stable TCC permissions, keep the app in a stable location.
# Default: /Applications/6adaddyFnDictation.app (fallback: ~/Applications)
if [[ -n "${SIXADADDY_APP_INSTALL_DIR:-}" ]]; then
  INSTALL_DIR="${SIXADADDY_APP_INSTALL_DIR}"
elif [[ -d "/Applications" && -w "/Applications" ]]; then
  INSTALL_DIR="/Applications"
else
  INSTALL_DIR="$HOME/Applications"
fi
APP_PATH="${SIXADADDY_APP_PATH:-${INSTALL_DIR}/${APP_DISPLAY_NAME}.app}"

DEFAULT_DEV_CERT_NAME="${SIXADADDY_DEV_CERT_NAME:-6adaddyFnDictation Dev}"

CONTENTS_PATH="${APP_PATH}/Contents"
MACOS_PATH="${CONTENTS_PATH}/MacOS"
RESOURCES_PATH="${CONTENTS_PATH}/Resources"
ICON_SOURCE_PATH="${ROOT_DIR}/Sources/SixadaddyFnDictation/Resources/AppIcon.icns"

resolve_signing_identity() {
  if [[ -n "${SIXADADDY_CODESIGN_IDENTITY:-}" ]]; then
    echo "${SIXADADDY_CODESIGN_IDENTITY}"
    return 0
  fi

  # Prefer Apple-issued identities if present (stable designated requirement; no cdhash).
  local sha
  sha="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')"
  if [[ -n "${sha}" ]]; then
    echo "${sha}"
    return 0
  fi

  sha="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Developer ID Application/ {print $2; exit}')"
  if [[ -n "${sha}" ]]; then
    echo "${sha}"
    return 0
  fi

  sha="$(security find-identity -v -p codesigning 2>/dev/null | awk -v n="${DEFAULT_DEV_CERT_NAME}" '$0 ~ n {print $2; exit}')"
  if [[ -n "${sha}" ]]; then
    echo "${sha}"
    return 0
  fi

  return 1
}

sign_app() {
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
    echo "[sign] Signing with identity: ${identity}"
    # Sign inner binary first, then the .app bundle.
    codesign --force --sign "${identity}" "${MACOS_PATH}/${APP_BINARY_NAME}"
    codesign --force --sign "${identity}" "${APP_PATH}"
  else
    echo "[sign] No code signing identity found. Falling back to ad-hoc signature with a stable designated requirement."
    echo "       (This prevents TCC permissions from binding to a changing cdhash during development.)"
    # NOTE: codesign's -r argument is ambiguous (file path vs source). The most
    # reliable way is to pass requirement source via stdin with "-r -".
    printf '%s\n' "${requirements}" | codesign --force --sign - \
      --identifier "${BUNDLE_ID}" \
      -r - \
      "${APP_PATH}"
  fi

  echo "[sign] Verifying signature..."
  codesign --verify --deep --strict --verbose=2 "${APP_PATH}"
  echo "[sign] Designated requirement:"
  codesign -d -r- "${APP_PATH}" 2>&1 | sed -n '1,3p'
}

echo "[prep] Stopping existing ${APP_DISPLAY_NAME} instances..."
pkill -x "${APP_BINARY_NAME}" || true

if [[ "${REBUILD}" == "--rebuild" || ! -d "${APP_PATH}" ]]; then
  echo "[build] Building debug binary..."
  swift build

  BIN_DIR="$(swift build --show-bin-path)"
  BIN_PATH="${BIN_DIR}/${APP_BINARY_NAME}"

  echo "[bundle] Creating app bundle at ${APP_PATH}"
  mkdir -p "${INSTALL_DIR}"
  rm -rf "${APP_PATH}"
  mkdir -p "${MACOS_PATH}" "${RESOURCES_PATH}"
  cp "${BIN_PATH}" "${MACOS_PATH}/${APP_BINARY_NAME}"
  chmod +x "${MACOS_PATH}/${APP_BINARY_NAME}"

  # Copy SwiftPM resource bundles (if any) so Bundle.module works when you move
  # the executable into an .app bundle.
  shopt -s nullglob
  for bundle in "${BIN_DIR}/${APP_BINARY_NAME}"_*.bundle; do
    ditto "${bundle}" "${RESOURCES_PATH}/$(basename "${bundle}")"
  done
  shopt -u nullglob

  s6d_bundle_whisper_runtime "${MACOS_PATH}" "${CONTENTS_PATH}"

  ICON_KEY_BLOCK=""
  if [[ -f "${ICON_SOURCE_PATH}" ]]; then
    cp "${ICON_SOURCE_PATH}" "${RESOURCES_PATH}/AppIcon.icns"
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
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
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
  sign_app "${SIGN_IDENTITY}"
else
  echo "[run] Existing app bundle reused (no rebuild)."
  echo "      권한(손쉬운 사용/입력 모니터링) 유지용으로 기본 동작은 재빌드하지 않습니다."
fi

echo "[run] Launching app bundle..."
open "${APP_PATH}"
echo "[done] 코드 변경 후 반영하려면: ./scripts/run_app_bundle.sh --rebuild"
