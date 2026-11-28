# Guide de test pour l'enseignant

Ce guide permet de reconstruire et de tester la plateforme en une dizaine de
minutes, sans rien configurer à la main. Le détail technique est dans
[README.md](README.md) et dans [docs/](docs/).

## 1. Ce que contient le projet

Deux organisations fictives, chacune sur son propre nœud Tailscale :

| Nœud | Domaine | Comptes de test | Conteneurs |
|---|---|---|---|
| `node-a` | `organisation-a.test` | `alice`, `bob` | `tailscale-a`, `bind9-a`, `mail-a`, `filter-a` |
| `node-b` | `organisation-b.test` | `carol`, `dave` | `tailscale-b`, `bind9-b`, `mail-b`, `filter-b` |

Chaque nœud : Bind9 (DNS autoritaire), Postfix (SMTP 25/587), Dovecot (IMAPS
993), Amavis + SpamAssassin + ClamAV. Aucun port n'est publié sur l'hôte :
tout passe par le tailnet. Les adresses Tailscale ne sont pas écrites dans
les fichiers : elles sont lues au démarrage.

Le binôme a déployé `node-a` et `node-b` sur **deux PC distincts** ; les
preuves sont dans [docs/preuves/](docs/preuves/).

## 2. Prérequis

- Linux avec Docker et Docker Compose v2 (`docker compose version`).
- Accès Internet (téléchargement des images et des signatures ClamAV).
- Environ 4 Go de RAM libres pour lancer les deux organisations (ClamAV).

## 3. Choisir le mode de test

Le fichier `.env` à la racine contrôle tout :

```env
TS_AUTHKEY=tskey-auth-...      # clé Tailscale
COMPOSE_PROFILES=a             # a = organisation A, b = organisation B, a,b = les deux
```

**Recommandé : les deux organisations sur votre machine, dans votre propre tailnet.**

1. Créez une clé dans votre compte Tailscale : *Settings → Keys → Generate
   auth key*, option **Reusable** activée.
2. Modifiez `.env` :
   ```env
   TS_AUTHKEY=<votre clé>
   COMPOSE_PROFILES=a,b
   ```

Avec votre propre tailnet, vos nœuds ne se mélangent pas avec ceux du binôme.
Si vous utilisez la clé fournie dans `.env`, les machines du binôme
(`node-a`, `node-b`) doivent être arrêtées pendant votre test.

## 4. Construire et lancer

```bash
docker compose build
docker compose up -d
```

Au premier lancement, les filtres téléchargent les signatures ClamAV
(quelques minutes). Attendre la ligne `Tous les services de filtrage sont
démarrés.` :

```bash
docker logs -f filter-a      # Ctrl+C pour quitter
docker logs -f filter-b
```

Vérifier que chaque DNS a trouvé l'autre nœud :

```bash
docker compose ps                     # 11 conteneurs "Up"
docker logs bind9-a | grep Voisin     # Voisin node-b = 100.x.x.x
docker logs bind9-b | grep Voisin     # Voisin node-a = 100.x.x.x
```

## 5. Comptes de test

Les mots de passe ne sont pas publiés dans le dépôt (seuls leurs condensés
SHA512-CRYPT y figurent). Ils vous sont communiqués séparément par le binôme.

Vous pouvez aussi définir vos propres mots de passe :

```bash
bash scripts/creer-compte.sh alice@organisation-a.test
bash scripts/creer-compte.sh carol@organisation-b.test
docker compose restart mail-a mail-b
```

## 6. Les 9 tests de la section 5 du cahier des charges

Chaque commande `messagerie.sh` demande le mot de passe du premier compte cité.

| # | Test | Commande | Résultat attendu |
|---|---|---|---|
| 1 | Connectivité Tailscale | `docker exec tailscale-a tailscale ping --c 3 $(docker exec bind9-a ip-voisin)` | `pong from node-b` |
| 2 | DNS A, NS, MX des deux domaines | `docker exec bind9-a dig @127.0.0.1 organisation-b.test MX +short` (idem `NS`, `A` de `mail.`, et depuis `bind9-b`) | `10 mail.organisation-b.test.` |
| 3 | Échange local | `bash scripts/messagerie.sh envoyer alice@organisation-a.test bob@organisation-a.test` | `Message accepté` |
| 4 | Inter-domaines A → B | `bash scripts/messagerie.sh envoyer alice@organisation-a.test carol@organisation-b.test` | `Message accepté` |
| 4 | Inter-domaines B → A | `bash scripts/messagerie.sh envoyer carol@organisation-b.test alice@organisation-a.test` | `Message accepté` |
| 5 | IMAPS chiffré et authentifié | `bash scripts/messagerie.sh lire carol@organisation-b.test` | TLSv1.3, certificat vérifié, message d'alice présent |
| 6 | Soumission 587 + TLS + AUTH | inclus dans chaque `envoyer` | `STARTTLS OK`, `Authentification ... OK` |
| 7 | Relais non autorisé refusé | `bash scripts/preuves-noeud.sh a`, section 7 | `554 5.7.1 Relay access denied` |
| 8 | GTUBE | `bash scripts/messagerie.sh envoyer alice@organisation-a.test bob@organisation-a.test gtube` puis `docker exec mail-a grep "Reject.*spam" /var/log/mail.log` | `554 5.7.0 Reject ... - spam`, message mis en quarantaine |
| 9 | EICAR | `bash scripts/messagerie.sh envoyer alice@organisation-a.test bob@organisation-a.test eicar` puis `docker exec mail-a grep INFECTED /var/log/mail.log` | `554 5.7.0 Reject ... INFECTED: Eicar-Test-Signature` |

Preuve complète d'un nœud (Tailscale, DNS, configuration, certificat, relais,
journaux, quarantaine), enregistrée dans `docs/preuves/` :

```bash
bash scripts/preuves-noeud.sh a
bash scripts/preuves-noeud.sh b
```

Journal de livraison d'un message inter-domaines :

```bash
docker exec mail-a grep -E "TLS connection established to|relay=mail.organisation-b" /var/log/mail.log | tail
```

## 7. Supervision

| Outil | Adresse | Contenu |
|---|---|---|
| Gatus | http://localhost:8080 (A), http://localhost:8081 (B) | DNS, ping Tailscale, SMTP 25, 587, IMAPS 993 (certificats vérifiés) des deux organisations, filtre local |
| Dozzle | http://localhost:8888 | Journaux en direct de tous les conteneurs |

Test de détection : `docker compose stop mail-a`, attendre une minute → 25,
587 et 993 passent au rouge dans Gatus ; `docker compose start mail-a` → retour
au vert. Détails : [docs/supervision.md](docs/supervision.md).

## 8. Arrêter et nettoyer

```bash
docker compose down        # arrêt
docker compose down -v     # arrêt + suppression des volumes (identités Tailscale, signatures ClamAV)
```

Supprimer ensuite les machines `node-a` / `node-b` dans la console Tailscale.

## 9. Documentation

| Document | Contenu |
|---|---|
| [README.md](README.md) | Déploiement, comptes, vérifications, nettoyage |
| [docs/architecture.md](docs/architecture.md) | Schéma, noms, adresses, zones DNS, flux, chemin d'un message |
| [docs/securite.md](docs/securite.md) | Relais, authentification, TLS, certificats, exposition, filtrage, secrets |
| [docs/procedures-de-test.md](docs/procedures-de-test.md) | Les 9 tests : objectif, commandes, attendu, observé, interprétation |
| [docs/supervision.md](docs/supervision.md) | Gatus et Dozzle : contrôles, placement, preuve de détection de panne |
| [docs/preuves/](docs/preuves/) | Résultats horodatés des tests |
