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

Chaque nœud exécute 4 conteneurs : `tailscale-x` (accès au tailnet),
`bind9-x` (DNS), `mail-x` (Postfix + Dovecot) et `filter-x` (Amavis,
SpamAssassin, ClamAV). Les trois derniers partagent la pile réseau du
conteneur Tailscale : **aucun port n'est publié** sur l'hôte ni sur Internet.

Les adresses Tailscale ne sont **jamais écrites en dur** : au démarrage,
`bind9-x` lit l'adresse du nœud et génère sa zone, puis trouve le nœud voisin
dans le tailnet et ajoute un transfert conditionnel vers son DNS.

## 1. Prérequis

- Linux (ou Docker Desktop) avec Docker et Docker Compose v2.
- Une clé d'authentification Tailscale **réutilisable** du même tailnet pour
  les deux machines (Tailscale → Settings → Keys → *Generate auth key*,
  cocher *Reusable*).

## 2. Configuration (une seule fois)

Fichier `.env` à la racine (non publié, voir `.env.example`) :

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

## 4. Comptes de test

Les mots de passe ne sont jamais publiés : seuls leurs condensés
SHA512-CRYPT sont dans `config/dovecot/organisation-x/users`. Les mots de
passe sont transmis entre membres du binôme hors du dépôt.

Créer ou changer un compte :

```bash
bash scripts/creer-compte.sh eve@organisation-b.test
docker compose restart mail-b
```

## 5. Vérifications essentielles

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

## 6. Arrêter et nettoyer

```bash
docker compose down            # arrête les conteneurs (données conservées)
docker compose down -v         # + supprime les volumes (identité Tailscale, signatures ClamAV)
rm -rf data/mail/organisation-*.test   # supprime les boîtes aux lettres de test
```

Après `down -v`, supprimer aussi l'ancienne machine dans la console
d'administration Tailscale.

## 7. Arborescence

```
compose.yaml            services des deux nœuds (profils a / b)
config/bind9/           image DNS, options communes, zones de A et B
config/postfix/         master.cf commun, main.cf + tables de A et B
config/dovecot/         configuration commune, comptes de A et B
config/filtrage/        image Amavis/SpamAssassin/ClamAV, politique de A et B
config/mail/            image Postfix + Dovecot
certs/                  CA publique + certificats serveurs
scripts/                tests et génération de preuves
docs/                   architecture, sécurité, procédures de test, preuves
```

## 8. Documentation

- [docs/architecture.md](docs/architecture.md)
- [docs/securite.md](docs/securite.md)
- [docs/procedures-de-test.md](docs/procedures-de-test.md)
- [docs/preuves/](docs/preuves/), [docs/journal.md](docs/journal.md)
