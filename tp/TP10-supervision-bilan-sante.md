# TP 10 — Supervision et bilan de santé

**Durée** : 45 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : supervision, bilan de santé

## Objectifs

- Suivre l'activité en temps réel avec `mongostat` et `mongotop`.
- Trouver une requête lente (profiler, `currentOp`) et l'arrêter (`killOp`).
- Mesurer le retard de réplication et filtrer les journaux JSON avec `jq`.
- Dérouler un bilan de santé réutilisable sur le cluster du client.

## 1. Générer de l'activité

```bash
cd $LAB/mongo-rs
docker compose --profile appli up -d appli
docker exec -d toolbox-mongo bash -c 'DUREE_S=1200 mongors /formation/mongo/charge.js > /tmp/charge.log 2>&1'
```

## 2. mongostat et mongotop

```bash
docker exec -it toolbox-mongo bash
mongostat --uri "$(uri-rs)" --discover 5        # une ligne par membre toutes les 5 s ; Ctrl+C
mongotop --uri "$(uri-rs)" 5                     # temps passé par collection ; Ctrl+C
```

Repérer : `insert`, `query` et `command` par seconde ; `dirty` et `used` (cache WiredTiger) ;
`qrw`/`arw` (files d'attente) ; `repl` (PRI/SEC) ; `conn`.

> Avec le compte de supervision : `MONGO_UTILISATEUR=monitoring MONGO_MDP=Monitoring2027 mongostat --uri "$(MONGO_UTILISATEUR=monitoring MONGO_MDP=Monitoring2027 uri-rs)" --discover`.

## 3. Trouver et arrêter une requête lente

Lancer une requête volontairement lente en arrière-plan :

```bash
nohup mongors /formation/mongo/requete-lente.js > /tmp/lente.log 2>&1 &
mongors
```

```javascript
// Opérations en cours depuis plus de 2 secondes
db.currentOp({ active: true, secs_running: { $gte: 2 } }).inprog
  .map(o => ({ opid: o.opid, secs: o.secs_running, ns: o.ns, comment: o.command && o.command.comment, plan: o.planSummary }))

// Retrouver la requête par son commentaire et l'arrêter
const op = db.currentOp({ "command.comment": "tp10-requete-lente" }).inprog[0]
op.opid
db.killOp(op.opid)
```

```bash
exit
cat /tmp/lente.log        # « operation was interrupted »
```

Les requêtes plus longues que 100 ms sont aussi enregistrées par le profiler (mode `slowOp`) :

```bash
mongors --eval 'db.getSiblingDB("supervision").system.profile.find({}, { ts: 1, op: 1, millis: 1, planSummary: 1, ns: 1 }).sort({ millis: -1 }).limit(5).toArray()'
```

## 4. Retard de réplication

```bash
mongors --eval 'rs.printSecondaryReplicationInfo()'
exit
```

Créer un retard en suspendant un secondaire 30 secondes (depuis la VM) :

```bash
docker pause mongo3; sleep 30
docker exec toolbox-mongo mongors --eval 'rs.printSecondaryReplicationInfo()'
docker unpause mongo3; sleep 5
docker exec toolbox-mongo mongors --eval 'rs.printSecondaryReplicationInfo()'
```

## 5. Journaux JSON et jq

```bash
# Requêtes lentes : collection, durée, plan
docker logs --since 10m mongo1 2>&1 | jq -cR 'fromjson? | select(.msg == "Slow query") | {ns: .attr.ns, ms: .attr.durationMillis, plan: .attr.planSummary}' | tail -5

# Répartition des messages par composant et par gravité
docker logs --since 10m mongo1 2>&1 | jq -rR 'fromjson? | "\(.s) \(.c)"' | sort | uniq -c | sort -rn | head

# Avertissements et erreurs uniquement
docker logs --since 1h mongo1 2>&1 | jq -cR 'fromjson? | select(.s == "W" or .s == "E" or .s == "F") | {t: .t["$date"], c: .c, msg: .msg}' | tail
```

Sur les serveurs du client, la même chose s'applique au fichier : `jq -c '...' /var/log/mongodb/mongod.log`.

## 6. Bilan de santé

```bash
docker exec toolbox-mongo mongors /formation/mongo/bilan-sante.js
```

Le refaire avec le compte de supervision, en lecture seule :

```bash
docker exec -e MONGO_UTILISATEUR=monitoring -e MONGO_MDP=Monitoring2027 toolbox-mongo mongors /formation/mongo/bilan-sante.js
```

Compléter le bilan pour la stack de TP :

| Point | Valeur constatée | Conforme ? |
|---|---|---|
| Versions et FCV | | |
| Membres, primaire, retard | | |
| Fenêtre d'oplog | | |
| Authentification, TLS, comptes | | |
| Cache et connexions | | |
| Avertissements de démarrage | | |
| Sauvegardes (TP 9) et restauration testée | | |
| Espace disque, expiration des certificats | | |

> Le script `mongo/bilan-sante.js` est autonome : il peut être lancé sur le cluster du client avec un
> compte `clusterMonitor` (`mongosh "<uri>" bilan-sante.js`). Chaque section sans droits est signalée
> sans arrêter le bilan.

## Résultats attendus

- `mongostat` montre un primaire qui reçoit les écritures et deux secondaires qui les répliquent.
- La requête lente est trouvée par son commentaire et interrompue.
- Le retard de mongo3 grimpe à environ 30 s puis revient à 0.
- Le bilan signale au moins la fenêtre d'oplog (moins de 24 h : la base vient d'être créée).

## Questions

1. Quels indicateurs mettre sous alerte en priorité ?
2. Pourquoi tuer une requête plutôt que redémarrer mongod ?
3. La fenêtre d'oplog est de 2 h : quel risque pour la maintenance d'un membre ?

<details><summary>Réponses</summary>

1. État des membres (pas de primaire, membre absent), retard de réplication, fenêtre d'oplog, espace
   disque, connexions proches de la limite, expiration des certificats, échec des sauvegardes.
2. `killOp` arrête une opération sans couper les autres clients ni déclencher d'élection.
3. Un membre arrêté plus de 2 h ne peut plus rattraper son retard par l'oplog : il faut le
   resynchroniser entièrement (TP 8). Agrandir l'oplog (`replSetResizeOplog`) avant une longue
   maintenance.

</details>

## Fin du TP

```bash
docker exec toolbox-mongo pkill -f charge.js
```

Laisser l'application `appli` tourner pour le TP 11.
