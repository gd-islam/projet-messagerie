# Architecture

## 1. Schéma

```
          Machine du membre 1                                Machine du membre 2
 ┌──────────────────────────────────────┐          ┌──────────────────────────────────────┐
 │ Pile réseau partagée de tailscale-a  │          │ Pile réseau partagée de tailscale-b  │
 │                                      │          │                                      │
 │  tailscale-a  (node-a, 100.x.x.x) ◄──┼─ tailnet ┼──► tailscale-b  (node-b, 100.y.y.y)  │
 │  bind9-a   : 53   organisation-a.test│ WireGuard│  bind9-b   : 53   organisation-b.test│
 │  mail-a    : 25 / 587 / 993          │          │  mail-b    : 25 / 587 / 993          │
 │  filter-a  : 10024 (Amavis, local)   │          │  filter-b  : 10024 (Amavis, local)   │
 └──────────────────────────────────────┘          └──────────────────────────────────────┘
   Aucun port publié sur l'hôte : les services ne sont joignables que via le tailnet.
```

`bind9-x`, `mail-x` et `filter-x` utilisent `network_mode: service:tailscale-x` :
ils partagent l'interface `tailscale0` du nœud et communiquent entre eux par
`127.0.0.1`.

## 2. Machines, services et domaines

| Élément | Organisation A | Organisation B |
|---|---|---|
| Nœud Tailscale | `node-a` | `node-b` |
| Adresse Tailscale (28/11/2026) | `100.104.64.49` | `100.110.52.61` |
| Domaine | `organisation-a.test` | `organisation-b.test` |
| Serveur mail | `mail.organisation-a.test` | `mail.organisation-b.test` |
| DNS | `ns1.organisation-a.test` | `ns1.organisation-b.test` |
| Comptes | `alice`, `bob` | `carol`, `dave` |
| Conteneurs | `tailscale-a`, `bind9-a`, `mail-a`, `filter-a` | `tailscale-b`, `bind9-b`, `mail-b`, `filter-b` |

Les adresses réelles sont visibles avec `docker exec tailscale-a tailscale ip -4`
et enregistrées dans les preuves (`scripts/preuves-noeud.sh`).

## 3. DNS

Chaque Bind9 est **primaire** pour sa zone. La zone est générée au démarrage
depuis `config/bind9/organisation-x/db.organisation-x.test.modele` en
remplaçant `__IP_TAILSCALE__` par l'adresse Tailscale du nœud :

```
organisation-a.test.  SOA  ns1.organisation-a.test. admin.organisation-a.test.
organisation-a.test.  NS   ns1.organisation-a.test.
organisation-a.test.  MX   10 mail.organisation-a.test.
ns1                   A    <IP Tailscale de node-a>
mail                  A    <IP Tailscale de node-a>
```

**Zone de l'autre organisation : transfert conditionnel.** Dès que le nœud
voisin est en ligne, `entrypoint.sh` génère :

```
zone "organisation-b.test" { type forward; forward only; forwarders { <IP de node-b>; }; };
```

Choix justifié : simple, sans copie de zone (pas d'AXFR à ouvrir), et la
réponse vient toujours du serveur autoritaire de l'autre organisation.
L'adresse du voisin est obtenue par `tailscale status` (nœud **en ligne**
dont le nom d'hôte est `node-b`), donc rien n'est écrit en dur.

Le conteneur mail utilise ce Bind9 comme résolveur (`config/mail/resolv.conf`
→ `nameserver 127.0.0.1`).

## 4. Flux autorisés

| Flux | Port | Source → destination | Justification |
|---|---|---|---|
| Tailscale (WireGuard) | 41641/UDP + relais DERP | nœud ↔ nœud | tunnel chiffré du tailnet |
| DNS | 53/UDP-TCP | tailnet → Bind9 | résolution des deux zones |
| SMTP entre serveurs | 25/TCP | mail-a ↔ mail-b (100.64.0.0/10 uniquement) | transport inter-domaines |
| Soumission | 587/TCP | clients du tailnet → mail-x | envoi authentifié + TLS |
| IMAPS | 993/TCP | clients du tailnet → mail-x | consultation chiffrée |
| Amavis | 10024/10025 | 127.0.0.1 uniquement | filtrage interne au nœud |
| Supervision Gatus | 8080/TCP | 127.0.0.1 de l'hôte (+ tailnet) → gatus-x | tableau de bord ; Gatus contrôle 53, 25, 587, 993 et ICMP des deux nœuds |
| Journaux Dozzle | 8888/TCP | 127.0.0.1 de l'hôte → dozzle | lecture seule de `/var/run/docker.sock` |

## 5. Chemin d'un message inter-domaines (carol@B → alice@A)

1. Le client de carol se connecte à `mail.organisation-b.test:587`, STARTTLS,
   authentification SASL (Dovecot).
2. Postfix B passe le message à Amavis (`content_filter`, 127.0.0.1:10024) :
   ClamAV + SpamAssassin, puis réinjection sur 127.0.0.1:10025.
3. Postfix B demande le MX de `organisation-a.test` à `bind9-b`, qui le
   transfère à `bind9-a` → `mail.organisation-a.test` → IP Tailscale de A.
4. Postfix B livre à Postfix A sur le port 25 via le tailnet (STARTTLS
   opportuniste, certificat vérifié par la CA du projet).
5. Postfix A accepte (domaine local), passe le message à son Amavis, puis le
   livre à Dovecot par LMTP dans `/var/mail/vhosts/organisation-a.test/alice`.
6. alice lit le message en IMAPS (993).

## 6. Antispam et antivirus

Positionnement : **à l'entrée de chaque serveur**, après acceptation SMTP et
avant la livraison (Postfix `content_filter` → Amavis → réinjection).
Tout message (local, soumis en 587 ou reçu de l'autre organisation) est analysé.

- SpamAssassin : score ≥ 10 (GTUBE) → message rejeté (`554 5.7.0 ... spam`) et mis
  en quarantaine ; score entre 6.31 et 10 → livré, marqué `X-Spam-Flag: YES` + `[SPAM]`.
- ClamAV : virus → message rejeté (`554 5.7.0 ... INFECTED`) et mis en
  quarantaine dans `/var/lib/amavis/virusmails` (conteneur `filter-x`).

Politique : `config/filtrage/organisation-x/99-local`.
