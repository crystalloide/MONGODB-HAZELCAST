## TP 1 - Installer MongoDB 8.3.13 sur Rocky Linux

**Durée** : 45 min · **Jour 1** · **Environnement** : VM, installation native · **Point du programme** : installation sur Rocky Linux et RHEL 10

## Objectifs

- Installer MongoDB Community 8.3.13 par le dépôt RPM officiel, comme sur les VM RHEL 10 du client.
- Verrouiller la version pour éviter une montée de version non prévue.
- Explorer ce que le paquet installe : binaires, fichiers, utilisateur, unité systemd.
- Lire les avertissements de démarrage et les relier à la checklist de production.

## 1. Déclarer le dépôt MongoDB 8.3

```bash
cat $LAB/natif/mongodb-org-8.3.repo
```
```bash
sudo cp $LAB/natif/mongodb-org-8.3.repo /etc/yum.repos.d/
```
```bash
sudo dnf makecache --repo mongodb-org-8.3
```
```bash
dnf list --showduplicates --disableexcludes=main mongodb-org-server | tail -5
```

> La clé GPG `server-8.0.asc` signe aussi les paquets 8.3 : MongoDB garde la même clé pour toute la
> série 8.x.

## 2. Installer une version précise

```bash
V=8.3.13
sudo dnf install -y --disableexcludes=main mongodb-org-$V mongodb-org-database-$V mongodb-org-server-$V mongodb-org-mongos-$V mongodb-org-tools-$V mongodb-mongosh
```
```bash
mongod --version
```
```bash
mongosh --version
```

Verrouiller la version (sinon un `dnf upgrade` installerait le dernier patch 8.3) :

```bash
grep -q '^exclude=mongodb-org' /etc/dnf/dnf.conf || echo 'exclude=mongodb-org,mongodb-org-database,mongodb-org-server,mongodb-mongosh,mongodb-org-mongos,mongodb-org-tools' | sudo tee -a /etc/dnf/dnf.conf
```
```bash
sudo dnf upgrade --assumeno | grep -i mongo || echo "Aucune mise à jour MongoDB proposée"
```

> L'`exclude` masque les paquets à **toutes** les commandes dnf, installation comprise
> (« Toutes les correspondances ont été filtrées »). Pour installer ou monter de version
> volontairement, ajouter `--disableexcludes=main` à la commande, comme à l'étape 2.

## 3. Explorer l'installation

```bash
rpm -qa 'mongodb*'
rpm -ql mongodb-org-server
```
```bash
getent passwd mongod                      # utilisateur de service, sans shell
systemctl cat mongod                      # unité systemd fournie par le paquet
```
```bash
cat /etc/mongod.conf                      # configuration par défaut
```
```bash
ls -ldZ /var/lib/mongo /var/log/mongodb   # contextes SELinux mongod_var_lib_t / mongod_log_t
```

Repérer dans l'unité : l'utilisateur, `LimitNOFILE`, `LimitNPROC`, le fichier de configuration.

## 4. Démarrer le service

```bash
sudo systemctl enable --now mongod
```
```bash
systemctl status mongod --no-pager
```
```bash
sudo ss -ltnp | grep 27017                # écoute sur 127.0.0.1 seulement
```
```bash
ps -o user,pid,rss,args -C mongod
```
```bash
ps -eZ | grep mongod                      # domaine SELinux mongod_t
```

## 5. Lire les avertissements de démarrage

```bash
mongosh --quiet --eval 'db.adminCommand({ getLog: "startupWarnings" }).log.forEach(l => print(JSON.parse(l).msg))'
```
```bash
sudo tail -n 50 /var/log/mongodb/mongod.log | jq -c '{t: .t["$date"], s: .s, c: .c, msg: .msg}'
```

Les journaux sont au format JSON (un objet par ligne) : `jq` permet de les filtrer.

Pour chaque avertissement, noter la cause et la recommandation de production. Selon les réglages
de la VM, on peut lire notamment :

| Avertissement | Recommandation |
|---|---|
| Access control is not enabled | activer `security.authorization` (TP 3) |
| Transparent Huge Pages | MongoDB 8 recommande THP à `always` (inverse des versions antérieures à 8.0) |
| `vm.max_map_count` trop bas | augmenter la valeur (sysctl) sur les serveurs chargés |
| swappiness | `vm.swappiness` à 1 sur un serveur dédié |
| bindIp | écoute sur localhost seulement : à ouvrir explicitement (TP 4) |

```bash
cat /sys/kernel/mm/transparent_hugepage/enabled
sysctl vm.swappiness vm.max_map_count
```

> Ne pas modifier le noyau de la VM pendant le TP : on note les écarts, comme lors d'un audit.

## 6. Ouvrir le pare-feu pour le poste Windows

```bash
sudo firewall-cmd --list-all
sudo firewall-cmd --permanent --add-port=27017/tcp
sudo firewall-cmd --reload
```

Depuis Windows (PowerShell) :

```powershell
Test-NetConnection rocky-formation.mshome.net -Port 27017
```

Le test échoue encore : mongod n'écoute que sur 127.0.0.1. Deux protections indépendantes,
le pare-feu et `net.bindIp`, doivent être ouvertes toutes les deux. On le fera au TP 4, avec TLS.

## Résultats attendus

- `mongod --version` affiche `db version v8.3.13`.
- `systemctl is-active mongod` répond `active`, `systemctl is-enabled mongod` répond `enabled`.
- Le processus tourne sous l'utilisateur `mongod`, dans le domaine SELinux `mongod_t`.

## Questions

1. Que se passerait-il au prochain `dnf upgrade` sans la ligne `exclude` ?
2. Pourquoi le paquet crée-t-il un utilisateur `mongod` sans shell ?
3. Quels avertissements de démarrage retrouverez-vous sur le cluster du client ?

<details><summary>Réponses</summary>

1. dnf installerait le dernier patch 8.3 publié sur un seul serveur, hors procédure de
   montée de version roulante (TP 8). Sur un Replica Set, chaque montée de version se planifie.
2. Principe du moindre privilège : le service ne peut pas ouvrir de session, et une faille dans
   mongod ne donne pas un compte interactif.
3. Au minimum THP, swappiness et `vm.max_map_count` si le système n'a pas été réglé. Le contrôle
   d'accès doit déjà être actif : à vérifier au bilan de santé (TP 10).

</details>

## Fin du TP

Laisser mongod démarré : il sert jusqu'au TP 5.
