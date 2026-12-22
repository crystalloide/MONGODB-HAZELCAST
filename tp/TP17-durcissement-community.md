# TP 17 — Durcissement Community

**Durée** : 30 min · **Jour 3** · **Environnement** : stacks `hz-cluster` puis `hz-durci` · **Point du programme** : durcissement

## Objectifs

- Constater qu'un membre inconnu, avec le bon nom de cluster, rejoint le cluster et reçoit les données.
- Appliquer les protections disponibles en édition Community : réseaux séparés pour les membres et
  les clients, interfaces d'écoute fixées, Management Center restreint, filtre de désérialisation.
- Mesurer ce qui reste ouvert sans l'édition Enterprise.

| Protection | Community | Enterprise |
|---|---|---|
| Nom de cluster | oui (ce n'est pas un secret) | oui |
| Liste des membres, réseau séparé, interfaces | oui | oui |
| Restrictions du Management Center, filtre de désérialisation | oui | oui |
| TLS entre membres et avec les clients | non | oui |
| Authentification des membres et des clients, rôles | non | oui |

## 1. L'intrus rejoint le cluster

```bash
cd $LAB/hz-cluster
docker compose ps
docker exec toolbox-hz charge map resilience 20000 1024
docker compose --profile intrus up -d hz-intrus
sleep 20
docker compose logs hz-intrus | grep -A6 'Members {size' | tail -7
```

L'intrus connaît le nom du cluster et l'adresse d'un membre : il est accepté (`Members {size:4}`) et
des partitions migrent vers lui. Un client connecté à l'intrus lit toutes les données :

```bash
docker exec toolbox-hz clc config add intrus cluster.name=formation cluster.address=hz-intrus:5701
docker exec toolbox-hz clc -c intrus map -n resilience size
```

Le Management Center signale un cluster de plus de 3 membres (limite sans licence).

```bash
docker compose --profile intrus stop hz-intrus           # arrêt propre : les partitions reviennent
docker compose --profile intrus down
```

## 2. Lire la configuration durcie

```bash
diff conf/hazelcast.yaml conf/hazelcast-durci.yaml
grep -B2 -A8 'networks:' compose-durci.yaml | head -40
```

| Réglage | Effet |
|---|---|
| `advanced-network` | un port pour les membres (5702), un autre pour les clients (5701) |
| `interfaces` + `hazelcast.socket.bind.any: false` | le port des membres n'écoute que sur le réseau `hz-membres` |
| réseau `hz-membres` en `internal` | aucune sortie, aucun autre conteneur que les membres |
| `member-list` avec les alias `hzN-membre` | noms résolus uniquement sur `hz-membres` |
| `management-center` | ni console, ni scripts, ni lecture des entrées ; un seul Management Center de confiance (172.28.2.20) |
| `java-serialization-filter` | refuse la désérialisation des classes Java dangereuses connues |

## 3. Démarrer la stack durcie

```bash
docker compose -f compose-durci.yaml up -d
docker compose -f compose-durci.yaml ps
docker exec hz1 ss -ltn                              # 172.28.1.11:5702 et 172.28.2.11:5701
docker compose -f compose-durci.yaml logs hz1 | grep -A5 'Members {size' | tail -6
```

Le Management Center (<http://rocky-formation.mshome.net:8080>) voit le cluster par le réseau des
clients. Vérifier que le navigateur de données des maps est refusé (`data-access-enabled: false`).

## 4. L'intrus ne peut plus entrer

L'intrus n'a accès qu'au réseau des clients, avec la configuration d'origine :

```bash
docker compose -f compose-durci.yaml --profile intrus up -d hz-intrus
sleep 30
docker compose -f compose-durci.yaml logs hz-intrus | grep -E 'Members \{size' | tail -1     # size:1
docker exec toolbox-hz nc -zv -w 3 hz1 5702          # refusé : rien n'écoute sur ce réseau
docker exec toolbox-hz nc -zv -w 3 hz1 5701          # ouvert : port des clients
docker exec toolbox-hz getent hosts hz1-membre || echo "hz1-membre inconnu sur le réseau des clients"
```

## 5. Ce qui reste ouvert

```bash
docker exec toolbox-hz charge map resilience 1000 100
docker exec toolbox-hz clc map -n resilience size
```

N'importe quel client du réseau `hz-clients` qui connaît le nom du cluster lit et écrit toutes les
données : en Community, ni mot de passe, ni chiffrement, ni rôle. La protection repose sur le
cloisonnement réseau autour du cluster (pare-feu, réseau dédié à Axway Fusion et à ses membres).

## Résultats attendus

- Stack d'origine : l'intrus rejoint le cluster (4 membres) et sert les données.
- Stack durcie : l'intrus forme un cluster d'un seul membre ; le port 5702 n'est pas joignable depuis
  le réseau des clients.
- Les clients sur `hz-clients` accèdent toujours aux données.

## Questions

1. Le nom de cluster est-il un mécanisme de sécurité ?
2. Que demander à Axway sur la sécurité du Hazelcast intégré à Fusion ?
3. Pourquoi désactiver la console et les scripts du Management Center ?

<details><summary>Réponses</summary>

1. Non : c'est un identifiant, échangé en clair. Il évite les mélanges accidentels (recette et
   production), pas une intrusion.
2. L'édition fournie (Community ou Enterprise), l'activation de TLS et de l'authentification,
   l'isolement réseau des membres et des clients, la version et la politique de correctifs (pas de
   correctifs publics pour les versions Community anciennes).
3. Ils exécutent du code ou des commandes **sur les membres** depuis un navigateur : un compte du
   Management Center compromis donnerait la main sur le cluster.

</details>

## Fin du TP

Revenir à la stack standard pour le TP 18 :

```bash
docker compose -f compose-durci.yaml --profile intrus down
docker compose up -d
```
