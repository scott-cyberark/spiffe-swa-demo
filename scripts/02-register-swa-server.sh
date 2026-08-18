#!/usr/bin/env bash
# Discover the cluster's OIDC configuration and register the SWA Server so
# Secrets Manager can validate the swa-server service account token.
#
# Docs: Get started with Secure Workload Access on Kubernetes > Step 2
set -euo pipefail

: "${SWA_API_BASE:?source .env first}"
: "${TOKEN:?source .env first}"
: "${TRUST_DOMAIN_NAME:?}"
: "${SERVER_GROUP_NAME:?}"
: "${SERVER_NAME:?}"

echo "==> Discovering Kubernetes API server OIDC configuration"
DISCOVERY=$(kubectl get --raw '/.well-known/openid-configuration')
ISSUER=$(echo "${DISCOVERY}" | jq -r '.issuer')
JWKS_URI=$(echo "${DISCOVERY}" | jq -r '.jwks_uri')

echo "    issuer:   ${ISSUER}"
echo "    jwks_uri: ${JWKS_URI}"

if [[ "${JWKS_URI}" != http* ]]; then
  echo "!! jwks_uri is not publicly reachable (${JWKS_URI})."
  echo "!! Fetch it yourself and register with public_keys instead:"
  echo "     kubectl get --raw '${JWKS_URI}' > jwks.json"
  echo "!! Then adapt this script to POST authentication.data.public_keys."
  exit 1
fi

echo "==> Registering SWA Server: ${SERVER_NAME}"
RESPONSE=$(curl -sS -X POST \
  "${SWA_API_BASE}/api/swa/trust-domains/${TRUST_DOMAIN_NAME}/server-groups/${SERVER_GROUP_NAME}/components" \
  -H "Authorization: Token token=\"${TOKEN}\"" \
  -H "Accept: application/x.secretsmgr.v2+json" \
  -H "Content-Type: application/json" \
  -d "$(cat <<JSON
{
  "name": "${SERVER_NAME}",
  "authentication": {
    "type": "JWT",
    "data": {
      "sub": "system:serviceaccount:swa-system:swa-server",
      "issuer": "${ISSUER}",
      "jwks_uri": "${JWKS_URI}",
      "audience": "conjur"
    }
  }
}
JSON
)")

echo "${RESPONSE}" | tee /tmp/swa-server-register.json
AUTHN_ID=$(echo "${RESPONSE}" | jq -r '.authn_id')

if [[ "${AUTHN_ID}" == "null" || -z "${AUTHN_ID}" ]]; then
  echo "!! No authn_id in response — check the output above for errors."
  exit 1
fi

echo "${AUTHN_ID}" > /tmp/swa-authn-id.txt
echo "==> authn_id saved to /tmp/swa-authn-id.txt: ${AUTHN_ID}"
echo "==> Use it as controlPlane.auth.authnID when you run 03-install-swa-helm.sh"
