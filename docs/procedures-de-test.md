# Procédures de test

Prérequis communs : `docker compose up -d` sur chaque machine, les deux nœuds
connectés au même tailnet, `filter-x` démarré (premier démarrage : attendre
le téléchargement ClamAV). Les commandes sont lancées depuis la racine du
dépôt. Remplacer `b` par `a` sur la machine A.

Pour enregistrer le résultat observé d'un test :
`commande 2>&1 | tee docs/preuves/<nom>-$(date +%Y%m%d-%H%M).txt`.
`bash scripts/preuves-noeud.sh b` génère d'un coup les preuves des tests 1, 2 et 7.

---

## Test 1 — Connectivité Tailscale

- **Objectif** : les deux nœuds communiquent dans le même tailnet.
- **Commandes** : `docker exec tailscale-b tailscale status` puis
  `docker exec tailscale-b tailscale ping --c 3 $(docker exec bind9-b ip-voisin)`
- **Attendu** : `node-a` et `node-b` listés ; `pong from node-a (100.x.x.x)`.
- **Interprétation** : le tunnel WireGuard est établi (direct ou via relais DERP).

## Test 2 — Résolution DNS (A, NS, MX des deux domaines)

- **Objectif** : chaque nœud résout sa zone et celle de l'autre organisation.
- **Commandes** (sur chaque nœud) :
  ```
  docker exec bind9-b dig @127.0.0.1 organisation-a.test NS +noall +answer
  docker exec bind9-b dig @127.0.0.1 organisation-a.test MX +noall +answer
  docker exec bind9-b dig @127.0.0.1 mail.organisation-a.test A +noall +answer
  (idem pour organisation-b.test)
  ```
- **Attendu** : `NS ns1.organisation-x.test.`, `MX 10 mail.organisation-x.test.`,
  `A` = adresse Tailscale du nœud concerné.
- **Interprétation** : zone locale = réponse autoritaire ; zone voisine =
  transfert conditionnel vers le Bind9 de l'autre nœud.

## Test 3 — Échange local (même organisation)

- **Commandes** :
  ```
  bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test
  bash scripts/messagerie.sh lire dave@organisation-b.test
  ```
- **Attendu** : `Message accepté`, puis le sujet `TEST-NORMAL-...` dans l'INBOX de dave.
- **Journal** : `docker exec mail-b grep "dave@organisation-b.test" /var/log/mail.log | tail`
  → `status=sent (250 2.0.0 ... Saved)`.

## Test 4 — Échange inter-domaines dans chaque sens

- **B → A** (machine B) :
  `bash scripts/messagerie.sh envoyer carol@organisation-b.test alice@organisation-a.test`
  puis (machine A) `bash scripts/messagerie.sh lire alice@organisation-a.test`.
- **A → B** (machine A) :
  `bash scripts/messagerie.sh envoyer alice@organisation-a.test dave@organisation-b.test`
  puis (machine B) `bash scripts/messagerie.sh lire dave@organisation-b.test`.
- **Journal attendu (émetteur)** :
  `Trusted TLS connection established to mail.organisation-a.test[100.x]:25`
  puis `relay=mail.organisation-a.test[100.x]:25 ... status=sent`.
- **Interprétation** : MX trouvé par DNS, livraison SMTP chiffrée par le tailnet.

## Test 5 — Consultation IMAPS chiffrée et authentifiée

- **Commande** : `bash scripts/messagerie.sh lire dave@organisation-b.test`
  (ou `openssl s_client -connect <ip-B>:993 -CAfile certs/ca/organisation-root-ca.crt -verify_hostname mail.organisation-b.test`).
- **Attendu** : `Connexion TLS OK (TLSv1.3), certificat ... vérifié`,
  `Authentification ... OK`.

## Test 6 — Soumission SMTP 587 avec authentification et TLS

- **Commande** : `bash scripts/messagerie.sh envoyer ...` (STARTTLS puis AUTH).
- **Contre-test** : sans TLS, `EHLO` sur 587 n'annonce pas `AUTH` et
  `MAIL FROM` est refusé (`530 5.7.0 Must issue a STARTTLS command first`).
- **Journal** : `postfix/submission/smtpd ... TLS connection established`,
  `sasl_method=PLAIN, sasl_username=carol@organisation-b.test`.

## Test 7 — Refus d'un relais non autorisé

- **Commande** : section 7 de `bash scripts/preuves-noeud.sh b`
  (client non authentifié sur le port 25 : `RCPT TO:<victime@externe.test>`).
- **Attendu** : `554 5.7.1 <victime@externe.test>: Relay access denied`.
- **Interprétation** : `reject_unauth_destination` ; le serveur n'est pas un relais ouvert.

## Test 8 — Antispam (GTUBE)

- **Commandes** :
  ```
  bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test gtube
  docker exec mail-b grep "Reject.*spam" /var/log/mail.log | tail -1
  docker exec filter-b sh -c "find /var/lib/amavis/virusmails -name 'spam-*' | tail -1"
  ```
- **Attendu** : `554 5.7.0 Reject, id=... - spam` (`status=bounced`), un nouveau
  fichier `spam-*.gz` en quarantaine ; le message n'arrive pas chez dave.
- **Interprétation** : SpamAssassin (via Amavis) donne un score très élevé à
  GTUBE (≥ 10, niveau « kill ») ; politique `D_REJECT` = rejet + quarantaine.

## Test 9 — Antivirus (EICAR)

- **Commandes** :
  ```
  bash scripts/messagerie.sh envoyer carol@organisation-b.test dave@organisation-b.test eicar
  docker exec mail-b grep INFECTED /var/log/mail.log | tail -1
  docker exec filter-b find /var/lib/amavis/virusmails -type f | tail -1
  ```
- **Attendu** : `554 5.7.0 Reject ... INFECTED: Eicar-Test-Signature`
  (`status=bounced`) et un nouveau fichier en quarantaine. Le message n'arrive pas chez dave.
- **Interprétation** : ClamAV détecte EICAR ; politique `D_REJECT` + quarantaine.

---

## Résultats observés (essai du 28/11/2026, les deux nœuds sur une même machine)

| Test | Résultat |
|---|---|
| 1 | `pong from node-a (100.104.64.49)` |
| 2 | A/NS/MX des deux domaines résolus depuis `bind9-a` et `bind9-b` |
| 3 | carol → dave : `status=sent ... Saved` |
| 4 | B → A et A → B : `Trusted TLS connection established ...:25`, `status=sent` |
| 5 | IMAPS TLSv1.3, certificat vérifié, authentification OK |
| 6 | 587 STARTTLS TLSv1.3 + AUTH OK |
| 7 | `554 5.7.1 Relay access denied` |
| 8 | `554 5.7.0 Reject ... - spam`, fichier `spam-*.gz` en quarantaine (nœuds A et B) |
| 9 | `554 5.7.0 Reject ... INFECTED: Eicar-Test-Signature`, quarantaine créée |

À refaire sur les deux machines réelles et à enregistrer dans `docs/preuves/`.
