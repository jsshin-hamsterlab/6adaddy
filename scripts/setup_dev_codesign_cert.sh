#!/usr/bin/env bash
set -euo pipefail

# Creates (and trusts for code signing) a local self-signed certificate so
# codesign produces a *stable* designated requirement (no cdhash) and macOS TCC
# permissions (Accessibility / Input Monitoring / Microphone) don't reset on every rebuild.
#
# Usage:
#   ./scripts/setup_dev_codesign_cert.sh
#
# Optional env vars:
#   SIXADADDY_DEV_CERT_NAME="6adaddyFnDictation Dev"
#   SIXADADDY_KEYCHAIN_PATH="$HOME/Library/Keychains/login.keychain-db"
#

CERT_NAME="${SIXADADDY_DEV_CERT_NAME:-6adaddyFnDictation Dev}"
KEYCHAIN_PATH="${SIXADADDY_KEYCHAIN_PATH:-$HOME/Library/Keychains/login.keychain-db}"

if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"${CERT_NAME}\""; then
  echo "[skip] Code signing identity already exists: ${CERT_NAME}"
  security find-identity -v -p codesigning | grep -F "\"${CERT_NAME}\"" || true
  exit 0
fi

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "${TMP_DIR}"; }
trap cleanup EXIT

cat > "${TMP_DIR}/openssl.cnf" <<EOF
[ req ]
default_md         = sha256
prompt             = no
distinguished_name = dn
x509_extensions    = v3_codesign

[ dn ]
CN = ${CERT_NAME}
O  = 6adaddy Local Development
OU = Dev
C  = US

[ v3_codesign ]
basicConstraints = critical,CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid,issuer
EOF

echo "[prep] Generating self-signed code-signing certificate: ${CERT_NAME}"
openssl genrsa -traditional -out "${TMP_DIR}/key.pem" 2048 >/dev/null 2>&1
openssl req -x509 -new -key "${TMP_DIR}/key.pem" -days 3650 \
  -config "${TMP_DIR}/openssl.cnf" \
  -out "${TMP_DIR}/cert.pem" >/dev/null 2>&1

echo "[prep] Importing private key + certificate into keychain: ${KEYCHAIN_PATH}"
security import "${TMP_DIR}/key.pem" \
  -k "${KEYCHAIN_PATH}" \
  -f openssl \
  -t priv \
  -T /usr/bin/codesign \
  -T /usr/bin/security >/dev/null

security import "${TMP_DIR}/cert.pem" \
  -k "${KEYCHAIN_PATH}" \
  -t cert >/dev/null

echo "[prep] Trusting certificate for code signing (user trust settings)"
# Note: trustAsRoot is rejected for non-CA leaf certs. trustRoot works for local dev.
security add-trusted-cert \
  -p codeSign \
  -r trustRoot \
  "${TMP_DIR}/cert.pem" >/dev/null 2>&1 || true

cat <<MSG
[done] Self-signed code signing identity installed.

Next:
  1) Verify identity exists:
       security find-identity -v -p codesigning
  2) Use it to sign the app (example):
       SIXADADDY_CODESIGN_IDENTITY="${CERT_NAME}" ./scripts/run_app_bundle.sh --rebuild

Tip (optional): to avoid future "codesign wants to access key" prompts, run:
  security set-key-partition-list -S apple-tool:,apple: -s -l "${CERT_NAME}" -t private "${KEYCHAIN_PATH}"
MSG
