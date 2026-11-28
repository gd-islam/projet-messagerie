#!/usr/bin/env bash
# Crée (ou remplace) un compte de messagerie virtuel sans jamais écrire le mot
# de passe en clair : seul son empreinte SHA512-CRYPT est enregistrée.
#   bash scripts/creer-compte.sh eve@organisation-b.test
# Puis : docker compose restart mail-b   (ou mail-a)
set -euo pipefail
ADRESSE="${1:-}"
[[ "$ADRESSE" =~ ^[a-z0-9._-]+@organisation-([ab])\.test$ ]] || {
    echo "Usage : $0 utilisateur@organisation-a.test|organisation-b.test"; exit 1; }
ORG="${BASH_REMATCH[1]}"
DOM="organisation-${ORG}.test"
USER_PART="${ADRESSE%@*}"
cd "$(dirname "$0")/.."
USERS="config/dovecot/organisation-${ORG}/users"
MAPS="config/postfix/organisation-${ORG}/maps/virtual_mailboxes"

read -rsp "Nouveau mot de passe pour $ADRESSE : " MDP1; echo
read -rsp "Confirmer : " MDP2; echo
[ "$MDP1" = "$MDP2" ] && [ -n "$MDP1" ] || { echo "Mots de passe différents ou vides."; exit 1; }

HASH=$(openssl passwd -6 "$MDP1")
touch "$USERS"
grep -v "^${ADRESSE}:" "$USERS" > "$USERS.tmp" || true
echo "${ADRESSE}:{SHA512-CRYPT}${HASH}" >> "$USERS.tmp"
mv "$USERS.tmp" "$USERS"
grep -q "^${ADRESSE}[[:space:]]" "$MAPS" || printf '%s\t%s/%s/\n' "$ADRESSE" "$DOM" "$USER_PART" >> "$MAPS"
echo "Compte $ADRESSE enregistré. Appliquer : docker compose restart mail-${ORG}"
