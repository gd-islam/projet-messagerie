# Supervision

Deux outils légers, lancés automatiquement avec chaque nœud
(`docker compose up -d`), sans configuration à faire à la main :

| Outil | Rôle | Adresse (sur le PC du nœud) |
|---|---|---|
| **Gatus** | Disponibilité des services : vert / rouge, temps de réponse, historique | nœud A : http://localhost:8080 · nœud B : http://localhost:8081 |
| **Dozzle** | Journaux de tous les conteneurs du projet, en direct, dans le navigateur | http://localhost:8888 |

## 1. Pourquoi ces outils

- **Gatus** : toute la supervision est décrite dans un seul fichier versionné
  (`config/supervision/gatus.yaml`). Le même tableau de bord est donc
  reconstruit à l'identique sur n'importe quelle machine (reproductibilité).
  Un seul conteneur (~80 Mo), pas de base de données à installer.
- **Dozzle** : aucune configuration ; il lit les journaux Docker en lecture
  seule. Utile pour montrer en direct les journaux Postfix, Bind9 ou Amavis
  pendant la démonstration.
- Écartés : Prometheus + Grafana, Zabbix, Nagios (plusieurs conteneurs,
  configuration lourde) ; Uptime Kuma (contrôles à créer à la main dans
  l'interface, donc non reproductibles).

## 2. Placement

```
 tailscale-a (pile réseau du nœud A)            tailscale-b (nœud B)
 ├─ bind9-a, mail-a, filter-a                   ├─ bind9-b, mail-b, filter-b
 └─ gatus-a ── contrôle ──► services de A       └─ gatus-b
            ── tailnet  ──► services de B
 dozzle (hors tailnet) ── lit /var/run/docker.sock (lecture seule)
```

- `gatus-x` partage la pile réseau du conteneur Tailscale, comme `bind9-x` et
  `mail-x`. Il résout les noms avec le Bind9 du nœud (`resolv.conf` →
  127.0.0.1) et joint l'autre organisation par le tailnet : **chaque nœud
  surveille ses services et ceux de l'autre organisation**.
- Les certificats sont vérifiés avec la CA du projet
  (`SSL_CERT_FILE=/etc/ssl/certs/organisation-root-ca.crt`) : un certificat
  invalide, expiré ou au mauvais nom fait passer le contrôle au rouge.
- Dozzle : assistant de configuration et statistiques anonymes désactivés
  (`DOZZLE_DISABLE_SETUP_WIZARD`, `DOZZLE_NO_ANALYTICS`), paramètres conservés
  dans le volume `dozzle-data`. Pas de connexion par mot de passe : l'interface
  n'est joignable que depuis le PC lui-même (127.0.0.1), le socket Docker est
  monté en lecture seule et les actions sur les conteneurs sont désactivées
  (valeur par défaut) ; Dozzle ne peut que lire les journaux.
- Les interfaces web sont publiées sur **127.0.0.1 uniquement** : elles ne
  sont pas accessibles depuis le réseau local ni depuis Internet. Gatus reste
  aussi joignable depuis le tailnet (port 8080 de l'adresse 100.x du nœud).

## 3. Contrôles réalisés (toutes les 60 s)

| Groupe | Contrôle | Méthode | Condition de succès | Exigence |
|---|---|---|---|---|
| Organisation A et B | DNS : MX du domaine | requête DNS sur 127.0.0.1 | `NOERROR` et réponse `mail.organisation-x.test.` | 4.1 |
| Organisation A et B | Tailscale : ping du serveur mail | ICMP vers l'adresse 100.x | réponse reçue | 4.2 |
| Organisation A et B | SMTP 25 | STARTTLS | connexion + certificat valide > 30 jours | 4.4, 4.5 |
| Organisation A et B | Soumission 587 | STARTTLS | connexion + certificat valide > 30 jours | 4.4, 4.5 |
| Organisation A et B | IMAPS 993 | TLS | connexion + certificat valide > 30 jours | 4.4, 4.5 |
| Nœud local | Filtre Amavis | TCP 127.0.0.1:10024 | port ouvert | 4.6 |

Le filtre n'écoute que sur 127.0.0.1 : il n'est contrôlé que sur le nœud local.

## 4. Fonctionnement d'un contrôle

Exemple : « SMTP 25 (STARTTLS) » de l'Organisation B, vu depuis le nœud A.

1. Toutes les 60 s, `gatus-a` lit l'URL `starttls://mail.organisation-b.test:25`.
2. Il résout `mail.organisation-b.test` avec le Bind9 local (127.0.0.1), qui
   transfère la question au Bind9 de B → adresse Tailscale de B.
3. Il ouvre une connexion TCP vers ce port à travers le tailnet, envoie
   `EHLO` puis `STARTTLS`, et négocie TLS.
4. Il vérifie le certificat reçu avec la CA du projet (nom
   `mail.organisation-b.test`, signature, date).
5. Il évalue les conditions du fichier (`[CONNECTED] == true`,
   `[CERTIFICATE_EXPIRATION] > 720h`) : toutes vraies = vert, sinon rouge
   avec le message d'erreur (`connection refused`, `no such host`, erreur de
   certificat…).
6. Le résultat et le temps de réponse sont enregistrés dans
   `/data/gatus.db` (volume `gatus-x-data`) : c'est l'historique affiché.

Un contrôle rouge indique donc où chercher : `no such host` = DNS,
`connection refused` = service arrêté, `i/o timeout` = réseau / Tailscale,
erreur de certificat = TLS.

## 5. Mise en route sur un nouveau PC

Rien à configurer : Gatus et Dozzle font partie de `compose.yaml` et
démarrent avec le reste du nœud.

```bash
git clone https://github.com/gd-islam/projet-messagerie.git
cd projet-messagerie
# PC de l'Organisation B uniquement :
sed -i 's/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=b/' .env
docker compose up -d
```

| Nœud | Gatus | Dozzle |
|---|---|---|
| A (`COMPOSE_PROFILES=a`) | http://localhost:8080 | http://localhost:8888 |
| B (`COMPOSE_PROFILES=b`) | http://localhost:8081 | http://localhost:8888 |
| A et B sur un seul PC (`a,b`) | 8080 et 8081 | http://localhost:8888 |

Au premier démarrage, les contrôles sont rouges pendant environ une minute
(Postfix démarre, le DNS cherche le nœud voisin), puis passent au vert. Le
groupe de l'autre organisation reste rouge tant que l'autre PC est éteint :
c'est le comportement attendu. Les heures affichées par Gatus sont en UTC.

## 6. Utilisation

```bash
xdg-open http://localhost:8080             # tableau de bord Gatus (8081 sur le nœud B)
xdg-open http://localhost:8888             # journaux Dozzle (cliquer sur un conteneur)
curl -s http://127.0.0.1:8080/api/v1/endpoints/statuses   # résultats bruts (JSON)
bash scripts/preuves-noeud.sh a            # section 10 : résumé Gatus horodaté
```

Ajouter un contrôle : ajouter un bloc dans `config/supervision/gatus.yaml`,
puis `docker compose up -d`.

**Démonstration conseillée** (2 minutes) : ouvrir Gatus et Dozzle côte à côte,
lancer `docker compose stop mail-a`, montrer dans Dozzle l'arrêt de `mail-a`
et, au contrôle suivant, les ports 25, 587 et 993 en rouge dans Gatus ; puis
`docker compose start mail-a` et retour au vert (section 8).

## 7. Dépannage

| Symptôme | Cause probable | Action |
|---|---|---|
| La page ne s'ouvre pas | conteneur arrêté | `docker compose ps`, puis `docker compose up -d` |
| Tout le groupe de l'autre organisation est rouge | l'autre PC est éteint ou pas encore trouvé | `docker logs bind9-a \| grep Voisin` |
| `no such host` | DNS : zone voisine pas encore ajoutée | attendre 30 s, vérifier `bind9-x` |
| `connection refused` | service de messagerie arrêté | `docker compose up -d`, puis `docker logs mail-x` dans Dozzle |
| Erreur de certificat | certificat expiré ou mauvais nom | `openssl x509 -in certs/mail-x/mail-x.crt -noout -dates` |
| Filtre Amavis rouge | ClamAV encore en téléchargement (1er démarrage) | suivre `filter-x` dans Dozzle |

Après une modification de fichier, relancer avec `docker compose up -d` (tous
les services ensemble) : Gatus partage le réseau du conteneur Tailscale.

## 8. Preuve : détection d'une panne

Fichier : `docs/preuves/supervision-detection-panne-*.txt`.

1. État initial : tous les contrôles de l'Organisation A sont OK.
2. `docker compose stop mail-a` (arrêt de Postfix et Dovecot).
3. Au contrôle suivant : **ÉCHEC** sur 25, 587 et 993
   (`connect: connection refused`), alors que DNS et Tailscale restent OK.
4. `docker compose start mail-a` : retour au vert au contrôle suivant.

Interprétation : la supervision détecte la panne en moins d'une minute et
permet de la localiser (le réseau et le DNS fonctionnent, seul le service de
messagerie est arrêté). Les messages envoyés pendant la panne restent dans la
file d'attente du serveur expéditeur et sont livrés à la reprise.
