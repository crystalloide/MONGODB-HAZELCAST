# TP 16 — Résilience

**Durée** : 40 min · **Jour 3** · **Environnement** : stack `hz-cluster` · **Point du programme** : résilience

## Objectifs

- Mesurer ce que protège `backup-count` : perte d'un membre, puis de deux membres à la fois.
- Constater qu'un redémarrage complet efface les données (queues et maps non persistantes).
- Provoquer un *split-brain*, observer la fusion, et protéger une map avec une taille de cluster minimale.

Chez le client, les queues ne sont pas persistantes et les maps le sont (mécanisme à préciser avec
Axway : Persistence Enterprise ou MapStore). Ce TP montre ce qui se passe **sans** persistance.

## 1. Charger les données de référence

```bash
cd $LAB/hz-cluster
docker exec toolbox-hz charge map resilience 20000 1024
docker exec toolbox-hz charge queue evenements 5000
```

## 2. Perte d'un membre (`backup-count: 1`)

```bash
docker kill hz2                              # arrêt brutal
sleep 20
docker exec toolbox-hz charge compte map resilience
docker exec toolbox-hz charge compte queue evenements
docker compose logs --since 1m hz1 | grep -E 'Members \{size|Partition|migration' | tail -5
docker compose start hz2
```

Aucune perte : chaque partition a une copie de sauvegarde sur un autre membre, promue en primaire.

## 3. Perte de deux membres à la fois

Attendre que hz2 ait rejoint le cluster (`docker compose ps`, Management Center), puis :

```bash
docker kill hz2 hz3
sleep 20
docker exec toolbox-hz charge compte map resilience           # environ 13 300 sur 20 000
docker exec toolbox-hz charge compte queue evenements         # 5 000 ou 0 selon les membres perdus
docker compose start hz2 hz3
```

Avec une seule sauvegarde, les partitions dont le primaire **et** la sauvegarde étaient sur hz2 et
hz3 sont perdues : environ un tiers des entrées.

## 4. Deux sauvegardes

`compose.tp16-sauvegardes.yaml` passe `backup-count` à 2 par variables d'environnement
(`HZ_MAP_DEFAULT_BACKUPCOUNT`, `HZ_QUEUE_EVENEMENTS_BACKUPCOUNT`), sans modifier le fichier :

```bash
cat compose.tp16-sauvegardes.yaml
docker compose -f compose.yaml -f compose.tp16-sauvegardes.yaml up -d --force-recreate hz1 hz2 hz3
docker compose logs hz1 | grep -i 'external configuration'
```

Les trois membres ont redémarré ensemble :

```bash
docker exec toolbox-hz charge compte map resilience           # 0 : un redémarrage complet efface tout
```

Recharger et recommencer la double panne :

```bash
docker exec toolbox-hz charge map resilience 20000 1024
docker exec toolbox-hz charge queue evenements 5000
docker kill hz2 hz3; sleep 20
docker exec toolbox-hz charge compte map resilience           # 20 000
docker exec toolbox-hz charge compte queue evenements         # 5 000
docker compose -f compose.yaml -f compose.tp16-sauvegardes.yaml start hz2 hz3
```

Le prix : chaque écriture est copiée deux fois (latence, réseau) et la mémoire nécessaire triple.

## 5. Split-brain et fusion

Isoler hz3 du réseau pendant plus de 15 s (`hazelcast.max.no.heartbeat.seconds`) :

```bash
docker exec toolbox-hz clc map -n commandes set C-2001 '{"client": "client-c", "montant": 10}' -v json
docker network disconnect hz-reseau hz3
sleep 25
docker compose logs --since 1m hz1 | grep -E 'Members \{size' -A3 | tail -4   # hz1 et hz2
docker compose logs --since 1m hz3 | grep -E 'Members \{size' -A2 | tail -3   # hz3 seul
```

Chaque côté se croit le cluster : deux clusters servent des données qui divergent. Le Management
Center ne voit plus que hz1 et hz2.

Rétablir le réseau et observer la fusion (30 à 60 s : `merge.first.run.delay.seconds`) :

```bash
docker network connect hz-reseau hz3
sleep 60
docker compose logs --since 2m hz3 | grep -iE 'merg|Members \{size' | tail -8
```

Le petit cluster (hz3) rejoint le grand ; les entrées sont fusionnées selon la `merge-policy` de
chaque map (`PutIfAbsentMergePolicy` pour `commandes` : la valeur existante dans le grand cluster est
gardée).

## 6. Protection split-brain

La map `commandes` refuse les opérations quand le cluster compte moins de 2 membres
(`split-brain-protection-ref: protection-2-membres`) ; la map `sessions` n'est pas protégée :

```bash
grep -B2 -A4 'split-brain-protection' conf/hazelcast.yaml
docker compose stop hz2 hz3
sleep 20
docker exec toolbox-hz clc map -n sessions set s1 ok && echo "sessions : écriture acceptée"
docker exec toolbox-hz clc map -n commandes set C-3001 '{"client": "client-d", "montant": 5}' -v json
docker compose start hz2 hz3
```

La seconde écriture échoue : `SplitBrainProtectionException: protection-2-membres has failed!`.
Un membre isolé ne peut plus accepter des commandes qu'il faudrait réconcilier ensuite.

## Résultats attendus

| Scénario | `backup-count: 1` | `backup-count: 2` |
|---|---|---|
| 1 membre perdu | aucune perte | aucune perte |
| 2 membres perdus à la fois | ~1/3 des entrées perdues | aucune perte |
| Redémarrage complet | tout est perdu | tout est perdu |

## Questions

1. Quelle différence entre *backup* et persistance ?
2. Pourquoi deux membres « tués » à la fois sont-ils plus graves que deux membres tués à une minute
   d'intervalle ?
3. Quelle map d'Axway Fusion mériterait une protection split-brain ?

<details><summary>Réponses</summary>

1. Les sauvegardes sont des copies **en mémoire** sur d'autres membres : elles protègent de la perte
   de membres, pas d'un arrêt complet. La persistance (Enterprise) ou un MapStore (base externe)
   permet de recharger les données après un redémarrage complet.
2. Entre deux pannes espacées, le cluster a le temps de recréer les sauvegardes manquantes
   (migration) : chaque partition retrouve deux copies.
3. Toute map dont les écritures ne doivent pas diverger entre deux moitiés du cluster (états de
   traitement, verrous, compteurs), à valider avec l'éditeur.

</details>

## Fin du TP

```bash
docker compose up -d --force-recreate hz1 hz2 hz3       # retour à backup-count 1
```
