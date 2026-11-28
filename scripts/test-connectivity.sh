#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "$0")/test-common.sh"
check_test_environment

echo "===== TAILSCALE CONNECTIVITY TEST ====="

docker exec "$CLIENT_NODE" tailscale ping \
    --timeout=10s "$SERVER_IP"

echo "PASS: Organisation B can reach Organisation A through Tailscale."
