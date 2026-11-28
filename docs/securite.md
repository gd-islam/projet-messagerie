# Dossier de sécurité

## 1. Protection contre le relais ouvert

`config/postfix/organisation-x/main.cf` :

```
mynetworks = 127.0.0.0/8
smtpd_relay_restrictions = permit_mynetworks, permit_sasl_authenticated, reject_unauth_destination
smtpd_reject_unlisted_recipient = yes
```

- Seul le nœud lui-même (127.0.0.0/8) et un utilisateur authentifié peuvent
  envoyer vers un autre domaine.
- Un client non authentifié ne peut écrire qu'aux domaines gérés par le
  serveur (`virtual_mailbox_domains`), et seulement à des comptes existants.
- Sur le port 587 : `smtpd_relay_restrictions=permit_sasl_authenticated,reject`.

Preuve : `554 5.7.1 <victime@externe.test>: Relay access denied`
(section 7 de `scripts/preuves-noeud.sh`).

## 2. Authentification des utilisateurs

- Utilisateurs **virtuels** Dovecot (aucun compte Linux) : fichier
  `config/dovecot/organisation-x/users`, mots de passe stockés en
  `SHA512-CRYPT`. Les boîtes appartiennent à l'utilisateur système `vmail` (5000).
- Postfix délègue l'authentification SMTP à Dovecot (`smtpd_sasl_type = dovecot`).
- SASL est **désactivé sur le port 25** et activé uniquement sur 587.

## 3. Obligation de TLS

| Service | Réglage | Effet |
|---|---|---|
| 587 | `smtpd_tls_security_level=encrypt`, `smtpd_tls_auth_only=yes` | pas de commande AUTH ni de message sans STARTTLS |
| 993 | `ssl = required`, `ssl_min_protocol = TLSv1.2`, port 143 désactivé | IMAP uniquement chiffré |
| Dovecot | `disable_plaintext_auth = yes` | aucun mot de passe en clair hors TLS |
| 25 (serveur ↔ serveur) | `smtpd_tls_security_level = may`, `smtp_tls_security_level = may` | STARTTLS proposé et utilisé entre A et B (le tunnel Tailscale est lui-même chiffré) |

## 4. Certificats et confiance

- Autorité : **Projet Messagerie Root CA** (CA locale, `certs/ca/organisation-root-ca.crt`).
  Sa clé privée reste hors du dépôt.
- `mail.organisation-a.test` et `mail.organisation-b.test` : certificats
  serveurs signés par cette CA (SAN = nom DNS du serveur, `serverAuth`).
- Déploiement de la confiance : le certificat de la CA est monté dans les
  clients de test (`/tmp/ca.crt`) et dans Postfix (`smtp_tls_CAfile`).
- Contrôle : `openssl verify -CAfile certs/ca/organisation-root-ca.crt certs/mail-b/mail-b.crt`
  et `openssl s_client -connect <ip>:993 -CAfile ... -verify_hostname mail.organisation-b.test`.

## 5. Limitation de l'exposition au tailnet

- Aucun `ports:` dans `compose.yaml` : rien n'est publié sur l'hôte ni sur Internet.
- Les services sont dans la pile réseau du conteneur Tailscale.
- Bind9 : `allow-query`, `allow-recursion` = 127.0.0.1 + 100.64.0.0/10 ;
  `allow-transfer none`.
- Port 25 : `check_client_access cidr:/etc/postfix/clients_autorises.cidr`
  n'accepte que 127.0.0.0/8 et 100.64.0.0/10.

## 6. Messages indésirables et fichiers détectés

- Spam (score ≥ 10, ex. GTUBE) : rejeté (`D_REJECT`, `554 5.7.0 ... spam`) et placé
  en quarantaine (`/var/lib/amavis/virusmails/*/spam-*.gz`). Un message douteux
  (score entre 6.31 et 10) est livré mais marqué `X-Spam-Flag: YES` + `[SPAM]`.
- Virus (EICAR) : rejeté (`D_REJECT`, `554 5.7.0 ... INFECTED`) et placé en
  quarantaine dans `/var/lib/amavis/virusmails` du conteneur `filter-x`.
- Seuls GTUBE et EICAR sont utilisés pour les tests.

## 7. Secrets et données fictives

- Domaines `.test` réservés, comptes fictifs, aucune adresse réelle.
- Les mots de passe ne figurent pas dans le dépôt (seulement leur condensé).
- La clé Tailscale est lue dans `.env`. Ce fichier ne doit pas être publié :
  utiliser `.env.example` comme modèle.
- Clés privées : la clé de la CA reste hors dépôt. Les clés des serveurs de
  laboratoire (`certs/mail-x/*.key`) sont fournies pour que le projet
  fonctionne tel quel. Pour un vrai déploiement, elles seraient générées sur
  chaque machine et non versionnées.
