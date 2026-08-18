#!/usr/bin/env bash
# Register the SWA-attested workload host identity in Secrets Manager,
# grant it access to the JWT authenticator, create its secret, and grant
# read/execute permission on that secret.
#
# Docs: Integrate Secure Workload Access with Secrets Manager JWT authentication
set -euo pipefail

: "${TRUST_DOMAIN_NAME:?source .env first}"
: "${AUTHENTICATOR_ID:?}"
: "${APP_SPIFFE_ID:?}"
: "${SECRET_POLICY_BRANCH:?}"
: "${SECRET_APP_ID:?}"
: "${SECRET_VARIABLE:?}"
: "${SECRET_VALUE:?}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POLICY_DIR="${SCRIPT_DIR}/../policies"
RENDERED_DIR="$(mktemp -d)"

render() {
  # Only substitute the vars this repo defines, so literal Conjur policy
  # syntax like !host / !group is left untouched.
  envsubst \
    '${TRUST_DOMAIN_NAME} ${AUTHENTICATOR_ID} ${APP_SPIFFE_ID} ${SECRET_POLICY_BRANCH} ${SECRET_APP_ID} ${SECRET_VARIABLE}' \
    < "$1" > "$2"
}

render "${POLICY_DIR}/workloads-group.yaml.tmpl" "${RENDERED_DIR}/workloads-group.yaml"
render "${POLICY_DIR}/authn-jwt-grant.yaml.tmpl" "${RENDERED_DIR}/authn-jwt-grant.yaml"
render "${POLICY_DIR}/secrets-and-permissions.yaml.tmpl" "${RENDERED_DIR}/secrets-and-permissions.yaml"

echo "==> Registering workload host + SPIFFE ID annotation (${APP_SPIFFE_ID})"
conjur policy load -b "data/swa/trust-domains/${TRUST_DOMAIN_NAME}" \
  -f "${RENDERED_DIR}/workloads-group.yaml"

echo "==> Granting the workloads group access to the JWT authenticator"
conjur policy load -f "${RENDERED_DIR}/authn-jwt-grant.yaml" \
  -b "conjur/authn-jwt/${AUTHENTICATOR_ID}"

echo "==> Creating secret and granting the workload identity access"
conjur policy load -b data -f "${RENDERED_DIR}/secrets-and-permissions.yaml"
conjur variable set -i "data/${SECRET_POLICY_BRANCH}/${SECRET_APP_ID}/${SECRET_VARIABLE}" \
  -v "${SECRET_VALUE}"

echo "==> Workload authorized. Rendered policies kept at: ${RENDERED_DIR}"
