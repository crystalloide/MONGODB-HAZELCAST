# TP 14 — Queues, maps et client

**Durée** : 35 min · **Jour 3** · **Environnement** : stack `hz-cluster` · **Point du programme** : fonctionnement de base

## Objectifs

- Utiliser le cluster comme le fait Axway Fusion : en **client**, connecté aux membres.
- Manipuler une IQueue (capacité, sauvegardes), une IMap (TTL, éviction) et un ITopic.
- Interroger une IMap en SQL et observer les structures dans le Management Center.

Tout se passe dans la toolbox, avec CLC (*Command Line Client*) et le client de charge Java :

```bash
docker exec -it toolbox-hz bash
clc --help | head -30
```

> Les tableaux de CLC sont larges : `-f json` ou `-f csv` donne une sortie plus lisible.

## 1. IQueue : file de messages

```bash
clc queue -n evenements offer "flux FACTURES termine" "flux PAIE en erreur" "flux STOCKS termine"
clc queue -n evenements size
clc queue -n evenements poll            # retire le premier élément (FIFO)
clc queue -n evenements size
```

Configuration de `evenements` dans `hazelcast.yaml` : `max-size: 100000`, `backup-count: 1`.

```bash
charge queue evenements 100010          # 100 010 offres : les 10 dernières sont refusées (queue pleine)
charge compte queue evenements
clc queue -n evenements clear
```

Une queue n'est pas partitionnée : tous ses éléments sont sur un seul membre (plus sa sauvegarde
sur un autre). Dans le Management Center : **Storage > Queues**, repérer le membre propriétaire.

## 2. IMap : TTL et éviction

```bash
clc map -n sessions set alice '{"poste": "PC-042", "ouverte": "08:12"}' -v json
clc map -n sessions get alice
clc map -n sessions set temporaire "disparait dans 10 s" --ttl 10000
clc map -n sessions get temporaire; sleep 12; clc map -n sessions get temporaire
```

La map `sessions` a aussi un TTL par défaut de 60 s et une éviction LRU à 10 000 entrées par membre :

```bash
charge map sessions 50000 200
clc map -n sessions size                # environ 30 000 : 10 000 par membre au plus
sleep 70; clc map -n sessions size      # diminue
sleep 120; clc map -n sessions size     # proche de 0
```

Une entrée expirée n'est plus jamais renvoyée par `get` ; elle est retirée de la mémoire par une
tâche de fond, par lots : la taille décroît sur 2 à 3 minutes.

Une map sans éviction ni TTL grandit jusqu'à épuiser le tas (TP 15).

## 3. ITopic : publication et abonnement

Deuxième terminal :

```bash
docker exec -it toolbox-hz clc topic -n alertes subscribe
```

Premier terminal :

```bash
clc topic -n alertes publish "disque plein sur fusion-02"
clc topic -n alertes publish "reprise du flux PAIE"
```

Les messages ne sont pas conservés : un abonné absent au moment de la publication ne les reçoit pas.
Ctrl+C dans le second terminal.

## 4. SQL sur une IMap

```bash
clc sql "CREATE OR REPLACE MAPPING commandes (__key VARCHAR, client VARCHAR, montant INT)
         TYPE IMap OPTIONS ('keyFormat'='varchar', 'valueFormat'='json-flat')"
clc sql "INSERT INTO commandes VALUES ('C-1001', 'client-a', 120), ('C-1002', 'client-b', 80), ('C-1003', 'client-a', 45)"
clc sql "SELECT client, COUNT(*) AS nb, SUM(montant) AS total FROM commandes GROUP BY client ORDER BY total DESC" -f csv
clc map -n commandes entry-set -f csv
clc sql "SHOW MAPPINGS"
```

Le moteur SQL a besoin de Jet (`jet.enabled: true` dans la configuration).

## 5. Le client vu des membres

```bash
exit
docker exec -d toolbox-hz charge continu flux-continu 512      # client Java qui écrit en boucle
sleep 10
docker compose -f $LAB/hz-cluster/compose.yaml logs --since 1m hz1 | grep -iE 'client|authenticated' | tail -5
```

Dans le Management Center : **Clients** (clients connectés, version, adresse), **Storage > Maps**
(entrées, mémoire, débit de `flux-continu`), puis le navigateur de données d'une map.

Arrêter le client : `docker exec toolbox-hz pkill -f Charge`.

## Résultats attendus

- La queue refuse les offres au-delà de 100 000 éléments.
- `sessions` plafonne autour de 30 000 entrées puis se vide en quelques minutes.
- L'abonné reçoit les messages publiés pendant qu'il écoute.
- La requête SQL renvoie `client-a` (165) puis `client-b` (80).

## Questions

1. Le client Axway Fusion est déconnecté 2 minutes : que perd-il sur un ITopic ? sur une IQueue ?
2. Pourquoi l'éviction est-elle définie « par membre » ?
3. Quelle différence entre une IMap et une queue en cas de perte d'un membre ?

<details><summary>Réponses</summary>

1. Sur un ITopic, tous les messages publiés pendant l'absence (pas de stockage). Sur une IQueue,
   rien : les éléments attendent d'être consommés, dans la limite de `max-size`.
2. Chaque membre gère sa propre mémoire : la limite protège le tas de chaque JVM, quelle que soit la
   répartition des partitions.
3. Les deux sont protégées par `backup-count`. La map est répartie sur tous les membres (271
   partitions) ; la queue est entière sur un membre et sa sauvegarde sur un autre.

</details>

## Fin du TP

```bash
docker exec toolbox-hz clc map -n flux-continu destroy
```
