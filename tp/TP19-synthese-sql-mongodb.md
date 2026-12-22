# TP 19 (optionnel) — Hazelcast SQL sur MongoDB

**Durée** : 30 min · **Jour 3** · **Environnement** : stacks `mongo-rs` et `hz-cluster` reliées · **Point du programme** : synthèse

## Objectifs

- Relier les deux stacks par un réseau commun.
- Charger le connecteur MongoDB dans les membres Hazelcast.
- Interroger la collection `supervision.activites` du Replica Set en SQL depuis Hazelcast.

Le connecteur MongoDB fonctionne en édition Community (vérifié en 5.6.0 : création de la
*data connection* et du *mapping*). La gestion des droits SQL (`permissions`) est réservée à
l'édition Enterprise.

## 1. Démarrer les deux stacks

```bash
cd $LAB/mongo-rs && docker compose up -d && docker compose ps
docker exec toolbox-mongo mongors --eval 'db.getSiblingDB("supervision").activites.countDocuments()'
cd $LAB/hz-cluster && docker compose ps
```

Mémoire : les deux stacks ensemble occupent environ 5 Go (`free -h`).

## 2. Préparer le connecteur et la confiance TLS

```bash
cd $LAB
synthese/preparer-connecteur.sh
ls -l synthese/user-lib/ secrets/truststore.p12
```

Le script :

- extrait `hazelcast-jet-mongodb-5.6.0.jar` de la distribution complète de Hazelcast (le pilote
  MongoDB y est intégré) ;
- crée un *truststore* Java contenant la CA de la formation : le pilote Java n'accepte pas l'option
  `tlsCAFile` des chaînes de connexion.

## 3. Relier les membres au Replica Set

```bash
cd $LAB/hz-cluster
cat ../synthese/compose.hz-mongo.yaml
docker compose -f compose.yaml -f ../synthese/compose.hz-mongo.yaml up -d --force-recreate
docker compose ps
docker inspect -f '{{.Name}} {{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' hz1
docker exec hz1 ls /opt/hazelcast/bin/user-lib/
```

## 4. Requêtes SQL

```bash
docker exec -it toolbox-hz clc
```

Coller les requêtes de `synthese/requetes.sql` une par une :

```sql
CREATE OR REPLACE DATA CONNECTION mongoFormation
TYPE Mongo
SHARED
OPTIONS (
  'connectionString' = 'mongodb://fusion:Fusion2027@mongo1:27017,mongo2:27017,mongo3:27017/?replicaSet=rs0&authSource=admin&tls=true',
  'database' = 'supervision'
);

CREATE OR REPLACE MAPPING activites (
  _id OBJECT,
  flux VARCHAR,
  partenaire VARCHAR,
  statut VARCHAR,
  duree_ms INT
)
DATA CONNECTION mongoFormation;

SELECT flux, statut, COUNT(*) AS executions, AVG(duree_ms) AS duree_moyenne
FROM activites
GROUP BY flux, statut
ORDER BY flux, statut;
```

Puis, par exemple :

```sql
SELECT partenaire, COUNT(*) AS echecs FROM activites WHERE statut = 'KO'
GROUP BY partenaire ORDER BY echecs DESC LIMIT 5;
SHOW MAPPINGS;
```

Côté MongoDB, les requêtes arrivent avec le compte `fusion` :

```bash
docker logs --since 5m mongo1 2>&1 | jq -cR 'fromjson? | select(.c == "ACCESS") | {msg: .msg, user: .attr.principalName, remote: .attr.remote}' | tail -3
docker logs --since 5m mongo1 2>&1 | jq -cR 'fromjson? | select(.msg == "client metadata") | .attr.doc.driver' | sort | uniq -c
```

## Pistes si une étape échoue

| Symptôme | Vérification |
|---|---|
| `Timed out while waiting for a server` | les membres sont-ils sur `mongo-reseau` ? `docker exec hz1 getent hosts mongo1` |
| `PKIX path building failed` | truststore absent ou mal monté : `docker exec hz1 ls -l /etc/hazelcast/truststore.p12` |
| `Authentication failed` | compte `fusion`, `authSource=admin` dans la chaîne de connexion |
| type `Mongo` inconnu | le jar n'est pas dans `/opt/hazelcast/bin/user-lib/` |

## Questions

1. Hazelcast copie-t-il les données de MongoDB ?
2. Quel usage en production pour ce type de lien ?

<details><summary>Réponses</summary>

1. Non : le *mapping* décrit la collection, chaque requête lit MongoDB à travers le pilote. Pour
   garder les données en mémoire, il faut un MapStore ou un pipeline Jet qui alimente une IMap.
2. Charger une map au démarrage depuis la base de référence (MapStore), réconcilier des données des
   deux systèmes, ou alimenter Hazelcast à partir des *change streams* MongoDB.

</details>

## Fin du TP

```bash
cd $LAB/hz-cluster && docker compose up -d --force-recreate
cd $LAB && bin/tout-arreter.sh
```
