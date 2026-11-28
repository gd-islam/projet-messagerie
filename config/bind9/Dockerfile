# Image Bind9 du projet (identique pour les deux organisations).
# On part de Debian (comme le conteneur mail) et on ajoute :
#  - bind9 + dig (bind9-dnsutils) pour servir et tester les zones ;
#  - le client "tailscale" (copié depuis l'image officielle) : il sert
#    uniquement à lire l'adresse Tailscale du nœud et celle du nœud voisin,
#    pour ne JAMAIS écrire d'adresse IP en dur dans le dépôt.
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
	bind9 \
	bind9-dnsutils \
	jq \
	ca-certificates \
	&& rm -rf /var/lib/apt/lists/*

# Clé rndc locale (générée dans l'image, jamais versionnée).
RUN [ -f /etc/bind/rndc.key ] || rndc-confgen -a \
	&& chown root:bind /etc/bind/rndc.key && chmod 0640 /etc/bind/rndc.key

COPY --from=tailscale/tailscale:latest /usr/local/bin/tailscale /usr/local/bin/tailscale
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY ip-voisin.sh /usr/local/bin/ip-voisin
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/ip-voisin

CMD ["/usr/local/bin/entrypoint.sh"]
