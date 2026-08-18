# spiffe-swa-demo

Minimal, end-to-end example of using **CyberArk (Idira) Secure Workload
Access (SWA)** to:

1. Issue a **SPIFFE identity (JWT-SVID)** to a Kubernetes workload, with no
   long-lived credentials baked into the pod.
2. Use that identity to authenticate to **Secrets Manager - SaaS (Conjur
   Cloud)** via the JWT authenticator, and pull down a secret for a
   **"legacy" application** that has no idea SPIFFE or Conjur exist — it
   just expects a secret to show up in a file.

Source docs: [Secure Workload Access: Unified workload identity with
SPIFFE](https://docs.cyberark.com/secrets-manager-saas/latest/en/content/conjurcloud/ccl-swa-manage-components-lp.htm)
(everything here is adapted directly from that section — "Get started with
SWA on Kubernetes", "Install SWA with Helm", "SPIFFE templates, attestors,
and registration policies", and "Integrate SWA with Secrets Manager JWT
authentication").

## Architecture

```mermaid
flowchart TB
    subgraph Tenant["Secrets Manager - SaaS (Conjur Cloud)"]
        SWACP["SWA control plane<br/>trust domain / server group / node group"]
        AuthnJWT["authn-jwt/secureWorkloadAccess<br/>validates JWT-SVIDs"]
        Secret["data/swa/secrets/legacy-app/db-password"]
    end

    subgraph Cluster["Kubernetes cluster"]
        SWAServer["swa-server<br/>(Deployment)"]
        SWAAgent["swa-agent<br/>(DaemonSet, Workload API socket)"]
        subgraph Pod["legacy-app pod (ns: legacy-app, sa: legacy-app-sa)"]
            Entry["entrypoint.sh<br/>1: fetch JWT-SVID<br/>2: authn-jwt exchange<br/>3: fetch secret"]
            Legacy["legacy-server.sh<br/>reads secret from disk"]
        end
    end

    SWACP -->|configures| SWAServer
    SWAServer <-->|mTLS| SWAAgent
    SWAAgent -->|attests pod, issues SVID over<br/>local UDS socket| Entry
    Entry -->|JWT-SVID| AuthnJWT
    AuthnJWT -->|Conjur access token| Entry
    Entry -->|reads| Secret
    Entry -->|writes /var/run/secrets/legacy/db-password| Legacy
```

The workload never sees a static API key: its only credential is the
short-lived JWT-SVID the SWA Agent issues after attesting the pod's
namespace + service account (and, optionally, its running image or pod
labels).

## Repo layout

```
.env.example                          # tenant + naming variables to fill in
scripts/
  01-create-swa-resources.sh          # trust domain, server group, node group (REST API)
  02-register-swa-server.sh           # discover cluster OIDC, register the SWA Server
  03-install-swa-helm.sh              # helm install swa-server + swa-agent
  04-configure-jwt-authenticator.sh   # load + configure authn-jwt/secureWorkloadAccess
  05-authorize-workload.sh            # register workload host, grant secret access
  06-test-token-exchange.sh           # run inside a pod: SVID -> Conjur token -> secret
policies/
  jwt-authenticator.yaml              # authn-jwt webservice policy
  workloads-group.yaml.tmpl           # maps SPIFFE ID -> Conjur host (sub claim)
  authn-jwt-grant.yaml.tmpl           # grants workloads group access to the authenticator
  secrets-and-permissions.yaml.tmpl   # the legacy app's secret + permission grant
k8s/
  namespace.yaml                      # legacy-app namespace + service account
  svid-fetcher-pod.yaml               # one-shot pod to sanity-check attestation
  legacy-app-deployment.yaml          # the demo legacy app
legacy-app/
  Dockerfile                          # bundles swa-agent CLI + entrypoint
  entrypoint.sh                       # SVID -> Conjur token -> secret file, then exec
  legacy-server.sh                    # stand-in "legacy" process, secret-agnostic beyond a file path
```

## Prerequisites

- An active Secrets Manager - SaaS tenant, with a **Secrets Manager Admin**
  role for setup and the **Secrets Manager CLI** (`conjur`) installed and
  logged in.
- **SWA SKU entitlement** and the SWA container images + Helm charts from
  the Palo Alto Networks Marketplace, under *Idira solutions*. These are
  not public — mirror them into a registry your cluster can reach and set
  `SWA_IMAGE_REPO` in `.env`. Place the unpacked Helm charts under
  `./charts/swa-server` and `./charts/swa-agent` (or point
  `SWA_CHART_DIR` elsewhere).
- A Kubernetes cluster (v1.33–1.35) you can `kubectl`/`helm` into, plus
  `jq`, `curl`, and `envsubst` locally.

## Walkthrough

```bash
cp .env.example .env
# edit .env: TENANT_SUBDOMAIN, TOKEN, SWA_IMAGE_REPO, etc.
source .env
```

1. **Create the SPIFFE hierarchy** in Secrets Manager (trust domain, server
   group scoped to your cluster's service accounts, node group with a
   registration policy restricting SVID issuance to the `legacy-app`
   namespace):
   ```bash
   ./scripts/01-create-swa-resources.sh
   ```

2. **Register the SWA Server** against your cluster's OIDC issuer, so
   Secrets Manager can validate the `swa-server` service account token:
   ```bash
   ./scripts/02-register-swa-server.sh
   ```

3. **Install SWA on the cluster** (Server as a Deployment, Agent as a
   DaemonSet):
   ```bash
   ./scripts/03-install-swa-helm.sh
   kubectl apply -f k8s/namespace.yaml
   ```

4. **Sanity-check attestation** — apply the debug pod and confirm you get
   back a JWT-SVID for `spiffe://${TRUST_DOMAIN_NAME}/${NODE_GROUP_NAME}/ns/legacy-app/sa/legacy-app-sa`:
   ```bash
   kubectl apply -f k8s/svid-fetcher-pod.yaml
   kubectl logs -n legacy-app svid-fetcher
   ```

5. **Wire up Secrets Manager JWT authentication**: load the authenticator
   policy, point it at SWA's per-trust-domain OIDC discovery, and enable it:
   ```bash
   ./scripts/04-configure-jwt-authenticator.sh
   ```

6. **Authorize the workload**: register its SPIFFE ID as a Conjur host,
   grant it access to the authenticator, create its secret, and grant
   read/execute on it:
   ```bash
   ./scripts/05-authorize-workload.sh
   ```

7. **Build and deploy the legacy app**, which does the SVID → token →
   secret exchange once at startup and hands off to the "legacy" process:
   ```bash
   docker build --build-arg SWA_AGENT_IMAGE=${SWA_IMAGE_REPO}/swa-agent:latest \
     -t <your-registry>/spiffe-swa-demo/legacy-app:latest legacy-app/
   docker push <your-registry>/spiffe-swa-demo/legacy-app:latest
   # update the image + TENANT_SUBDOMAIN placeholders in k8s/legacy-app-deployment.yaml
   kubectl apply -f k8s/legacy-app-deployment.yaml
   kubectl logs -n legacy-app deploy/legacy-app
   kubectl exec -n legacy-app deploy/legacy-app -- wget -qO- localhost:8080
   ```
   Expect `ok: secret present at /var/run/secrets/legacy/db-password (...)`.

8. **Or test manually** from any attested pod in the namespace, without
   the full legacy-app image:
   ```bash
   kubectl exec -n legacy-app svid-fetcher -- \
     env TENANT_SUBDOMAIN=$TENANT_SUBDOMAIN AUTHENTICATOR_ID=$AUTHENTICATOR_ID \
         JWT_AUDIENCE=$JWT_AUDIENCE SECRET_POLICY_BRANCH=$SECRET_POLICY_BRANCH \
         SECRET_APP_ID=$SECRET_APP_ID SECRET_VARIABLE=$SECRET_VARIABLE \
     bash /path/to/scripts/06-test-token-exchange.sh
   ```

## How identity is derived

The node group uses SWA's default Kubernetes SPIFFE ID template:

```
spiffe://{{ .trustdomain }}/{{ .nodegroup }}/ns/{{ .k8s.ns }}/sa/{{ .k8s.sa }}
```

so `legacy-app-sa` in the `legacy-app` namespace becomes:

```
spiffe://demo.example.com/k8s-demo-ng/ns/legacy-app/sa/legacy-app-sa
```

The node group's `workload_registration_policies` (a CEL expression,
`k8s.ns == 'legacy-app'`) additionally restricts SVID issuance to that
namespace — everything else attested by the same agent gets no identity at
all. Tighten this further (e.g. `k8s.ns == 'legacy-app' && k8s.sa ==
'legacy-app-sa'`, or a pod label) if you want per-service-account rather
than per-namespace granularity; see `policies/` and the docs page on
[SPIFFE templates, attestors, and registration
policies](https://docs.cyberark.com/secrets-manager-saas/latest/en/content/conjurcloud/ccl-swa-node-groups-templates-policies.htm)
for the full selector reference.

## Notes / extensions

- **Native SPIFFE-aware service instead of a "legacy" one**: swap the
  `legacy-app` container for something that speaks SPIFFE natively (e.g.
  an Envoy/istio-agent sidecar doing mTLS with an X.509-SVID, or any
  service using a SPIFFE Workload API client library against the same
  agent socket) instead of exchanging for a Conjur JWT. The attestation
  and node-group setup (steps 1–4 above) are identical either way — only
  step 5 onward (JWT exchange vs. native mTLS) differs.
- **Declarative control plane**: steps 1–2 can be managed with the Secrets
  Manager Terraform provider instead of raw `curl`/REST — see [Install the
  Secrets Manager Provider for Secure Workload
  Access](https://docs.cyberark.com/secrets-manager-saas/latest/en/content/conjurcloud/ccl-swa-terraform-provider.htm).
- **Machines instead of Kubernetes**: SWA Agents can also run on RHEL
  hosts via Ansible with `x509pop` node attestation — see [Install a
  Secure Workload Access agent on a
  machine](https://docs.cyberark.com/secrets-manager-saas/latest/en/content/conjurcloud/ccl-swa-install-agent-machine.htm).
