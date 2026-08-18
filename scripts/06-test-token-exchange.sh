#!/usr/bin/env bash
# End-to-end check, run *from inside* a pod in APP_NAMESPACE that has the
# SWA Agent socket mounted (see k8s/legacy-app-deployment.yaml):
#   1. Fetch a JWT-SVID from the local SWA Agent.
#   2. Exchange it for a Secrets Manager access token via authn-jwt.
#   3. Use that token to read the legacy app's secret.
#
# Docs: Integrate Secure Workload Access with Secrets Manager JWT authentication
set -euo pipefail

: "${TENANT_SUBDOMAIN:?source .env first}"
: "${AUTHENTICATOR_ID:?}"
: "${JWT_AUDIENCE:?}"
: "${SECRET_POLICY_BRANCH:?}"
: "${SECRET_APP_ID:?}"
: "${SECRET_VARIABLE:?}"

SOCKET_PATH="${SWA_SOCKET_PATH:-/tmp/swa-agent/public/api.sock}"
SM_BASE="https://${TENANT_SUBDOMAIN}.secretsmgr.cyberark.cloud"

echo "==> Fetching JWT-SVID from SWA Agent (${SOCKET_PATH})"
JWT_TOKEN=$(swa-agent api fetch jwt \
  --audience "${JWT_AUDIENCE}" \
  --output json \
  --socketPath "${SOCKET_PATH}" | jq -r '.[].svids[]?.svid')

if [[ -z "${JWT_TOKEN}" || "${JWT_TOKEN}" == "null" ]]; then
  echo "!! Could not fetch a JWT-SVID. Is the SWA Agent socket mounted and the pod attested?"
  exit 1
fi

echo "==> Authenticating to Secrets Manager (authn-jwt/${AUTHENTICATOR_ID})"
CONJUR_ACCESS_TOKEN=$(curl -sS -X POST \
  "${SM_BASE}/api/authn-jwt/${AUTHENTICATOR_ID}/conjur/authenticate" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "jwt=${JWT_TOKEN}" | base64 | tr -d '\n')

echo "==> Fetching secret: data/${SECRET_POLICY_BRANCH}/${SECRET_APP_ID}/${SECRET_VARIABLE}"
curl -sS \
  -H "Authorization: Token token=\"${CONJUR_ACCESS_TOKEN}\"" \
  "${SM_BASE}/api/secrets/conjur/variable/data/${SECRET_POLICY_BRANCH}/${SECRET_APP_ID}/${SECRET_VARIABLE}"
echo
