#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
export DERP_IMAGE="${DERP_IMAGE:-derper:local}"
export DERP_HOST_PORT=0
compose=(docker compose -p "derp-smoke-$(date +%s)-$$")

cleanup() {
    status=$?
    if [ "$status" -ne 0 ]; then
        "${compose[@]}" logs derper >&2 || true
    fi
    "${compose[@]}" down --volumes >/dev/null 2>&1 || true
}
trap cleanup EXIT

relay_key() {
    address=$("${compose[@]}" port derper 3340)
    for ((attempt=0; attempt<30; attempt++)); do
        if curl -fsS --max-time 1 "http://$address/derp/latency-check" >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done

    python3 - "${address##*:}" <<'PY'
import http.client
import socket
import ssl
import sys

port = int(sys.argv[1])
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
tls.check_hostname = False
tls.verify_mode = ssl.CERT_NONE
with socket.create_connection(('127.0.0.1', port), timeout=5) as upstream:
    try:
        with tls.wrap_socket(upstream, server_hostname='localhost'):
            raise RuntimeError('The DERP backend unexpectedly accepted TLS')
    except ssl.SSLError:
        pass

connection = http.client.HTTPConnection('127.0.0.1', port, timeout=5)
try:
    connection.request('GET', '/derp', headers={'Connection': 'Upgrade', 'Upgrade': 'DERP'})
    response = connection.getresponse()
    if response.status != 101 or response.getheader('Upgrade', '').lower() != 'derp':
        raise RuntimeError(f'DERP upgrade failed: {response.status} {response.reason}')
    public_key = response.getheader('Derp-Public-Key')
    if not public_key:
        raise RuntimeError('DERP handshake did not return a public key')
    print(public_key)
finally:
    connection.close()
PY
}

"${compose[@]}" up -d --pull never
original_key=$(relay_key)
"${compose[@]}" up -d --pull never --force-recreate
recreated_key=$(relay_key)

if [ "$original_key" != "$recreated_key" ]; then
    echo 'The DERP key changed after the container was recreated.' >&2
    exit 1
fi
echo 'Plain HTTP only, DERP upgrade and identity persistence passed.'
