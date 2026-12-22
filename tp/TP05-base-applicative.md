# TP 5 — Une base gérée par une application

**Durée** : 45 min · **Jour 1** · **Environnement** : VM, installation native · **Point du programme** : fonctionnement de base

## Objectifs

- Importer un journal d'activité horodaté, comme la base de supervision gérée par Axway Fusion.
- Écrire les requêtes courantes (CRUD) et lire leurs plans d'exécution.
- Créer l'index adapté, puis un index TTL pour la rétention.
- Mesurer tailles de données et d'index.

Le DBA ne conçoit pas ce schéma (l'application le gère), mais il doit savoir lire les requêtes,
repérer celles qui parcourent toute la collection et vérifier la place occupée.

## 1. Générer et importer le jeu de données

```bash
cd $LAB
python3 datasets/generer-journal.py 100000
head -2 datasets/journal-activite.ndjson | jq .

IP=$(hostname -I | awk '{print $1}')
mongoimport --uri "mongodb://fusion:Fusion2027@${IP}:27017/supervision?authSource=admin&tls=true&tlsCAFile=/etc/mongodb/tls/ca.pem" \
            --collection activites --file datasets/journal-activite.ndjson --numInsertionWorkers 2
```

Chaque document représente l'exécution d'un flux : horodatage, flux, partenaire, protocole, nœud,
statut, durée, taille, et un message d'erreur pour les échecs.

## 2. Requêtes CRUD

```bash
mgo supervision        # alias créé au TP 4
```

```javascript
db.activites.countDocuments()
db.activites.findOne()
db.activites.distinct("flux")

// Les 5 derniers échecs du flux FACTURES
db.activites.find({ flux: "FACTURES", statut: "KO" }, { _id: 0, horodatage: 1, partenaire: 1, erreur: 1 })
            .sort({ horodatage: -1 }).limit(5)

// Taux d'échec par flux
db.activites.aggregate([
  { $group: { _id: "$flux", total: { $sum: 1 }, ko: { $sum: { $cond: [ { $eq: [ "$statut", "KO" ] }, 1, 0 ] } } } },
  { $project: { total: 1, ko: 1, taux: { $round: [ { $multiply: [ { $divide: [ "$ko", "$total" ] }, 100 ] }, 2 ] } } },
  { $sort: { taux: -1 } }
])

// Mise à jour et suppression ciblées
db.activites.updateMany({ statut: "EN_COURS", horodatage: { $lt: ISODate("2026-11-15") } }, { $set: { statut: "KO", erreur: "Abandon" } })
db.activites.deleteMany({ flux: "TEST" })
```

## 3. Lire un plan d'exécution

```javascript
const q = { flux: "FACTURES", statut: "KO" };
const e1 = db.activites.find(q).sort({ horodatage: -1 }).limit(5).explain("executionStats");
e1.queryPlanner.winningPlan
e1.executionStats.totalDocsExamined     // ≈ 100 000 : COLLSCAN
e1.executionStats.executionTimeMillis
```

Créer l'index en suivant la règle **égalité, tri, intervalle** (ESR) :

```javascript
db.activites.createIndex({ flux: 1, statut: 1, horodatage: -1 })
const e2 = db.activites.find(q).sort({ horodatage: -1 }).limit(5).explain("executionStats");
e2.queryPlanner.winningPlan               // IXSCAN, sans étape SORT
e2.executionStats.totalDocsExamined       // 5
e2.executionStats.totalKeysExamined
```

Vérifier dans le journal que le profiler a enregistré la première requête (plus de 100 ms) :

```javascript
db.system.profile.find({ ns: "supervision.activites" }, { ts: 1, millis: 1, planSummary: 1 }).sort({ ts: -1 }).limit(3)
```

## 4. Index TTL pour la rétention

Une collection de notifications à conserver 2 minutes :

```javascript
db.notifications.createIndex({ creeLe: 1 }, { expireAfterSeconds: 120 })
for (let i = 0; i < 1000; i++) db.notifications.insertOne({ creeLe: new Date(), message: "notification " + i })
db.notifications.countDocuments()
// Attendre 2 à 3 minutes (la tâche TTL passe toutes les 60 secondes)
db.notifications.countDocuments()
db.serverStatus().metrics.ttl
```

> Sur la base de supervision du client, un index TTL sur l'horodatage est le moyen standard de limiter
> la rétention. À valider avec l'éditeur : c'est l'application qui gère le schéma.

## 5. Mesurer les tailles

```javascript
db.activites.aggregate([ { $collStats: { storageStats: { scale: 1048576 } } } ])
  .toArray()[0].storageStats
// size : données non compressées ; storageSize : sur disque (compression snappy)
// totalIndexSize, indexSizes : taille de chaque index
db.stats(1048576)
```

Dans Compass (connexion du TP 4) : onglets *Documents*, *Explain Plan* et *Indexes* de
`supervision.activites`.

## Résultats attendus

- 100 000 documents importés.
- Avant l'index : `COLLSCAN`, environ 100 000 documents examinés ; après : `IXSCAN`, 5 documents.
- Les notifications disparaissent 2 à 3 minutes après leur insertion.

## Questions

1. Pourquoi l'index `{ statut: 1, flux: 1, horodatage: -1 }` servirait-il aussi cette requête, et
   l'index `{ horodatage: -1, flux: 1, statut: 1 }` beaucoup moins bien ?
2. Quel est le coût d'un index pour l'application ?
3. Que montre l'écart entre `size` et `storageSize` ?

<details><summary>Réponses</summary>

1. Les deux champs d'égalité en tête permettent d'aller directement à la bonne plage de clés, triée
   par horodatage. Avec l'horodatage en tête, MongoDB parcourt les clés dans l'ordre du temps et
   filtre flux et statut au passage.
2. Chaque écriture met à jour chaque index : plus d'écritures disque, plus de cache occupé. Ne garder
   que les index utilisés (`$indexStats`).
3. Le taux de compression de WiredTiger ; la place libérée par les suppressions n'est pas rendue au
   système (elle est réutilisée), `compact` permet de la récupérer.

</details>

## Fin du TP

C'est la fin du travail sur l'instance native. Elle sera arrêtée au début du TP 6.
