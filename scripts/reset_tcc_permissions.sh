#!/usr/bin/env bash
set -euo pipefail

BUNDLE_ID="${1:-so.6adaddy.local.6adaddyFnDictation}"

echo "[reset] Resetting TCC permissions for: ${BUNDLE_ID}"

# NOTE:
# - Accessibility / Input Monitoring are stored in the system TCC DB and can get "stuck"
#   when your app's signature/designated-requirement changes during development.
# - After reset, you must re-enable the app in System Settings manually.

tccutil reset Accessibility "${BUNDLE_ID}" || true
tccutil reset ListenEvent "${BUNDLE_ID}" || true
tccutil reset Microphone "${BUNDLE_ID}" || true

echo "[done] Now re-enable permissions:"
echo "  시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용"
echo "  시스템 설정 → 개인정보 보호 및 보안 → 입력 모니터링"
echo "  시스템 설정 → 개인정보 보호 및 보안 → 마이크"
