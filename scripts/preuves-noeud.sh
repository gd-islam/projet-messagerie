#!/usr/bin/env bash
# Génère automatiquement les preuves techniques d'un nœud (sans mot de passe).
#   bash scripts/preuves-noeud.sh a     (sur la machine de l'Organisation A)
#   bash scripts/preuves-noeud.sh b     (sur la machine de l'Organisation B)
# Résultat : docs/preuves/noeud-<org>-<date>.txt
set -u
ORG="${1:-}"
case "$ORG" in
    a) PEER=b ;;
    b) PEER=a ;;
    *) echo "Usage : $0 a|b"; exit 1 ;;
esac

cd "$(dirname "$0")/.."
mkdir -p docs/preuves
SORTIE="docs/preuves/noeud-${ORG}-$(date +%Y%m%d-%H%M%S).txt"
DOM="organisation-${ORG}.test"
DOM_PEER="organisation-${PEER}.test"

etape() { echo; echo "===== $* ====="; echo "\$ date : $(date -Is)"; }
cmd()   { echo "\$ $*"; "$@" 2>&1; echo; }

{
    echo "PREUVES DU NŒUD node-${ORG} (${DOM})"
    date -Is

    etape "1. Services Docker"
    cmd docker compose ps

    etape "2. Tailscale : adresses et connectivité vers node-${PEER}"
    cmd docker exec "tailscale-${ORG}" tailscale ip -4
    cmd docker exec "tailscale-${ORG}" tailscale status
    cmd docker exec "tailscale-${ORG}" tailscale ping --c 3 "$(docker exec "bind9-${ORG}" ip-voisin)"

    etape "3. DNS : enregistrements A, NS et MX des deux domaines (dig sur le Bind9 local)"
    for d in "$DOM" "$DOM_PEER"; do
        cmd docker exec "bind9-${ORG}" dig @127.0.0.1 "$d" SOA +noall +answer
        cmd docker exec "bind9-${ORG}" dig @127.0.0.1 "$d" NS +noall +answer
        cmd docker exec "bind9-${ORG}" dig @127.0.0.1 "$d" MX +noall +answer
        cmd docker exec "bind9-${ORG}" dig @127.0.0.1 "mail.$d" A +noall +answer
    done

    etape "4. Postfix : politique de relais, TLS et filtrage"
    cmd docker exec "mail-${ORG}" postconf mynetworks smtpd_relay_restrictions smtpd_tls_security_level smtp_tls_security_level content_filter virtual_mailbox_domains
    cmd docker exec "mail-${ORG}" postconf -M submission/inet smtp/inet

    etape "5. Dovecot : TLS obligatoire et ports"
    cmd docker exec "mail-${ORG}" doveconf -n ssl disable_plaintext_auth auth_mechanisms ssl_min_protocol

    etape "6. Certificat du serveur vérifié par la CA du projet"
    cmd openssl verify -CAfile certs/ca/organisation-root-ca.crt "certs/mail-${ORG}/mail-${ORG}.crt"
    cmd openssl x509 -in "certs/mail-${ORG}/mail-${ORG}.crt" -noout -subject -issuer -dates -ext subjectAltName

    etape "7. Refus d'un relais non autorisé (client non authentifié -> domaine tiers)"
    IP=$(docker exec "tailscale-${ORG}" tailscale ip -4)
    echo "\$ SMTP vers ${IP}:25 : MAIL FROM:<pirate@exemple.test> RCPT TO:<victime@externe.test>"
    docker run --rm --network "container:tailscale-${ORG}" projet-messagerie-tester:1.0 python3 -c "
import smtplib
s = smtplib.SMTP('${IP}', 25, timeout=20); s.ehlo('test-relais')
s.mail('pirate@exemple.test'); print('Réponse du serveur :', s.rcpt('victime@externe.test')); s.quit()" 2>&1

    etape "8. Extraits du journal Postfix (livraisons, TLS, refus, virus)"
    docker exec "mail-${ORG}" grep -E "status=|TLS connection|reject|INFECTED" /var/log/mail.log | tail -n 40

    etape "9. Quarantaine antivirus (Amavis)"
    cmd docker exec "filter-${ORG}" sh -c "find /var/lib/amavis/virusmails -type f | tail -n 5"

    etape "10. Supervision Gatus : dernier résultat de chaque contrôle"
    PORT=8080; [ "$ORG" = b ] && PORT=8081
    echo "\$ curl -s http://127.0.0.1:${PORT}/api/v1/endpoints/statuses"
    curl -s "http://127.0.0.1:${PORT}/api/v1/endpoints/statuses" | python3 -c '
import json, sys
for e in json.load(sys.stdin):
    r = e["results"][-1]
    etat = "OK" if r["success"] else "ECHEC"
    groupe, nom, ms, quand = e["group"], e["name"], r["duration"] // 1000000, r["timestamp"][:19]
    print(f"{etat:5} | {groupe:15} | {nom:42} | {ms} ms | {quand}")
' 2>&1 || echo "Gatus indisponible sur le port ${PORT}"
} > "$SORTIE"

echo "Preuves enregistrées dans : $SORTIE"
