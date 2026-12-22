# TP 9 — Sauvegarde et restauration

**Durée** : 45 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : sauvegarde et restauration

## Objectifs

- Sauvegarder le Replica Set avec `mongodump --oplog` pendant que l'application écrit.
- Simuler une suppression accidentelle et restaurer avec `mongorestore --oplogReplay`.
- Comprendre ce que l'on perd et discuter des sauvegardes par instantané (`db.fsyncLock()`).

## 1. Démarrer l'application simulée

```bash
cd $LAB/mongo-rs
docker compose --profile appli up -d appli
docker compose logs -f appli          # Ctrl+C après quelques lignes
```

L'application écrit dans `supervision.activites` avec le compte `fusion`.

## 2. Sauvegarder

```bash
docker exec -it toolbox-mongo bash
mkdir -p /formation/sauvegardes
D=/formation/sauvegardes/dump-$(date +%Y%m%d-%H%M%S)
mongodump --uri "$(uri-rs)" --oplog --gzip --out "$D"
ls -la "$D" "$D/supervision"
ls -l "$D/oplog.bson"
echo "$D" > /formation/sauvegardes/derniere
```

`--oplog` copie aussi les opérations faites **pendant** la sauvegarde : la restauration donne un état
cohérent à l'instant de fin du dump, même si l'application a écrit pendant ce temps.

> Le compte utilisé doit avoir le rôle `backup` (ici `root`). Pour un compte dédié :
> `db.createUser({ user: "sauvegarde", pwd: "...", roles: [ "backup", "restore" ] })`.

## 3. L'incident : suppression accidentelle

```bash
mongors --eval 'const c = db.getSiblingDB("supervision").activites;
  print("Avant : " + c.countDocuments({ flux: "PAIE" }) + " documents PAIE");
  printjson(c.deleteMany({ flux: "PAIE" }));
  print("Total : " + c.countDocuments())'
```

## 4. Restaurer

Comme lors d'un vrai incident, arrêter d'abord l'application qui écrit dans la base :

```bash
exit                                            # sortie de la toolbox
docker compose stop appli
docker exec -it toolbox-mongo bash
```

Restaurer le dump complet en remplaçant les collections (`--drop`), puis rejouer l'oplog :

```bash
D=$(cat /formation/sauvegardes/derniere)
mongorestore --uri "$(uri-rs)" --gzip --drop --oplogReplay "$D"
mongors --eval 'const c = db.getSiblingDB("supervision").activites;
  print("PAIE : " + c.countDocuments({ flux: "PAIE" }) + " ; total : " + c.countDocuments())'
```

Variante ciblée, sans rejouer l'oplog, pour une seule collection :

```bash
mongorestore --uri "$(uri-rs)" --gzip --drop --nsInclude 'supervision.activites' "$D"
exit
```

Redémarrer l'application :

```bash
docker compose start appli
```

## 5. Ce que la restauration a perdu

```bash
docker exec toolbox-mongo mongors --eval 'db.getSiblingDB("supervision").activites.find({ source: "ecriture-continue" }, { horodatage: 1 }).sort({ horodatage: -1 }).limit(3).toArray()'
date
```

Les écritures de l'application **entre la fin du dump et la restauration** ont disparu. Une
restauration à un instant précis (*point in time*) demande de rejouer l'oplog conservé après la
sauvegarde, ce que font Ops Manager, Atlas ou des outils tiers ; avec les outils seuls, la perte
maximale est l'intervalle entre deux sauvegardes.

## 6. Sauvegarde par instantané

Principe : figer les écritures d'un secondaire, copier ses fichiers (instantané LVM, de baie ou de
volume), libérer.

```bash
docker exec toolbox-mongo mongomembre mongo3 --eval 'printjson(db.fsyncLock())'
```

```bash
# Copie du volume pendant le verrou (l'équivalent d'un instantané)
mkdir -p $LAB/sauvegardes
docker run --rm -v mongo-rs_mongo3-data:/donnees:ro -v $LAB/sauvegardes:/sauvegardes:z formation/rocky-base:10.3 \
       tar czf /sauvegardes/mongo3-instantane.tgz -C /donnees .
ls -lh $LAB/sauvegardes/

docker exec toolbox-mongo mongors --eval 'rs.printSecondaryReplicationInfo()'    # mongo3 prend du retard
docker exec toolbox-mongo mongomembre mongo3 --eval 'printjson(db.fsyncUnlock())'
```

Pendant le verrou, le Replica Set continue d'accepter les écritures (majorité avec mongo1 et mongo2).

## Résultats attendus

- Le dump contient un dossier par base et `oplog.bson`.
- Après restauration, les documents PAIE sont revenus.
- Les écritures postérieures au dump sont perdues : écart visible entre l'heure du dernier document et
  l'heure courante.

## Questions

1. Pourquoi faire le dump sur le Replica Set plutôt que sur un membre précis ?
2. `mongodump` est-il adapté à une base de plusieurs centaines de Go ?
3. Que vérifier régulièrement, au-delà du succès de la sauvegarde ?

<details><summary>Réponses</summary>

1. Le client trouve seul un membre disponible ; avec `--readPreference secondary`, on peut décharger
   le primaire. L'oplog utilisé par `--oplog` est celui du membre lu.
2. Non : le dump relit toutes les données (charge et durée) et la restauration reconstruit tous les
   index. Au-delà de quelques dizaines de Go, préférer les instantanés de volume ou un outil de
   sauvegarde continue.
3. La restauration elle-même : un test régulier sur un environnement séparé, avec mesure de la durée
   (objectif de temps de reprise) et contrôle des données.

</details>

## Fin du TP

Laisser l'application tourner : elle sert au TP 10.
