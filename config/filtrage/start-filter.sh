#!/bin/bash
# Démarrage de la chaîne de filtrage : ClamAV (antivirus) puis Amavis
# (qui appelle SpamAssassin et ClamAV pour chaque message entrant).
set -e

# Domaine de l organisation (variable MAIL_DOMAIN définie dans compose.yaml).
echo "${MAIL_DOMAIN:-localhost}" > /etc/mailname

# Configuration Amavis de l organisation : montée par compose.yaml, puis copiée
# ici car Amavis exige que ses fichiers de configuration appartiennent à root.
install -o root -g root -m 0644 /etc/amavis/99-local.org /etc/amavis/conf.d/99-local

echo "=================================="
echo " Démarrage du filtre de messagerie"
echo "=================================="

# Premier démarrage sur une nouvelle machine : le volume de signatures est
# vide et clamd ne peut pas démarrer sans base. On la télécharge une fois.
if ! ls /var/lib/clamav/*.c[lv]d >/dev/null 2>&1; then
    echo "[0/3] Première exécution : téléchargement des signatures ClamAV (quelques minutes)..."
    until freshclam --stdout; do
        echo "freshclam a échoué, nouvel essai dans 30 s..."
        sleep 30
    done
fi

echo "[1/3] Démarrage du démon ClamAV..."
service clamav-daemon start

echo "[2/3] Attente du socket ClamAV..."
for i in $(seq 1 180); do
    if [ -S /var/run/clamav/clamd.ctl ]; then
        break
    fi
    sleep 1
done

if [ ! -S /var/run/clamav/clamd.ctl ]; then
    echo "ERREUR : le socket ClamAV n'a pas été créé."
    exit 1
fi
echo "Socket ClamAV prêt."

echo "[3/3] Démarrage de FreshClam (mises à jour) puis d'Amavis..."
service clamav-freshclam start
service amavis start

echo "Tous les services de filtrage sont démarrés."

cleanup() {
    echo "Arrêt des services de filtrage..."
    service amavis stop || true
    service clamav-freshclam stop || true
    service clamav-daemon stop || true
}
trap cleanup EXIT

tail -f /dev/null &
wait $!
