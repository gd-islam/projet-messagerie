#!/usr/bin/env bash
# Lance scripts/messagerie.py dans un conteneur de test branché sur le réseau
# du nœud Tailscale local (il utilise donc le DNS et le tailnet du nœud).
#
# Exemples :
#   bash scripts/messagerie.sh envoyer carol@organisation-b.test alice@organisation-a.test
#   bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test gtube
#   bash scripts/messagerie.sh lire alice@organisation-a.test
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="projet-messagerie-tester:1.0"
CA="$DIR/../certs/ca/organisation-root-ca.crt"

# Nœud local : celui de l'organisation de l'utilisateur, sinon celui qui tourne.
ORG=$(sed -n 's/.*@organisation-\([ab]\)\.test.*/\1/p' <<< "${2:-}")
NOEUD=""
for c in "tailscale-$ORG" tailscale-a tailscale-b; do
    if [ -n "$c" ] && [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = "true" ]; then
        NOEUD="$c"; break
    fi
done
[ -n "$NOEUD" ] || { echo "ERREUR : aucun nœud Tailscale démarré (docker compose up -d)."; exit 1; }

docker image inspect "$IMAGE" >/dev/null 2>&1 || docker build -q -t "$IMAGE" "$DIR/tester" >/dev/null

docker run --rm -i $( [ -t 0 ] && echo -t ) \
    --network "container:$NOEUD" \
    -e MDP="${MDP:-}" \
    -v "$CA:/tmp/ca.crt:ro" \
    -v "$DIR/messagerie.py:/tests/messagerie.py:ro" \
    "$IMAGE" python3 /tests/messagerie.py "$@"
