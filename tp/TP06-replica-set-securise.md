# TP 6 — Replica Set sécurisé

**Durée** : 60 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : Replica Set, authentification interne

## Objectifs

- Déployer un Replica Set de 3 membres 8.3.13 avec keyFile (authentification interne) et TLS.
- L'initialiser avec des noms d'hôtes, créer les comptes sur le primaire.
- Vérifier l'état, la configuration et la réplication d'une écriture.

## Architecture

```
            réseau Docker mongo-reseau
  ┌──────────┐   ┌──────────┐   ┌──────────┐   ┌───────────────┐
  │  mongo1  │   │  mongo2  │   │  mongo3  │   │ toolbox-mongo │
  │ 27017    │   │ 27017    │   │ 27017    │   │ mongosh, outils│
  └────┬─────┘   └────┬─────┘   └────┬─────┘   └───────────────┘
   VM:27017       VM:27018       VM:27019        (/formation = dépôt)
```

Chaque membre : même `mongod.conf` (monté en lecture seule), même keyFile, son propre certificat.
Le point d'entrée copie keyFile et clé privée dans `/run/mongo-secrets` avec les droits 400 et le
propriétaire `mongod`, puis lance mongod au premier plan (pas de systemd dans un conteneur).

## 1. Arrêter l'instance native

```bash
sudo systemctl disable --now mongod
sudo ss -ltn | grep -c 27017 || echo "port 27017 libre"
```

## 2. Générer le keyFile et les certificats des membres

```bash
cd $LAB
bin/generer-keyfile.sh
bin/generer-certificats.sh mongo1 mongo2 mongo3 mongo4
ls -l secrets secrets/tls
openssl x509 -in secrets/tls/mongo2.pem -noout -ext subjectAltName
```

## 3. Démarrer les membres

```bash
cd $LAB/mongo-rs
cat conf/mongod.conf
docker compose up -d
docker compose ps                         # attendre « healthy » pour les 3 membres
docker compose logs mongo1 | tail -5
docker exec mongo1 ls -l /run/mongo-secrets
```

## 4. Initialiser le Replica Set

Aucun utilisateur n'existe : l'exception localhost permet `rs.initiate()` et la création du premier
compte, **depuis le conteneur**.

```bash
docker exec -it mongo1 mongosh --tls --tlsCAFile /run/mongo-secrets/ca.pem --host localhost
```

```javascript
rs.initiate({
  _id: "rs0",
  members: [
    { _id: 0, host: "mongo1:27017", priority: 2 },
    { _id: 1, host: "mongo2:27017" },
    { _id: 2, host: "mongo3:27017" }
  ]
})
// Attendre quelques secondes que l'invite devienne rs0 [direct: primary]
rs.status().members.map(m => m.name + " " + m.stateStr)

use admin
db.createUser({ user: "admin", pwd: "Formation2027", roles: [ { role: "root", db: "admin" } ] })
db.auth("admin", "Formation2027")
db.createUser({ user: "fusion", pwd: "Fusion2027",
  roles: [ { role: "readWrite", db: "supervision" }, { role: "dbAdmin", db: "supervision" } ] })
db.createUser({ user: "monitoring", pwd: "Monitoring2027", roles: [ { role: "clusterMonitor", db: "admin" } ] })
exit
```

> **Rattrapage** : `mongo-rs/scripts/initialiser-rs.sh` fait les mêmes opérations.

Pourquoi des noms d'hôtes (`mongo1:27017`) et pas des IP ? Les clients reçoivent ces noms dans la
liste des membres et s'y connectent : ils doivent être résolubles et figurer dans les certificats.

## 5. Se connecter au Replica Set depuis la toolbox

```bash
docker exec -it toolbox-mongo bash
mongors                                   # mongosh sur rs0, TLS, compte admin
```

```javascript
rs.status().members.map(m => ({ nom: m.name, etat: m.stateStr, sante: m.health, optime: m.optimeDate }))
rs.conf()
db.hello().primary
rs.printReplicationInfo()                 // taille et fenêtre de l'oplog
```

## 6. Vérifier la réplication

```javascript
use supervision
db.essais.insertOne({ message: "écrit sur le primaire", le: new Date() }, { writeConcern: { w: "majority" } })
exit
```

```bash
# Lecture directe sur un secondaire (mongomembre : connexion directe à un membre)
mongomembre mongo3 --eval 'db.getMongo().setReadPref("secondary"); db.getSiblingDB("supervision").essais.find().toArray()'

# Sans compte, un secondaire refuse aussi les lectures : l'exception localhost est fermée partout
mongosh --quiet "mongodb://mongo2:27017/?tls=true&tlsCAFile=/formation/secrets/tls/ca.pem&directConnection=true" \
        --eval 'db.adminCommand({ listDatabases: 1 })'
```

## 7. Charger le jeu de données dans le Replica Set

Toujours dans la toolbox :

```bash
cd /formation
[ -f datasets/journal-activite.ndjson ] || python3 datasets/generer-journal.py 100000
mongoimport --uri "$(MONGO_UTILISATEUR=fusion MONGO_MDP=Fusion2027 uri-rs)" \
            --db supervision --collection activites --file datasets/journal-activite.ndjson
mongors --eval 'db.getSiblingDB("supervision").activites.createIndex({ flux: 1, statut: 1, horodatage: -1 })'
mongors --eval 'db.getSiblingDB("supervision").activites.countDocuments()'
exit
```

## 8. Observer l'authentification interne

```bash
docker logs mongo2 2>&1 | jq -cR 'fromjson? | select(.c == "ACCESS") | {msg: .msg, user: .attr.principalName, mech: .attr.mechanism}' | tail -3
```

> Le journal de mongod sort sur la sortie standard du conteneur, en JSON. `jq -R 'fromjson?'` ignore
> les lignes qui ne sont pas du JSON (message du point d'entrée).

Les membres s'authentifient entre eux avec l'utilisateur interne `__system` (keyFile).

## Résultats attendus

- `rs.status()` : un `PRIMARY` (mongo1, priorité 2) et deux `SECONDARY`, `health: 1`.
- L'écriture est lisible sur mongo3.
- Sans compte, `listDatabases` est refusé sur tous les membres.
- `supervision.activites` contient 100 000 documents.

## Questions

1. Que se passerait-il si un membre démarrait avec un autre keyFile ?
2. Pourquoi un nombre impair de membres votants ?
3. Le keyFile suffit-il à sécuriser le trafic entre membres ?

<details><summary>Réponses</summary>

1. Il démarre, mais les autres membres refusent son authentification : il reste hors du Replica Set
   (panne m4 du TP 11).
2. L'élection demande une majorité stricte des votants. Avec 3 votants, on tolère la perte d'un
   membre ; avec 4, toujours un seul : le 4e votant n'apporte rien et un partage 2/2 bloque tout.
3. Non : il authentifie les membres, il ne chiffre pas. Ici TLS chiffre aussi le trafic interne
   (`requireTLS`). L'authentification interne par certificat x.509 remplace le keyFile en production.

</details>

## Fin du TP

Laisser la stack démarrée : elle sert jusqu'au TP 11.
