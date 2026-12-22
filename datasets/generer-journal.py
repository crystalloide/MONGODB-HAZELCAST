#!/usr/bin/env python3
"""Génère un journal d'activité horodaté au format NDJSON (JSON étendu MongoDB).

Simule la base de supervision des activités d'une plateforme d'échanges (type Axway Fusion) :
un document par exécution de flux.

Usage : python3 datasets/generer-journal.py [nombre] [fichier]
        (défaut : 100000 documents dans datasets/journal-activite.ndjson)
Import : mongoimport --db supervision --collection activites --file datasets/journal-activite.ndjson
"""
import json
import random
import sys
from datetime import datetime, timedelta, timezone

NOMBRE = int(sys.argv[1]) if len(sys.argv) > 1 else 100_000
FICHIER = sys.argv[2] if len(sys.argv) > 2 else "datasets/journal-activite.ndjson"

random.seed(2027)  # graine fixe : le même jeu de données sur toutes les VM
FLUX = {"FACTURES": 0.25, "COMMANDES": 0.30, "PAIE": 0.05, "STOCKS": 0.25, "EDI-CLIENTS": 0.15}
PROTOCOLES = ["SFTP", "AS2", "HTTPS", "PESIT", "MQ"]
NOEUDS = ["fusion-01", "fusion-02", "fusion-03"]
ERREURS = ["Délai dépassé chez le partenaire", "Certificat du partenaire expiré",
           "Fichier vide", "Format non conforme", "Connexion refusée"]
fin = datetime(2026, 12, 1, tzinfo=timezone.utc)
debut = fin - timedelta(days=30)
noms_flux = list(FLUX)
poids = list(FLUX.values())

with open(FICHIER, "w", encoding="utf-8") as f:
    for i in range(NOMBRE):
        h = debut + timedelta(seconds=random.randint(0, 30 * 86400))
        flux = random.choices(noms_flux, poids)[0]
        tirage = random.random()
        statut = "OK" if tirage < 0.93 else ("KO" if tirage < 0.98 else "EN_COURS")
        doc = {
            "horodatage": {"$date": h.strftime("%Y-%m-%dT%H:%M:%S.000Z")},
            "flux": flux,
            "partenaire": f"PART-{random.randint(0, 249):03d}",
            "protocole": random.choice(PROTOCOLES),
            "noeud": random.choice(NOEUDS),
            "statut": statut,
            "duree_ms": int(random.lognormvariate(6, 1.1)),
            "taille_octets": int(random.lognormvariate(10, 1.5)),
            "identifiant": f"{flux[:3]}-{h:%Y%m%d}-{i:07d}",
        }
        if statut == "KO":
            doc["erreur"] = random.choice(ERREURS)
        f.write(json.dumps(doc, ensure_ascii=False) + "\n")

print(f"{NOMBRE} documents écrits dans {FICHIER}")
