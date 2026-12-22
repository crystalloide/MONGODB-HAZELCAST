# TP 15 — Tas et GC sous charge

**Durée** : 45 min · **Jour 3** · **Environnement** : stack `hz-cluster` · **Point du programme** : dimensionnement et JVM

## Objectifs

- Suivre le tas et les pauses G1 pendant un chargement.
- Provoquer une `OutOfMemoryError` en réduisant le tas.
- Provoquer un arrêt par le noyau (code 137) avec une limite mémoire de conteneur trop basse.
- Recalculer Xmx et la limite mémoire avec la méthode de dimensionnement.

C'est le réglage que le client garde dans Axway Fusion : Xms/Xmx et G1. Il doit savoir le choisir
et reconnaître les deux pannes mémoire, qui ne se ressemblent pas.

## 1. État de départ

```bash
cd $LAB/hz-cluster
docker stats --no-stream hz1 hz2 hz3
docker exec toolbox-hz tail -n 3 /journaux/hz1/gc.log
```

Dans le Management Center : **Cluster > Members**, colonnes *Used Heap* et *Max Heap*.

## 2. Charger et observer le GC

Deuxième terminal, les pauses de hz1 en direct :

```bash
docker exec toolbox-hz tail -f /journaux/hz1/gc.log | grep --line-buffered -E 'Pause'
```

Premier terminal :

```bash
docker exec toolbox-hz charge map donnees 200000 1024
docker stats --no-stream hz1 hz2 hz3
```

Repérer dans le journal GC : `Pause Young (Normal)`, la taille du tas avant et après
(`300M->120M(512M)`), la durée en millisecondes. Une pause *Young* de quelques ms est normale ;
des pauses `Pause Full` répétées signalent un tas trop petit.

## 3. Tas trop petit : OutOfMemoryError

Redémarrer les 3 membres avec un tas de 192 Mo (les données sont perdues : tout le cluster redémarre) :

```bash
HZ_XMX=192m docker compose -f compose.yaml -f compose.tp15-tas.yaml up -d hz1 hz2 hz3
docker compose ps
docker exec toolbox-hz charge map donnees 300000 1024
```

Observer :

```bash
docker exec toolbox-hz grep -E 'Pause Full|to-space exhausted' /journaux/hz1/gc.log | tail -5
docker compose logs hz1 hz2 hz3 | grep -iE 'OutOfMemoryError|shutting down|Members \{size' | tail -10
docker compose ps -a
```

Symptômes : pauses Full de plus en plus longues, puis `java.lang.OutOfMemoryError: Java heap space`
dans le journal du membre, qui quitte le cluster. Le client de charge voit des délais dépassés.

## 4. Limite de conteneur trop basse : code 137

Revenir à un tas de 512 Mo, mais limiter chaque conteneur à 400 Mo :

```bash
docker compose -f compose.yaml -f compose.tp15-limite.yaml up -d hz1 hz2 hz3
docker inspect -f '{{.Name}} limite={{.HostConfig.Memory}}' hz1 hz2 hz3
docker exec toolbox-hz charge map donnees 300000 1024
```

```bash
docker compose ps -a
docker inspect -f '{{.Name}} {{.State.Status}} code={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}' hz1 hz2 hz3
docker compose logs --tail 5 hz1                 # aucune erreur Java : le processus a été tué
sudo journalctl -k --since '-10 min' | grep -iE 'oom|killed process' | tail -5
```

La JVM croit disposer de 512 Mo de tas, plus sa mémoire hors tas ; le noyau tue le processus quand
le conteneur dépasse 400 Mo. Aucune trace côté Java : le diagnostic se fait avec `docker inspect`
(sur OpenShift, l'état `OOMKilled` du pod).

## 5. Méthode de dimensionnement

| Étape | Formule | Exemple du TP |
|---|---|---|
| Données en mémoire | nombre × (taille + ~150 o de surcoût par entrée) | 200 000 × 1,2 Ko ≈ 235 Mo |
| Avec sauvegardes | × (1 + `backup-count`) | × 2 = 470 Mo |
| Par membre, après la perte d'un membre | ÷ (membres − 1) | ÷ 2 = 235 Mo |
| Tas (60 % utilisé, 40 % de marge GC) | ÷ 0,6 | ≈ 390 Mo → **Xmx 512m** |
| Limite du conteneur (tas ≈ 75 % de la limite) | Xmx ÷ 0,75 | 512 ÷ 0,75 ≈ **700 Mo** |

Repères du dimensionnement Hazelcast : tas de 16 Go au plus par membre, Xms = Xmx, swap désactivé.

Appliquer le résultat :

```bash
HZ_LIMITE=700m HZ_XMX=512m docker compose -f compose.yaml -f compose.tp15-limite.yaml up -d hz1 hz2 hz3
docker exec toolbox-hz charge map donnees 200000 1024
docker stats --no-stream hz1 hz2 hz3
docker inspect -f '{{.Name}} {{.State.Status}} OOMKilled={{.State.OOMKilled}}' hz1 hz2 hz3
```

## 6. Variante : tas proportionnel à la limite

Plutôt que Xmx fixe, la JVM peut calculer son tas d'après la limite du conteneur :

```bash
docker run --rm -m 700m --entrypoint java formation/hazelcast:5.6.0 \
       -XX:MaxRAMPercentage=75 -XX:+PrintFlagsFinal -version | grep -E ' MaxHeapSize| InitialHeapSize'
docker run --rm -m 700m --entrypoint java formation/hazelcast:5.6.0 \
       -XX:+PrintFlagsFinal -version | grep ' MaxHeapSize'          # défaut : 25 % de la limite
```

Sans aucun réglage, la JVM ne prend que 25 % de la limite du conteneur. L'image officielle de
Hazelcast fixe `MaxRAMPercentage=80` ; Axway Fusion expose Xms/Xmx, le calcul de l'étape 5 s'applique.

## Résultats attendus

| Scénario | Symptôme | Où le voir |
|---|---|---|
| Tas trop petit | `Pause Full` répétées, `OutOfMemoryError` | journal GC, journal du membre |
| Limite trop basse | conteneur arrêté, code 137, `OOMKilled=true` | `docker inspect`, journal du noyau |
| Dimensionnement appliqué | chargement terminé, membres stables | `docker stats`, Management Center |

## Questions

1. Pourquoi Xms = Xmx sur un membre Hazelcast ?
2. Avec 3 membres, pourquoi dimensionner pour 2 ?
3. Quelles informations demander au client pour dimensionner ses membres ?

<details><summary>Réponses</summary>

1. Le tas est réservé dès le démarrage : pas de redimensionnement en pleine charge, une empreinte
   mémoire prévisible, et une erreur immédiate si la mémoire manque au démarrage plutôt qu'en
   production.
2. Après la perte d'un membre, ses données (primaires et sauvegardes) sont redistribuées sur les
   survivants : chacun doit pouvoir les accueillir sans saturer.
3. Nombre de membres, Xms/Xmx actuels, limite mémoire des conteneurs, volume et taille moyenne des
   entrées dans les maps et les queues, `backup-count`, pics d'activité.

</details>

## Fin du TP

Revenir à la configuration standard (les données sont effacées) :

```bash
docker compose up -d --force-recreate hz1 hz2 hz3
```
