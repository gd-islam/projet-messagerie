# Projet Messagerie — Organisations A et B

> **Enseignant :** guide de test rapide dans [LISEZMOI-ENSEIGNANT.md](LISEZMOI-ENSEIGNANT.md).

Plateforme de messagerie privée entre deux organisations fictives,
reliées par un réseau privé **Tailscale** : DNS **Bind9**, SMTP **Postfix**,
IMAPS **Dovecot**, TLS signé par une **CA locale**, filtrage
**SpamAssassin + ClamAV** (via Amavis). Tout est lancé avec **Docker Compose**.

| Nœud | Machine | Domaine | Serveur mail | DNS | Comptes de test |
|---|---|---|---|---|---|
| `node-a` | PC du membre 1 | `organisation-a.test` | `mail.organisation-a.test` | `ns1.organisation-a.test` | `alice`, `bob` |
| `node-b` | PC du membre 2 | `organisation-b.test` | `mail.organisation-b.test` | `ns1.organisation-b.test` | `carol`, `dave` |

Chaque nœud exécute 5 conteneurs : `tailscale-x` (accès au tailnet),
`bind9-x` (DNS), `mail-x` (Postfix + Dovecot), `filter-x` (Amavis,
SpamAssassin, ClamAV) et `gatus-x` (supervision), plus `dozzle` (journaux). Les trois derniers partagent la pile réseau du
conteneur Tailscale : aucun port de messagerie ou de DNS n'est publié ; seules
les interfaces de supervision le sont, sur 127.0.0.1 uniquement.

Supervision : **Gatus** (état des services, http://localhost:8080 sur le nœud A,
8081 sur le nœud B) et **Dozzle** (journaux, http://localhost:8888), lancés
avec le reste. Détails : [docs/supervision.md](docs/supervision.md).

Les adresses Tailscale ne sont **jamais écrites en dur** : au démarrage,
`bind9-x` lit l'adresse du nœud et génère sa zone, puis trouve le nœud voisin
dans le tailnet et ajoute un transfert conditionnel vers son DNS.

## 1. Prérequis

- Linux avec Docker et Docker Compose v2 (Docker Desktop sous Windows/macOS non testé).
- Une clé d'authentification Tailscale **réutilisable** du même tailnet pour
  les deux machines (Tailscale → Settings → Keys → *Generate auth key*,
  cocher *Reusable*).

## 2. Configuration (une seule fois)

Fichier `.env` à la racine (fourni dans le dépôt, modèle : `.env.example`) :

```env
TS_AUTHKEY=tskey-auth-xxxxxxxx
COMPOSE_PROFILES=a      # "a" sur la machine A, "b" sur la machine B
```

`COMPOSE_PROFILES=a,b` lance les deux nœuds sur une seule machine
(démonstration sur un seul PC).

## 3. Construire et lancer

```bash
docker compose build
docker compose up -d
docker compose ps
```

Au **premier** démarrage, `filter-x` télécharge les signatures ClamAV
(quelques minutes) avant de lancer Amavis : `docker logs -f filter-a`.

Le DNS de chaque nœud attend que le nœud voisin soit en ligne :
`docker logs bind9-a` affiche `Zone organisation-b.test ajoutée.` dès que
`node-b` est connecté (et inversement).

## 4. Installation complète sur deux nouveaux PC

PC 1 = Organisation A, PC 2 = Organisation B. Les deux PC peuvent être sur
des réseaux différents (Tailscale passe par un relais si besoin).

**Avant de commencer (console Tailscale, une seule fois)**

1. Arrêter les anciens nœuds s'ils tournent encore (`docker compose down`
   sur les anciennes machines), puis supprimer `node-a` et `node-b` dans
   *Machines* sur https://login.tailscale.com. Sinon les nouveaux PC
   s'appellent `node-a-1` / `node-b-1` et le DNS peut viser l'ancienne machine.
2. Vérifier que la clé de `.env` est encore valide (une clé expire au bout
   de 90 jours au plus). Sinon, en créer une nouvelle : *Settings → Keys →
   Generate auth key*, option **Reusable**.

**Sur les deux PC**

```bash
# 1. Docker et git (Ubuntu / Debian), puis se déconnecter / reconnecter
sudo apt update
sudo apt install -y docker.io docker-compose-v2 git
sudo usermod -aG docker $USER

# 2. Récupérer le projet
git clone https://github.com/gd-islam/projet-messagerie.git
cd projet-messagerie
```

**3. Choisir l'organisation dans `.env`**

| PC | `COMPOSE_PROFILES=` | Commande |
|---|---|---|
| PC 1 (A) | `a` | rien à faire (valeur du dépôt) |
| PC 2 (B) | `b` | `sed -i 's/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=b/' .env` |

Si une nouvelle clé Tailscale a été créée, la mettre dans `TS_AUTHKEY=` sur
les deux PC.

**4. Construire et lancer (sur chaque PC)**

```bash
docker compose build
docker compose up -d
docker logs -f filter-a    # filter-b sur le PC 2 ; attendre « Tous les services
                           # de filtrage sont démarrés. », puis Ctrl+C
```

Le premier démarrage prend environ 10 minutes (construction des images et
téléchargement des signatures ClamAV). Prévoir environ 2 Go de RAM libre par PC.

**5. Vérifier que les deux PC se sont trouvés**

```bash
docker logs bind9-a | grep Voisin    # PC 2 : bind9-b
```

Attendu : `Voisin node-b = 100.x.x.x` (sur le PC 2 : `Voisin node-a = …`).
Le DNS cherche le voisin toutes les 30 secondes : l'ordre de démarrage
des deux PC n'a pas d'importance.

**6. Tester**

```bash
# PC 1
bash scripts/messagerie.sh envoyer alice@organisation-a.test dave@organisation-b.test
# PC 2
bash scripts/messagerie.sh lire dave@organisation-b.test
bash scripts/messagerie.sh envoyer carol@organisation-b.test alice@organisation-a.test
# PC 1
bash scripts/messagerie.sh lire alice@organisation-a.test
# Preuves : "a" sur le PC 1, "b" sur le PC 2
bash scripts/preuves-noeud.sh a
```

Les mots de passe des comptes ne sont pas dans le dépôt (voir section 5) ;
on peut en définir de nouveaux avec `scripts/creer-compte.sh`.

Après une modification de fichier, relancer avec `docker compose up -d`
(tous les services ensemble) plutôt que de redémarrer un seul conteneur :
les conteneurs partagent le réseau de `tailscale-x`.

## 5. Comptes de test

Les mots de passe ne sont jamais publiés : seuls leurs condensés
SHA512-CRYPT sont dans `config/dovecot/organisation-x/users`. Les mots de
passe sont transmis entre membres du binôme hors du dépôt.

Créer ou changer un compte :

```bash
bash scripts/creer-compte.sh eve@organisation-b.test
docker compose restart mail-b
```

## 6. Vérifications essentielles

```bash
# Envoyer (587 + STARTTLS + authentification) puis lire (IMAPS 993)
bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test    # local
bash scripts/messagerie.sh envoyer carol@organisation-b.test alice@organisation-a.test   # B -> A
bash scripts/messagerie.sh lire    dave@organisation-b.test
bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test gtube   # antispam
bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test eicar   # antivirus

# Preuves automatiques du nœud (Tailscale, dig, Postfix, TLS, relais refusé, journaux)
bash scripts/preuves-noeud.sh b        # sur la machine B ("a" sur la machine A)

# DNS à la main
docker exec bind9-b dig @127.0.0.1 organisation-a.test MX
```

Détail de chaque test : [docs/procedures-de-test.md](docs/procedures-de-test.md).

## 7. Arrêter et nettoyer

```bash
docker compose down            # arrête les conteneurs (données conservées)
docker compose down -v         # + supprime les volumes (identité Tailscale, signatures ClamAV)
rm -rf data/mail/organisation-*.test   # supprime les boîtes aux lettres de test
```

Après `down -v`, supprimer aussi l'ancienne machine dans la console
d'administration Tailscale.

## 8. Arborescence

```
compose.yaml            services des deux nœuds (profils a / b)
config/bind9/           image DNS, options communes, zones de A et B
config/postfix/         master.cf commun, main.cf + tables de A et B
config/dovecot/         configuration commune, comptes de A et B
config/filtrage/        image Amavis/SpamAssassin/ClamAV, politique de A et B
config/supervision/     contrôles Gatus (communs aux deux nœuds)
config/mail/            image Postfix + Dovecot
certs/                  CA publique + certificats serveurs
scripts/                tests et génération de preuves
docs/                   architecture, sécurité, procédures de test, preuves
```

## 9. Répartition du travail et aides externes

| Partie | Responsable |
|---|---|
| Organisation A (nœud `node-a`) : Tailscale, Bind9, Postfix, Dovecot, filtrage, certificats, tests et preuves | Islam (membre 1) |
| Organisation B (nœud `node-b`) : déploiement sur le second PC, tests et preuves, politique antispam `D_REJECT` | Binôme (membre 2) |
| Supervision : Gatus (`gatus-a`, `gatus-b`, `config/supervision/gatus.yaml`) | Islam (membre 1) |
| Supervision : Dozzle (journaux des conteneurs) | Binôme (membre 2) |
| Tests inter-domaines entre les deux PC, documentation | Les deux membres |

Aides externes utilisées :

- documentations officielles : Postfix, Dovecot, Bind9, Tailscale, Amavis,
  SpamAssassin, ClamAV, Docker Compose, Gatus, Dozzle ;
- un assistant d'IA (Claude, Anthropic) pour l'aide à la configuration, à
  l'écriture de scripts et à la rédaction de la documentation. Les
  configurations ont été testées par le binôme sur ses deux machines.

## 10. Documentation

- [docs/architecture.md](docs/architecture.md)
- [docs/securite.md](docs/securite.md)
- [docs/procedures-de-test.md](docs/procedures-de-test.md)
- [docs/supervision.md](docs/supervision.md)
- [docs/preuves/](docs/preuves/), [docs/journal.md](docs/journal.md), [docs/historique/](docs/historique/) (première étape)
