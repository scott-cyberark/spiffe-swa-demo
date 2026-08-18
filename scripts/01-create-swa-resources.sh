#!/usr/bin/env bash
# Create the SPIFFE hierarchy in Secrets Manager - SaaS: trust domain,
# server group (with k8s_psat node attestation), and node group.
#
# Docs: Get started with Secure Workload Access on Kubernetes > Step 1
set -euo pipefail

: "${SWA_API_BASE:?source .env first}"
: "${TOKEN:?source .env first}"
: "${TRUST_DOMAIN_NAME:?}"
: "${SERVER_GROUP_NAME:?}"
: "${NODE_GROUP_NAME:?}"
: "${K8S_CLUSTER_NAME:?}"

echo "==> Creating trust domain: ${TRUST_DOMAIN_NAME}"
curl -sS -X POST "${SWA_API_BASE}/api/swa/trust-domains" \
  -H "Authorization: Token token=\"${TOKEN}\"" \
  -H "Accept: application/x.secretsmgr.v2+json" \
  -H "Content-Type: application/json" \
  -d '{
    "name": "'"${TRUST_DOMAIN_NAME}"'",
    "jwt": {
      "signature_algorithm": "RS512",
      "signing_key_ttl": 86400,
      "signing_key_type": "RSA_4096",
      "token_ttl": 300
    },
    "x509": {
      "workload_ttl": 3600
    }
  }' | tee /tmp/swa-trust-domain.json

echo "==> Creating server group: ${SERVER_GROUP_NAME}"
curl -sS -X POST "${SWA_API_BASE}/api/swa/trust-domains/${TRUST_DOMAIN_NAME}/server-groups" \
  -H "Authorization: Token token=\"${TOKEN}\"" \
  -H "Accept: application/x.secretsmgr.v2+json" \
  -H "Content-Type: application/json" \
  -d '{
    "name": "'"${SERVER_GROUP_NAME}"'",
    "description": "spiffe-swa-demo server group",
    "node_attestation": {
      "k8s_psat": {
        "clusters": {
          "'"${K8S_CLUSTER_NAME}"'": {
            "service_account_allow_list": ["swa-system:swa-agent"],
            "audience": ["swa-server"],
            "allowed_pod_label_keys": ["swa_nodegroup"]
          }
        }
      }
    }
  }' | tee /tmp/swa-server-group.json

: "${APP_NAMESPACE:?}"

echo "==> Creating node group: ${NODE_GROUP_NAME}"
curl -sS -X POST "${SWA_API_BASE}/api/swa/trust-domains/${TRUST_DOMAIN_NAME}/server-groups/${SERVER_GROUP_NAME}/node-groups" \
  -H "Authorization: Token token=\"${TOKEN}\"" \
  -H "Accept: application/x.secretsmgr.v2+json" \
  -H "Content-Type: application/json" \
  -d "$(cat <<JSON
{
  "name": "${NODE_GROUP_NAME}",
  "description": "spiffe-swa-demo node group",
  "workload_type": "kubernetes",
  "workload_registration_policies": [
    "k8s.ns == '${APP_NAMESPACE}'"
  ]
}
JSON
)" | tee /tmp/swa-node-group.json

echo "==> Done. Trust domain / server group / node group created."
