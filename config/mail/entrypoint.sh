#!/bin/bash
# Démarrage du conteneur de messagerie (Postfix + Dovecot).
set -e

# 1. Tables Postfix : les fichiers .db sont régénérés à chaque démarrage
#    à partir des fichiers texte versionnés.
postmap /etc/postfix/maps/virtual_domains
postmap /etc/postfix/maps/virtual_mailboxes

# 2. Les boîtes aux lettres appartiennent à l'utilisateur virtuel vmail (5000).
mkdir -p /var/mail/vhosts
chown -R vmail:vmail /var/mail/vhosts

# 3. Journal Postfix (maillog_file dans main.cf).
touch /var/log/mail.log

postfix check
service postfix start
service dovecot start

# 4. Le conteneur reste actif en affichant le journal (docker logs mail-x).
exec tail -n +1 -F /var/log/mail.log
