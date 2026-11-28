#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

TEST_IMAGE="projet-messagerie-tester:1.0"
# Adresse Tailscale du serveur A, lue dynamiquement (aucune IP en dur).
SERVER_IP="$(docker exec tailscale-a tailscale ip -4 2>/dev/null || true)"
# Client de test : le nœud B s'il tourne sur cette machine, sinon le nœud A.
if [ "$(docker inspect -f '{{.State.Running}}' tailscale-b 2>/dev/null)" = "true" ]; then
    CLIENT_NODE="tailscale-b"
else
    CLIENT_NODE="tailscale-a"
fi
MAIL_HOST="mail.organisation-a.test"
MAIL_USER="alice@organisation-a.test"
CA_CERT="$SCRIPT_DIR/../certs/ca/organisation-root-ca.crt"

check_test_environment() {
    command -v docker >/dev/null 2>&1 || {
        echo "ERROR: Docker is not installed or unavailable."
        exit 1
    }

    [[ -f "$CA_CERT" ]] || {
        echo "ERROR: CA certificate not found: $CA_CERT"
        exit 1
    }

    docker image inspect "$TEST_IMAGE" >/dev/null 2>&1 || {
        echo "ERROR: Test image missing. Build it with:"
        echo "docker build -t $TEST_IMAGE ./scripts/tester"
        exit 1
    }

    [[ -n "$SERVER_IP" ]] || {
        echo "ERROR: Container tailscale-a is not running (docker compose up -d)."
        exit 1
    }
}

run_tester() {
    docker run --rm \
        --network "container:$CLIENT_NODE" \
        -e SERVER_IP="$SERVER_IP" \
        -v "$CA_CERT:/tmp/ca.crt:ro" \
        -v "$SCRIPT_DIR:/tests:ro" \
        "$TEST_IMAGE" "$@"
}

run_tester_interactive() {
    docker run --rm -it \
        --network "container:$CLIENT_NODE" \
        -e SERVER_IP="$SERVER_IP" \
        -v "$CA_CERT:/tmp/ca.crt:ro" \
        -v "$SCRIPT_DIR:/tests:ro" \
        "$TEST_IMAGE" "$@"
}
