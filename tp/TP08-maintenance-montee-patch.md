# TP 8 — Maintenance roulante et montée de patch

**Durée** : 50 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : maintenance

## Objectifs

- Rendre la main proprement avec `rs.stepDown()` et maintenir un secondaire.
- Monter de patch sans interruption : de 8.3.13 vers le dernier patch 8.3 publié, secondaires d'abord,
  primaire en dernier.
- Ajouter puis retirer un membre ; resynchroniser un membre à partir de zéro.

Dans les conteneurs, « arrêter mongod, mettre à jour le paquet, redémarrer » devient « recréer le
conteneur avec l'image de la nouvelle version » : les données restent dans le volume. Sur les VM
RHEL 10 du client, les mêmes étapes se font avec `systemctl stop mongod`, `dnf install
mongodb-org-*-<version> --disableexcludes=main` (l'`exclude` du TP 1 bloque sinon le paquet), `systemctl start mongod`.

Garder le terminal de l'écriture continue ouvert pendant tout le TP :

```bash
docker exec -it toolbox-mongo mongors /formation/mongo/ecriture-continue.js
```

## 1. Céder la place de primaire

```bash
docker exec -it toolbox-mongo mongors
```

```javascript
db.hello().primary
rs.stepDown(60)                // mongo1 ne peut pas redevenir primaire pendant 60 s
db.hello().primary
exit
```

## 2. Maintenance d'un secondaire

```bash
cd $LAB/mongo-rs
docker compose stop mongo3
sleep 30                        # « maintenance » : les écritures continuent sur 2 membres
docker compose start mongo3
docker exec toolbox-mongo mongors --eval 'rs.printSecondaryReplicationInfo()'
```

mongo3 rattrape son retard par l'oplog. Si l'arrêt dure plus longtemps que la fenêtre d'oplog, le
membre ne peut plus rattraper et doit être resynchronisé (étape 5).

## 3. Montée de patch roulante

La version cible est le dernier patch 8.3 publié pour RHEL 10 au moment de la construction des
images (`bin/construire-images.sh` l'a écrite dans `mongo-rs/version-cible`) :

```bash
CIBLE=$(cat $LAB/mongo-rs/version-cible); echo "Montée de patch : 8.3.13 → $CIBLE"
docker image ls formation/mongodb
```

> Les notes de version de MongoDB annoncent parfois un patch quelques jours avant la publication de
> ses RPM pour une plateforme : c'est la liste du dépôt qui fait foi (`dnf list --showduplicates`).

Vérifier l'état et les versions :

```bash
docker exec toolbox-mongo mongors /formation/mongo/versions.js
```

Les versions de chaque membre sont lues dans `mongo-rs/.env` par Docker Compose :

```bash
cat > .env <<'EOF'
MONGO1_VERSION=8.3.13
MONGO2_VERSION=8.3.13
MONGO3_VERSION=8.3.13
EOF
```

**Secondaire 1** — repérer un secondaire (`rs.status()`), par exemple mongo3 :

```bash
sed -i "s/MONGO3_VERSION=.*/MONGO3_VERSION=$CIBLE/" .env
docker compose up -d mongo3
docker compose ps mongo3                       # attendre « healthy »
docker exec toolbox-mongo mongors --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

Attendre que mongo3 soit `SECONDARY` **et** à jour avant de continuer.

**Secondaire 2** — mongo2 :

```bash
sed -i "s/MONGO2_VERSION=.*/MONGO2_VERSION=$CIBLE/" .env
docker compose up -d mongo2 && docker compose ps mongo2
```

**Primaire en dernier** — le faire céder, puis le mettre à jour :

```bash
docker exec toolbox-mongo mongors --eval 'rs.stepDown(120)'
sed -i "s/MONGO1_VERSION=.*/MONGO1_VERSION=$CIBLE/" .env
docker compose up -d mongo1 && docker compose ps mongo1
```

Contrôler à nouveau les versions (`mongors /formation/mongo/versions.js`). La FCV reste `8.3` : une montée de
patch ne change pas la FCV, contrairement à une montée de version majeure (8.3 → 9.0) qui se termine
par `setFeatureCompatibilityVersion`.

## 4. Ajouter puis retirer un membre

```bash
docker compose --profile extra up -d mongo4
docker exec -it toolbox-mongo mongors
```

```javascript
// Ajout sans droit de vote ni priorité pendant la synchronisation initiale
rs.add({ host: "mongo4:27017", priority: 0, votes: 0 })
rs.status().members.map(m => m.name + " " + m.stateStr)      // mongo4 : STARTUP2 puis SECONDARY
// Retrait
rs.remove("mongo4:27017")
rs.conf().members.map(m => m.host)
exit
```

```bash
docker compose --profile extra rm -sf mongo4
```

## 5. Resynchroniser un membre à partir de zéro

Cas d'un membre trop en retard, ou dont les données sont suspectes :

```bash
docker compose stop mongo3
docker compose rm -f mongo3
docker volume rm mongo-rs_mongo3-data
docker compose up -d mongo3
docker logs -f mongo3 2>&1 | jq -cR 'fromjson? | select(.c == "INITSYNC") | .msg' | head -20
```

Ctrl+C quand la synchronisation initiale est terminée, puis vérifier :

```bash
docker exec toolbox-mongo mongors --eval 'rs.status().members.map(m => m.name + " " + m.stateStr)'
```

## Résultats attendus

- L'écriture continue ne s'interrompt que quelques secondes, à chaque `stepDown`.
- Les trois membres répondent la version cible, la FCV reste `8.3`.
- mongo4 passe par `STARTUP2` avant `SECONDARY` ; mongo3 resynchronisé retrouve 100 000 documents.

## Questions

1. Pourquoi mettre à jour le primaire en dernier ?
2. Pourquoi ajouter mongo4 avec `votes: 0` ?
3. Comment revenir en arrière si le nouveau patch pose problème ?

<details><summary>Réponses</summary>

1. Une seule élection pendant toute l'opération, au moment où on la décide (`stepDown`). Les
   secondaires déjà mis à jour ont été validés avant qu'on touche au primaire.
2. Pendant la synchronisation initiale, un 4e votant rend le nombre de votants pair et compte dans la
   majorité alors qu'il ne peut pas encore acquitter les écritures. On lui donne ses votes une fois
   synchronisé, ou on garde un nombre impair de votants.
3. Entre patchs d'une même version (8.3.x), le retour arrière est le même geste en sens inverse,
   membre par membre. Après un `setFeatureCompatibilityVersion` (montée majeure), il faut d'abord
   redescendre la FCV.

</details>

## Fin du TP

Le Replica Set reste dans la version cible pour la suite. Pour revenir en 8.3.13 : `rm .env` puis
`docker compose up -d` membre par membre, de la même façon.
