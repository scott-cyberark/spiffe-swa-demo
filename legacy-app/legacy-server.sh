#!/usr/bin/env bash
# Stand-in "legacy" process: never talks to SPIFFE/Conjur, just reads the
# secret file the entrypoint already dropped to disk and reports on it.
set -euo pipefail

SECRET_PATH="${SECRET_OUT_PATH:-/var/run/secrets/legacy/db-password}"

while true; do
  if [[ -s "${SECRET_PATH}" ]]; then
    BODY="ok: secret present at ${SECRET_PATH} ($(wc -c < "${SECRET_PATH}") bytes)"
  else
    BODY="not ok: secret missing at ${SECRET_PATH}"
  fi
  { printf 'HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\n%s\n' "${BODY}"; } | nc -l -p 8080 -q 1
done
