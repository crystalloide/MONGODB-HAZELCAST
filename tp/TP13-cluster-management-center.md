# TP 13 — Cluster de 3 membres et Management Center

**Durée** : 35 min · **Jour 3** · **Environnement** : stack `hz-cluster` · **Point du programme** : installation, configuration, Management Center

## Objectifs

- Lire et comprendre la configuration d'un cluster : nom, découverte TCP-IP, ports, tas.
- Démarrer 3 membres et vérifier la formation du cluster.
- Connecter le Management Center et l'utiliser depuis le navigateur Windows.

## Architecture

```
                 réseau Docker hz-reseau
  ┌──────┐  ┌──────┐  ┌──────┐   ┌───────────┐   ┌────────────┐
  │ hz1  │  │ hz2  │  │ hz3  │   │ mancenter │   │ toolbox-hz │
  │ 5701 │  │ 5701 │  │ 5701 │   │   8080    │   │ clc, charge│
  └──────┘  └──────┘  └──────┘   └─────┬─────┘   └────────────┘
                                    VM:8080 → navigateur Windows
```

## 1. Lire la configuration

```bash
cd $LAB/hz-cluster
cat conf/hazelcast.yaml
grep -A12 'x-env-membre' compose.yaml
```

| Élément | Valeur | Pourquoi |
|---|---|---|
| `cluster-name` | `formation` | un membre ou un client d'un autre nom est refusé |
| `multicast` | désactivé | pas de découverte automatique sur le réseau |
| `tcp-ip.member-list` | hz1, hz2, hz3 | composition du cluster maîtrisée |
| `port` | 5701, sans auto-incrément | port prévisible pour le pare-feu |
| `hazelcast.max.no.heartbeat.seconds` | 15 | détection rapide d'un membre perdu (60 s par défaut) |
| `phone.home.enabled` | false | pas d'envoi de statistiques à Hazelcast |
| `JAVA_OPTS` | `-Xms512m -Xmx512m -XX:+UseG1GC -Xlog:gc*` | mêmes réglages qu'au TP 12 |

## 2. Démarrer le cluster

```bash
docker compose up -d
docker compose ps                          # attendre « healthy »
docker compose logs hz1 | grep -A5 'Members {size'
docker compose logs hz3 | grep -E 'Cluster name|starting at|Members \{size'
```

Le dernier bloc `Members {size:3, ver:3}` liste les 3 membres. Le premier de la liste est le plus
ancien : c'est le coordinateur du cluster (*master*). `this` désigne le membre qui écrit le journal.

Les valeurs peuvent aussi venir de variables d'environnement, utiles quand on ne peut pas modifier le
fichier (cas d'une plateforme comme Axway Fusion) :

```bash
docker exec hz1 env | grep -E 'JAVA_OPTS|HZ_'
docker compose logs hz1 | grep -i 'external configuration' || echo "Aucune surcharge par variable"
```

## 3. Ouvrir le Management Center

Depuis Windows : <http://rocky-formation.mshome.net:8080> (ou l'IP de la VM).
Compte : `admin` / `Formation2027!`.

> Docker publie le port 8080 lui-même, en dehors des règles de la zone firewalld. Si la page ne
> répond pas : `sudo firewall-cmd --add-port=8080/tcp`.

La connexion au cluster est déclarée au démarrage du conteneur :

```bash
grep -A4 'MC_INIT_CMD' compose.yaml
docker compose logs mancenter | grep -E 'Cluster Config|admin|connected to cluster|Started communication'
```

Dans le Management Center, parcourir :

- **Cluster > Members** : 3 membres, adresse, version, tas utilisé et maximal ;
- **Cluster > Partitions** (ou la vue des membres) : répartition des 271 partitions ;
- **Storage > Maps** : vide pour l'instant ;
- **Settings** : une seule connexion de cluster, `formation`.

> Sans licence, le Management Center gère des clusters de **3 membres au plus**.

## 4. Ajouter et retirer un membre « en direct »

Arrêter proprement hz3, observer la redistribution, le redémarrer :

```bash
docker compose stop hz3
docker compose logs --since 1m hz1 | grep -E 'Members \{size|Removing|migration' | tail
docker compose start hz3
docker compose logs --since 1m hz1 | grep -E 'Members \{size' | tail -1
```

Dans le Management Center, la liste des membres suit ces changements.

## 5. Vérifier depuis la toolbox

```bash
docker exec -it toolbox-hz bash
clc config list                  # configuration « default » créée au démarrage
cat ~/.hazelcast/configs/default/config.yaml
clc -q object list               # objets distribués (vide pour l'instant)
nc -zv hz2 5701
exit
```

## Résultats attendus

- Chaque membre affiche `Members {size:3}`.
- Le Management Center montre les 3 membres et leur tas de 512 Mo.
- L'arrêt de hz3 est vu en moins de 2 secondes (arrêt propre) ; le cluster revient à 3 membres.

## Questions

1. Que se passe-t-il si un membre liste `hz1`, `hz2` et `hz3` mais n'en joint aucun ?
2. Pourquoi ne pas publier les ports 5701 des membres sur la VM ?
3. Que montre le Management Center que les journaux ne montrent pas ?

<details><summary>Réponses</summary>

1. Il forme un cluster d'un seul membre après le délai de recherche, et le signale dans ses journaux.
   Avec deux groupes qui ne se voient pas, on obtient deux clusters (*split-brain*, TP 16).
2. Les clients reçoivent les adresses internes des membres (réseau Docker) et s'y connectent
   directement : un client externe ne pourrait pas les joindre. Les clients tournent donc sur le même
   réseau (toolbox), comme Axway Fusion à côté de son cluster.
3. Une vue d'ensemble en temps réel : tas de chaque membre, débit des maps et des queues,
   répartition des partitions, clients connectés, avec historique.

</details>

## Fin du TP

Laisser la stack démarrée pour le TP 14.
