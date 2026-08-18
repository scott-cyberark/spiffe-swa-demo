#!/usr/bin/env bash
# Load the JWT authenticator policy, set its variables from SWA's
# per-trust-domain OIDC discovery, and enable it.
#
# Requires the Secrets Manager CLI (`conjur`) already logged in
# (see: conjur login) with a role that can manage policies/authenticators.
#
# Docs: Integrate Secure Workload Access with Secrets Manager JWT authentication
set -euo pipefail

: "${TENANT_SUBDOMAIN:?source .env first}"
: "${TRUST_DOMAIN_NAME:?}"
: "${AUTHENTICATOR_ID:?}"
: "${JWT_AUDIENCE:?}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POLICY_DIR="${SCRIPT_DIR}/../policies"
TD_BASE="https://${TENANT_SUBDOMAIN}.secretsmgr.cyberark.cloud/api/swa/trust-domains/${TRUST_DOMAIN_NAME}"

echo "==> Loading JWT authenticator policy"
conjur policy load -b conjur/authn-jwt -f "${POLICY_DIR}/jwt-authenticator.yaml"

echo "==> Setting JWT authenticator variables for ${AUTHENTICATOR_ID}"
conjur variable set -i "conjur/authn-jwt/${AUTHENTICATOR_ID}/jwks-uri" \
  -v "${TD_BASE}/.well-known/jwks"

conjur variable set -i "conjur/authn-jwt/${AUTHENTICATOR_ID}/token-app-property" \
  -v "sub"

conjur variable set -i "conjur/authn-jwt/${AUTHENTICATOR_ID}/identity-path" \
  -v "data/swa/trust-domains/${TRUST_DOMAIN_NAME}/workloads"

conjur variable set -i "conjur/authn-jwt/${AUTHENTICATOR_ID}/issuer" \
  -v "${TD_BASE}"

conjur variable set -i "conjur/authn-jwt/${AUTHENTICATOR_ID}/audience" \
  -v "${JWT_AUDIENCE}"

echo "==> Enabling authn-jwt/${AUTHENTICATOR_ID}"
conjur authenticator enable --id "authn-jwt/${AUTHENTICATOR_ID}"

echo "==> JWT authenticator configured and enabled."
