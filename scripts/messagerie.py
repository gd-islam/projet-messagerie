#!/usr/bin/env python3
"""Outil de test de la messagerie (exécuté dans le conteneur testeur).

  messagerie.py envoyer EXPEDITEUR DESTINATAIRE [normal|gtube|eicar]
  messagerie.py lire    UTILISATEUR [NOMBRE]

- Le serveur de chaque adresse est trouvé par DNS : MX du domaine, puis
  enregistrement A, demandés au Bind9 du nœud local (127.0.0.1).
- Envoi : port 587, STARTTLS obligatoire, puis authentification SMTP.
- Lecture : IMAPS (993), certificat vérifié avec la CA du projet.
- Mot de passe : variable d'environnement MDP, sinon demandé au clavier.
"""
import email
import getpass
import imaplib
import os
import smtplib
import socket
import ssl
import subprocess
import sys
import time
from email.header import decode_header, make_header
from email.message import EmailMessage

CA = "/tmp/ca.crt"
GTUBE = "XJS*C4JDBQADN1.NSBN3*2IDNEN*GTUBE-STANDARD-ANTI-UBE-TEST-EMAIL*C.34X"
# Fichier de test EICAR (inoffensif), reconstitué pour ne pas être stocké tel quel.
EICAR = "X5O!P%@AP[4\\PZX54(P^)7CC)7}$" + "EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"

resolutions = {}


def dig(nom, type_):
    sortie = subprocess.run(["dig", "@127.0.0.1", "+short", nom, type_],
                            capture_output=True, text=True, check=True).stdout.split()
    return sortie


def serveur_de(adresse):
    domaine = adresse.split("@", 1)[1]
    mx = dig(domaine, "MX")
    if len(mx) < 2:
        sys.exit(f"ERREUR : pas d'enregistrement MX pour {domaine}")
    hote = mx[1].rstrip(".")
    ips = dig(hote, "A")
    if not ips:
        sys.exit(f"ERREUR : pas d'enregistrement A pour {hote}")
    print(f"[DNS] {domaine} MX -> {hote} -> {ips[0]}")
    resolutions[hote] = ips[0]
    return hote


_getaddrinfo = socket.getaddrinfo


def _resoudre(hote, *args, **kwargs):
    return _getaddrinfo(resolutions.get(hote, hote), *args, **kwargs)


socket.getaddrinfo = _resoudre


def mot_de_passe(utilisateur):
    return os.environ.get("MDP") or getpass.getpass(f"Mot de passe de {utilisateur} : ")


def contexte_tls():
    return ssl.create_default_context(cafile=CA)


def envoyer(expediteur, destinataire, type_="normal"):
    hote = serveur_de(expediteur)
    jeton = time.strftime("%Y%m%d-%H%M%S")
    msg = EmailMessage()
    msg["From"] = expediteur
    msg["To"] = destinataire
    msg["Subject"] = f"TEST-{type_.upper()}-{jeton}"
    if type_ == "gtube":
        msg.set_content(f"Message de test antispam.\n\n{GTUBE}\n")
    else:
        msg.set_content(f"Message de test {type_} de {expediteur} vers {destinataire}.\n")
    if type_ == "eicar":
        msg.add_attachment(EICAR.encode(), maintype="application",
                           subtype="octet-stream", filename="eicar.com")

    mdp = mot_de_passe(expediteur)
    with smtplib.SMTP(hote, 587, timeout=30) as smtp:
        smtp.ehlo()
        smtp.starttls(context=contexte_tls())
        smtp.ehlo()
        print(f"[SMTP] STARTTLS OK ({smtp.sock.version()}), certificat de {hote} vérifié")
        smtp.login(expediteur, mdp)
        print(f"[SMTP] Authentification de {expediteur} : OK")
        refus = smtp.send_message(msg)
    if refus:
        sys.exit(f"ERREUR : destinataires refusés : {refus}")
    print(f"[SMTP] Message accepté par {hote}:587")
    print(f"[SMTP] Sujet : {msg['Subject']}")


def lire(utilisateur, nombre=5):
    hote = serveur_de(utilisateur)
    mdp = mot_de_passe(utilisateur)
    with imaplib.IMAP4_SSL(hote, 993, ssl_context=contexte_tls()) as imap:
        print(f"[IMAPS] Connexion TLS OK ({imap.sock.version()}), certificat de {hote} vérifié")
        imap.login(utilisateur, mdp)
        print(f"[IMAPS] Authentification de {utilisateur} : OK")
        imap.select("INBOX", readonly=True)
        _, donnees = imap.search(None, "ALL")
        ids = donnees[0].split()
        print(f"[IMAPS] INBOX : {len(ids)} message(s). Derniers messages :")
        for i in ids[-nombre:]:
            _, d = imap.fetch(i, "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE X-SPAM-FLAG)])")
            m = email.message_from_bytes(d[0][1])
            spam = m.get("X-Spam-Flag", "-")
            print(f"  - {m.get('Date')} | De : {m.get('From')} | "
                  f"Sujet : {make_header(decode_header(m.get('Subject', '')))} | X-Spam-Flag : {spam}")


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "envoyer":
        envoyer(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "normal")
    elif len(sys.argv) >= 3 and sys.argv[1] == "lire":
        lire(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 5)
    else:
        sys.exit(__doc__)
