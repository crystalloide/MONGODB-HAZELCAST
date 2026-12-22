# TP 7 — Bascule et comportement du client

**Durée** : 40 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : élection, write concern, read concern, read preference

## Objectifs

- Observer une élection pendant qu'une application écrit en continu.
- Comparer un arrêt propre et un arrêt brutal du primaire.
- Voir l'effet du *write concern*, de la *read preference* et des priorités.

Ouvrir **trois terminaux** sur la VM.

## 1. Lancer l'écriture continue (terminal 1)

```bash
docker exec -it toolbox-mongo mongors /formation/mongo/ecriture-continue.js
```

Le script insère un document toutes les 200 ms avec `w: "majority"` et affiche un bilan toutes les
5 secondes, avec le primaire courant. Les *retryable writes* sont actives par défaut : une écriture
interrompue par une élection est rejouée une fois.

## 2. Suivre les élections (terminal 2)

```bash
docker logs -f --since 1s mongo2 2>&1 | jq -cR 'fromjson? | select(.c == "ELECTION" or ((.msg // "") | test("new state|Transition to primary|Stepping down"))) | {t: .t["$date"][11:23], msg: .msg, membre: .attr.hostAndPort, etat: .attr.newState}'
```

## 3. Arrêt propre du primaire (terminal 3)

```bash
cd $LAB/mongo-rs
date +%T; docker compose stop mongo1; date +%T
```

`docker stop` envoie SIGTERM : mongod quitte proprement et cède d'abord sa place (*step down*).
Noter dans le terminal 1 la durée sans écriture et les éventuelles erreurs.

```bash
docker exec toolbox-mongo mongors --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
docker compose start mongo1
```

mongo1 revient en `SECONDARY`, rattrape son retard par l'oplog, puis reprend la place de primaire
(priorité 2 : *priority takeover*). L'observer dans le terminal 2.

## 4. Arrêt brutal du primaire

```bash
docker exec toolbox-mongo mongors --eval 'db.hello().primary'
date +%T; docker kill mongo1
```

Sans *step down*, les secondaires attendent `electionTimeoutMillis` (10 s) sans battement de cœur
avant de lancer l'élection. Comparer la durée de l'interruption avec l'étape 3.

```bash
docker exec toolbox-mongo mongors --eval 'rs.conf().settings.electionTimeoutMillis'
docker compose start mongo1
```

Arrêter le script du terminal 1 (Ctrl+C) et lire le bilan : nombre d'écritures, nombre d'erreurs.

## 5. Write concern

```bash
docker compose stop mongo3
docker exec -it toolbox-mongo mongors
```

```javascript
use supervision
// 2 membres sur 3 : la majorité (2) est atteinte
db.essais.insertOne({ test: "majority" }, { writeConcern: { w: "majority", wtimeout: 3000 } })
// 3 acquittements demandés, impossible avec un membre arrêté
db.essais.insertOne({ test: "w3" }, { writeConcern: { w: 3, wtimeout: 3000 } })
// L'écriture a pourtant eu lieu sur le primaire : le write concern ne l'annule pas
db.essais.find({ test: "w3" })
db.adminCommand({ getDefaultRWConcern: 1 })
exit
```

```bash
docker compose start mongo3
```

## 6. Read preference

```bash
docker exec -it toolbox-mongo bash
mongosh --quiet "$(uri-rs)&readPreference=secondaryPreferred" \
        --eval 'db.getSiblingDB("supervision").activites.find({ flux: "PAIE" }).limit(1).explain().serverInfo.host'
mongosh --quiet "$(uri-rs)" \
        --eval 'db.getSiblingDB("supervision").activites.find({ flux: "PAIE" }).limit(1).explain().serverInfo.host'
exit
```

La première requête est servie par un secondaire, la seconde par le primaire (`primary` par défaut).
Lire sur un secondaire décharge le primaire, mais les données peuvent être en retard.

## 7. Changer une priorité

```bash
docker exec -it toolbox-mongo mongors
```

```javascript
cfg = rs.conf()
cfg.members[2].priority = 5          // mongo3
rs.reconfig(cfg)
sleep(15000); db.hello().primary     // mongo3:27017
cfg = rs.conf(); cfg.members[2].priority = 1; rs.reconfig(cfg)
sleep(15000); db.hello().primary     // retour sur mongo1 (priorité 2)
exit
```

## Résultats attendus

| Scénario | Interruption des écritures |
|---|---|
| Arrêt propre (`docker stop`) | 1 à 3 s, souvent sans erreur grâce aux retryable writes |
| Arrêt brutal (`docker kill`) | 10 à 15 s, quelques erreurs visibles |
| `w: 3` avec un membre arrêté | `WriteConcernError` (wtimeout), écriture présente sur le primaire |

## Questions

1. Pourquoi l'arrêt brutal coûte-t-il plus de 10 secondes ?
2. Pourquoi ne pas fixer `w: 3` sur un Replica Set de 3 membres ?
3. Quel risque à lire avec `secondaryPreferred` dans une application de supervision ?

<details><summary>Réponses</summary>

1. Les secondaires ne savent pas que le primaire est mort : ils attendent `electionTimeoutMillis`
   (10 s) sans battement de cœur, puis l'élection et la découverte du nouveau primaire par le client.
2. La perte d'un seul membre bloque toutes les écritures (délai dépassé à chaque écriture) :
   `majority` garantit la durabilité tout en tolérant une panne.
3. Lire des données en retard (retard de réplication), par exemple un statut encore « EN_COURS » déjà
   passé à « OK ». À réserver aux rapports qui tolèrent ce décalage.

</details>

## Fin du TP

Vérifier que mongo1 est revenu primaire et que les 3 membres sont `healthy` (`docker compose ps`).
