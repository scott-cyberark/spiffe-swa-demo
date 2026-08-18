#!/usr/bin/env bash
# Simulates a "legacy" app that has no idea what SPIFFE or Conjur are: it
# just wants a secret sitting in a file. This script does the SPIFFE/SWA
# dance once at startup, drops the secret to disk, then hands off to the
# legacy process.
#
# Docs: Integrate Secure Workload Access with Secrets Manager JWT authentication
set -euo pipefail

: "${TENANT_SUBDOMAIN:?}"
: "${AUTHENTICATOR_ID:?}"
: "${JWT_AUDIENCE:?}"
: "${SECRET_POLICY_BRANCH:?}"
: "${SECRET_APP_ID:?}"
: "${SECRET_VARIABLE:?}"

SOCKET_PATH="${SWA_SOCKET_PATH:-/tmp/swa-agent/public/api.sock}"
SM_BASE="https://${TENANT_SUBDOMAIN}.secretsmgr.cyberark.cloud"
SECRET_OUT="${SECRET_OUT_PATH:-/var/run/secrets/legacy/db-password}"

echo "[legacy-app] waiting for SWA Agent socket at ${SOCKET_PATH}"
for i in $(seq 1 30); do
  [[ -S "${SOCKET_PATH}" ]] && break
  sleep 1
done

echo "[legacy-app] fetching JWT-SVID"
JWT_TOKEN=$(swa-agent api fetch jwt \
  --audience "${JWT_AUDIENCE}" \
  --output json \
  --socketPath "${SOCKET_PATH}" | jq -r '.[].svids[]?.svid')

echo "[legacy-app] exchanging JWT-SVID for a Secrets Manager access token"
CONJUR_ACCESS_TOKEN=$(curl -sS -X POST \
  "${SM_BASE}/api/authn-jwt/${AUTHENTICATOR_ID}/conjur/authenticate" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "jwt=${JWT_TOKEN}" | base64 | tr -d '\n')

echo "[legacy-app] fetching secret data/${SECRET_POLICY_BRANCH}/${SECRET_APP_ID}/${SECRET_VARIABLE}"
mkdir -p "$(dirname "${SECRET_OUT}")"
curl -sS \
  -H "Authorization: Token token=\"${CONJUR_ACCESS_TOKEN}\"" \
  "${SM_BASE}/api/secrets/conjur/variable/data/${SECRET_POLICY_BRANCH}/${SECRET_APP_ID}/${SECRET_VARIABLE}" \
  -o "${SECRET_OUT}"
chmod 400 "${SECRET_OUT}"

echo "[legacy-app] secret written to ${SECRET_OUT} — starting legacy process"
exec "$@"
