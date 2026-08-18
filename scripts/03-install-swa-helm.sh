#!/usr/bin/env bash
# Install the SWA Server (Deployment) and SWA Agent (DaemonSet) via Helm.
# Requires the SWA Helm charts + container images from the Palo Alto
# Networks Marketplace (Idira solutions) to already be available locally
# and mirrored into a registry your cluster can reach.
#
# Docs: Install Secure Workload Access on Kubernetes with Helm
set -euo pipefail

: "${SWA_API_BASE:?source .env first}"
: "${TENANT_SUBDOMAIN:?}"
: "${TRUST_DOMAIN_NAME:?}"
: "${NODE_GROUP_NAME:?}"
: "${K8S_CLUSTER_NAME:?}"
: "${SWA_IMAGE_REPO:?}"

AUTHN_ID="${AUTHN_ID:-$(cat /tmp/swa-authn-id.txt 2>/dev/null || true)}"
if [[ -z "${AUTHN_ID}" ]]; then
  echo "!! AUTHN_ID not set and /tmp/swa-authn-id.txt not found."
  echo "!! Run 02-register-swa-server.sh first, or export AUTHN_ID manually."
  exit 1
fi

CHART_DIR="${SWA_CHART_DIR:-./charts}"

echo "==> Installing SWA Server"
helm install swa-server "${CHART_DIR}/swa-server" \
  --namespace swa-system \
  --create-namespace \
  --set controlPlane.url="${SWA_API_BASE}" \
  --set controlPlane.auth.authnID="${AUTHN_ID}" \
  --set rbac.createTokenReviewRole=true \
  --set trustDomain.name="${TRUST_DOMAIN_NAME}" \
  --set image.repository="${SWA_IMAGE_REPO}/swa-server" \
  --set image.tag=latest

echo "==> Waiting for swa-server to become ready"
kubectl -n swa-system rollout status deployment/swa-server --timeout=180s

echo "==> Installing SWA Agent (DaemonSet)"
helm install swa-agent "${CHART_DIR}/swa-agent" \
  --namespace swa-system \
  --set trustDomain.name="${TRUST_DOMAIN_NAME}" \
  --set server.address=swa-server.swa-system.svc.cluster.local:8443 \
  --set nodeAttestor.k8s_psat.cluster="${K8S_CLUSTER_NAME}" \
  --set image.repository="${SWA_IMAGE_REPO}/swa-agent" \
  --set image.tag=latest \
  --set podLabels.swa_nodegroup="${NODE_GROUP_NAME}" \
  --set bootstrap.bundleSourceUrl="${SWA_API_BASE}/api/swa/trust-domains/${TRUST_DOMAIN_NAME}/.well-known/ca-bundles"

echo "==> Waiting for swa-agent DaemonSet to roll out"
kubectl -n swa-system rollout status daemonset/swa-agent --timeout=180s

echo "==> SWA components:"
kubectl get pods -n swa-system
helm list -n swa-system
