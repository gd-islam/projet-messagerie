#!/bin/bash
# Démarrage du serveur DNS d'une organisation.
#
# Variables (définies dans compose.yaml) :
#   ZONE       : zone dont ce serveur est autoritaire  (ex. organisation-a.test)
#   PEER_NODE  : nom Tailscale du nœud voisin          (ex. node-b)
#   PEER_ZONE  : zone de l'organisation voisine         (ex. organisation-b.test)
#
# 1. On attend que Tailscale soit connecté et on lit l'adresse 100.x du nœud.
# 2. On génère le fichier de zone à partir du modèle (adresse + numéro de série).
# 3. On démarre named.
# 4. En arrière-plan (toutes les 30 s), on cherche le nœud voisin en ligne et on
#    ajoute/met à jour une zone de "transfert conditionnel" (type forward) vers son DNS.
set -euo pipefail

MODELE="/etc/bind/zones/db.${ZONE}.modele"
ZONE_FILE="/var/lib/bind/db.${ZONE}"
PEER_CONF="/etc/bind/named.conf.peer"

echo "[dns] Attente de l'adresse Tailscale du nœud..."
until MY_IP=$(tailscale ip -4 2>/dev/null) && [ -n "$MY_IP" ]; do
	sleep 3
done
echo "[dns] Adresse Tailscale du nœud : $MY_IP"

SERIAL=$(date +%s)
sed -e "s/__IP_TAILSCALE__/${MY_IP}/g" -e "s/__SERIAL__/${SERIAL}/g" "$MODELE" > "$ZONE_FILE"
chown bind:bind "$ZONE_FILE"

# Tant que le voisin n'est pas connu, le fichier est vide (zone absente).
: > "$PEER_CONF"

named-checkconf /etc/bind/named.conf
named-checkzone "$ZONE" "$ZONE_FILE"

suivre_voisin() {
	echo "[dns] Recherche du nœud voisin '${PEER_NODE}' (en ligne) dans le tailnet..."
	ACTUELLE=""
	while true; do
		PEER_IP=$(ip-voisin "$PEER_NODE" || true)
		# Nouvelle adresse (premier contact ou nœud voisin réinstallé) :
		# on régénère la zone de transfert conditionnel.
		if [ -n "$PEER_IP" ] && [ "$PEER_IP" != "$ACTUELLE" ]; then
			echo "[dns] Voisin ${PEER_NODE} = ${PEER_IP} -> transfert conditionnel de ${PEER_ZONE}"
			cat > "$PEER_CONF" <<CONF
// Fichier généré au démarrage par entrypoint.sh (ne pas éditer).
// Transfert conditionnel : les questions sur ${PEER_ZONE} sont envoyées au
// DNS autoritaire de l'autre organisation, via son adresse Tailscale.
zone "${PEER_ZONE}" {
	type forward;
	forward only;
	forwarders { ${PEER_IP}; };
};
CONF
			until rndc status >/dev/null 2>&1; do sleep 2; done
			rndc reconfig >/dev/null && rndc flush && echo "[dns] Zone ${PEER_ZONE} ajoutée." \
				&& ACTUELLE="$PEER_IP"
		fi
		sleep 30
	done
}
suivre_voisin &

echo "[dns] Démarrage de named (zone ${ZONE})"
exec named -g -u bind -c /etc/bind/named.conf
