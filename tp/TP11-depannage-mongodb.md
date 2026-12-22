# TP 11 — Dépannage MongoDB

**Durée** : 60 min · **Jour 2** · **Environnement** : stack `mongo-rs` · **Point du programme** : dépannage de premier niveau

## Objectifs

- Diagnostiquer 4 à 6 pannes réalistes avec une méthode constante.
- Compléter une fiche réflexe réutilisable en exploitation.

## La méthode

1. **Symptôme** : qu'est-ce qui ne marche pas, pour qui, depuis quand ?
2. **État** : `docker compose ps -a`, `rs.status()`, `db.hello()`.
3. **Journaux** : `docker logs <membre> 2>&1 | jq -cR 'fromjson? | select(.s != "I")'`, puis autour
   de l'heure du symptôme.
4. **Commande de vérification** : celle qui confirme l'hypothèse (`openssl`, `sha256sum`, `df`, `nc`...).
5. **Correctif**, puis **contrôle** : le symptôme a disparu, le Replica Set est sain.

## Outils utiles

```bash
cd $LAB/mongo-rs
docker compose ps -a
docker logs --since 5m mongo1 2>&1 | jq -cR 'fromjson? | select(.s == "W" or .s == "E" or .s == "F") | {t: .t["$date"][11:19], c: .c, msg: .msg, err: (.attr.error // .attr.status // null)}'
docker compose logs appli | tail
docker exec toolbox-mongo mongors --eval 'rs.status().members.map(m => [m.name, m.stateStr, m.health, m.lastHeartbeatMessage || ""])'
docker exec toolbox-mongo mongors /formation/mongo/versions.js
docker exec toolbox-mongo nc -zv mongo3 27017
docker inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.State.OOMKilled}}' mongo2
docker exec mongo2 openssl x509 -in /run/mongo-secrets/server.pem -noout -subject -ext subjectAltName
docker exec mongo1 sha256sum /run/mongo-secrets/keyfile ; docker exec mongo3 sha256sum /run/mongo-secrets/keyfile
docker exec mongo3 df -h /var/lib/mongo
```

## Déroulement

Le formateur choisit les pannes, ou chacun tire une panne au hasard :

```bash
cd $LAB
pannes/pannes.sh liste
pannes/pannes.sh mystere mongo          # une panne au hasard, sans la nommer
```

Pour chaque panne :

1. diagnostiquer avec la méthode et compléter une ligne de la fiche ;
2. appliquer le correctif soi-même quand c'est possible ;
3. `pannes/pannes.sh solution` pour comparer, puis `pannes/pannes.sh reparer` pour revenir à l'état
   normal ;
4. contrôler : `rs.status()` sain, l'application écrit sans erreur.

Pour une panne précise : `pannes/pannes.sh injecter m3`.

| ID | Panne | Indice |
|---|---|---|
| m1 | Membre isolé du réseau | joignable ? |
| m2 | Perte de majorité | combien de membres votants répondent ? |
| m3 | Certificat sans le bon SAN | que disent les autres membres ? |
| m4 | keyFile différent | authentification interne |
| m5 | mongod.conf invalide | code de sortie du conteneur |
| m6 | Versions mélangées | rien ne casse… |
| m7 | Disque plein | journaux de mongo3 juste avant l'arrêt |
| m8 | authSource manquant | journaux de l'application, puis du primaire |
| m9 | Index supprimé sous charge | plan d'exécution |
| m10 | Droits du keyFile | message au démarrage |

> L'application `appli` doit tourner (`docker compose --profile appli up -d appli`) : plusieurs
> pannes se voient d'abord de son côté.

## Fiche réflexe à compléter

| Symptôme | Première commande | Message ou indice clé | Cause | Correctif |
|---|---|---|---|---|
| Un membre `not reachable/healthy` | | | | |
| Plus de primaire, écritures refusées | | | | |
| Membre qui ne démarre pas | | | | |
| Membre démarré mais hors du Replica Set | | | | |
| Erreurs TLS entre membres | | | | |
| Application : « Authentication failed » | | | | |
| Lenteurs soudaines | | | | |
| Membre arrêté brutalement | | | | |

<details><summary>Fiche réflexe complétée (à ouvrir à la fin)</summary>

| Symptôme | Première commande | Message ou indice clé | Cause | Correctif |
|---|---|---|---|---|
| Un membre `not reachable/healthy` | `rs.status()` puis `nc -zv` | `HostUnreachable`, `Heartbeat failed` | réseau, membre arrêté, pare-feu | rétablir le réseau ou redémarrer le membre |
| Plus de primaire, écritures refusées | `rs.status()` | `NotWritablePrimary`, 1 membre sur 3 | majorité perdue | redémarrer des membres ; jamais forcer la reconfiguration sans analyse |
| Membre qui ne démarre pas | `docker compose ps -a`, journal de démarrage | code 2 (configuration), « too open » (keyFile) | YAML invalide, droits du keyFile | corriger le fichier ou les droits |
| Membre démarré mais hors du Replica Set | journaux des deux côtés | `Authentication failed` pour `__system` | keyFile différent | même keyFile partout |
| Erreurs TLS entre membres | journaux, `openssl x509 -ext subjectAltName` | `hostname mismatch`, `SSLHandshakeFailed` | SAN, CA, expiration | régénérer le certificat |
| Application : « Authentication failed » | journal du primaire (`c: "ACCESS"`) | `authenticationDatabase` ≠ admin | `authSource` absent ou faux | corriger la chaîne de connexion |
| Lenteurs soudaines | profiler, `currentOp`, `explain` | `COLLSCAN`, « Slow query » | index supprimé ou absent | recréer l'index (hors heures de pointe) |
| Membre arrêté brutalement | journaux juste avant l'arrêt, `df -h` | `No space left on device` | disque plein | libérer de l'espace, redémarrer ; superviser le disque |

</details>

## Fin du TP

```bash
pannes/pannes.sh etat          # aucune panne en cours
cd $LAB/mongo-rs && docker compose --profile appli --profile extra stop
```

Les volumes sont conservés : la stack redémarre avec ses données au TP 19.
