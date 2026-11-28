#!/bin/bash
# Affiche l'adresse Tailscale (IPv4) du nœud voisin EN LIGNE dont le nom
# d'hôte est $1 (par défaut $PEER_NODE). On filtre sur le nom d'hôte réel et
# sur l'état "Online" : si Tailscale a renommé le nœud (node-b-1, node-b-2...)
# ou si une ancienne machine hors ligne porte le même nom, on trouve quand
# même le bon nœud.
NOM="${1:-$PEER_NODE}"
tailscale status --json 2>/dev/null | jq -r --arg h "$NOM" '
	.Peer[]? | select(.HostName == $h and .Online == true)
	| .TailscaleIPs[] | select(startswith("100."))' | head -n 1
