# TP 18 — Dépannage Hazelcast

**Durée** : 40 min · **Jour 3** · **Environnement** : stack `hz-cluster` · **Point du programme** : dépannage de premier niveau

## Objectifs

- Diagnostiquer les pannes Hazelcast courantes avec les journaux, le journal GC, le Management
  Center et CLC.
- Compléter la fiche réflexe Hazelcast.

## La méthode

1. **Symptôme** : côté client (délais, exceptions) ou côté cluster (membres, mémoire) ?
2. **Composition du cluster** : combien de membres chaque membre voit-il ? (`Members {size:N}`)
3. **Journaux** du ou des membres concernés, autour de l'heure du symptôme.
4. **Mémoire** : journal GC, `docker inspect` (OOMKilled, code de sortie), Management Center.
5. **Correctif**, puis **contrôle** : 3 membres, clients connectés, données accessibles.

## Outils utiles

```bash
cd $LAB/hz-cluster
docker compose ps -a
for m in hz1 hz2 hz3; do printf '%s : ' $m; docker logs $m 2>&1 | grep -E 'Members \{size' | tail -1; done
docker compose logs --since 5m hz2 | grep -E 'WARN|ERROR|SEVERE|Exception' | tail
docker inspect -f '{{.Name}} {{.State.Status}} code={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}' hz1 hz2 hz3
docker inspect -f '{{.Name}} {{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' hz1 hz2 hz3
docker exec hz3 env | grep -E '^HZ_|JAVA_OPTS'
docker exec toolbox-hz grep -E 'Pause (Full|Young)' /journaux/hz1/gc.log | tail -5
docker exec toolbox-hz nc -zv -w 3 hz2 5701
docker exec toolbox-hz clc config list
docker exec toolbox-hz cat /root/.hazelcast/configs/default/config.yaml
docker exec toolbox-hz clc --timeout 10s map -n resilience size
docker stats --no-stream
```

## Déroulement

```bash
cd $LAB
pannes/pannes.sh liste | grep -E '^(ID|h)'
pannes/pannes.sh mystere hz
```

Pour chaque panne : diagnostiquer, compléter la fiche, corriger si possible, puis
`pannes/pannes.sh solution` et `pannes/pannes.sh reparer`.

| ID | Panne | Indice |
|---|---|---|
| h1 | Nom de cluster différent | combien de membres voit hz3 ? |
| h2 | Membre sur le mauvais réseau | à quels réseaux est relié hz2 ? |
| h3 | Split-brain | combien de clusters ? |
| h4 | Tas insuffisant | journal GC de hz1 |
| h5 | Limite mémoire trop basse | code de sortie de hz2 |
| h6 | Client mal configuré | configuration CLC |

> Pour les pannes h4 et h5, le script lance lui-même un chargement depuis la toolbox.

## Fiche réflexe à compléter

| Symptôme | Première commande | Message ou indice clé | Cause | Correctif |
|---|---|---|---|---|
| Un membre seul dans son cluster | | | | |
| Deux clusters au lieu d'un | | | | |
| Pauses longues, membre qui quitte le cluster | | | | |
| Conteneur arrêté sans erreur Java | | | | |
| Client : délai de connexion dépassé | | | | |
| Écritures refusées sur une map | | | | |

<details><summary>Fiche réflexe complétée (à ouvrir à la fin)</summary>

| Symptôme | Première commande | Message ou indice clé | Cause | Correctif |
|---|---|---|---|---|
| Un membre seul dans son cluster | `Members {size` dans ses journaux, `env` | `Cluster name: ...` différent, `UnknownHost` | nom de cluster, réseau, liste des membres | aligner la configuration, rattacher le réseau |
| Deux clusters au lieu d'un | journaux des deux côtés | `Members {size:2}` et `{size:1}` | coupure réseau (split-brain) | rétablir le réseau ; vérifier la fusion et la `merge-policy` |
| Pauses longues, membre qui quitte le cluster | journal GC | `Pause Full`, `OutOfMemoryError` | tas trop petit, map sans éviction | Xmx plus grand, éviction ou TTL, plus de membres |
| Conteneur arrêté sans erreur Java | `docker inspect` | `OOMKilled=true`, code 137 | limite mémoire < besoin de la JVM | limite ≥ Xmx / 0,75, ou Xmx réduit |
| Client : délai de connexion dépassé | configuration du client, journaux des membres | aucune trace de connexion côté membres | mauvais nom de cluster ou adresse | corriger la configuration du client |
| Écritures refusées sur une map | message d'erreur | `SplitBrainProtectionException` | moins de membres que le minimum | rétablir les membres ; c'est la protection qui fonctionne |

</details>

## Fin du TP

```bash
pannes/pannes.sh etat
cd $LAB/hz-cluster && docker compose ps
```
