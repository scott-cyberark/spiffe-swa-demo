# Grabs the swa-agent CLI (used here only for `api fetch jwt`) from the
# vendor image so the legacy-app image doesn't need SWA installed
# separately. SWA_AGENT_IMAGE must point at your mirrored copy of the SWA
# agent image (see .env SWA_IMAGE_REPO).
ARG SWA_AGENT_IMAGE
FROM ${SWA_AGENT_IMAGE} AS swa-agent

FROM alpine:3.20
RUN apk add --no-cache bash curl jq busybox-extras
COPY --from=swa-agent /opt/swa/bin/swa-agent /usr/local/bin/swa-agent
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# The "legacy process": a stand-in for any app that just reads a secret
# file from disk and otherwise knows nothing about SPIFFE/Conjur. Serves
# the secret's file metadata (never its contents) on :8080 so you can
# curl the pod and see the handoff worked.
COPY legacy-server.sh /usr/local/bin/legacy-server.sh
RUN chmod +x /usr/local/bin/legacy-server.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/usr/local/bin/legacy-server.sh"]
