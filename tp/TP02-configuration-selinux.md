# TP 2 — Configurer mongod et respecter SELinux

**Durée** : 40 min · **Jour 1** · **Environnement** : VM, installation native · **Point du programme** : configuration, SELinux

## Objectifs

- Modifier `/etc/mongod.conf` et vérifier la configuration réellement chargée.
- Changer un paramètre à chaud avec `setParameter`.
- Déplacer le répertoire de données, constater le refus de SELinux et le corriger proprement,
  sans désactiver SELinux.

## 1. Modifier la configuration

```bash
sudo cp /etc/mongod.conf /etc/mongod.conf.origine
sudo vim /etc/mongod.conf
```

Ajouter ou modifier :

```yaml
storage:
  dbPath: /var/lib/mongo
  wiredTiger:
    engineConfig:
      cacheSizeGB: 1            # par défaut : 50 % de (RAM - 1 Go)

operationProfiling:
  mode: slowOp
  slowOpThresholdMs: 100
```

> YAML : indentation par espaces uniquement, jamais de tabulation.

```bash
sudo systemctl restart mongod
systemctl status mongod --no-pager
mongosh --quiet --eval 'printjson(db.adminCommand({ getCmdLineOpts: 1 }).parsed)'
mongosh --quiet --eval 'db.serverStatus().wiredTiger.cache["maximum bytes configured"] / 1024 / 1024'
```

## 2. Paramètres à chaud

Certains réglages se changent sans redémarrage, mais ne survivent pas à un redémarrage :

```bash
mongosh --quiet --eval 'db.adminCommand({ getParameter: 1, logLevel: 1 })'
mongosh --quiet --eval 'db.adminCommand({ setParameter: 1, logLevel: 1 })'
sudo tail -n 5 /var/log/mongodb/mongod.log | jq -c '{s: .s, c: .c, msg: .msg}'   # lignes D1 (debug)
mongosh --quiet --eval 'db.adminCommand({ setParameter: 1, logLevel: 0 })'
mongosh --quiet --eval 'db.setProfilingLevel(1, { slowms: 50 })'                 # profiler de la base courante
```

Pour rendre un paramètre permanent : section `setParameter:` de `mongod.conf`.

## 3. Repérer les refus SELinux existants

```bash
sudo ausearch -m AVC -ts today -c mongod | audit2why | head -40
```

Selon la version de la politique, mongod peut déjà déclencher des refus non bloquants (lecture de
`/sys/fs/cgroup` ou `/proc/net/netstat` par la collecte de diagnostics FTDC). MongoDB publie une
politique complémentaire pour ces cas : <https://github.com/mongodb/mongodb-selinux>.

## 4. Déplacer les données vers `/data/mongo`

Cas fréquent en production : les données sur un volume dédié.

```bash
sudo systemctl stop mongod
sudo mkdir -p /data/mongo
sudo cp -a /var/lib/mongo/. /data/mongo/
sudo chown -R mongod:mongod /data/mongo
sudo sed -i 's|dbPath: /var/lib/mongo|dbPath: /data/mongo|' /etc/mongod.conf
grep dbPath /etc/mongod.conf
sudo systemctl start mongod
```

Le service ne démarre pas. Diagnostiquer, dans cet ordre :

```bash
systemctl status mongod --no-pager
sudo journalctl -u mongod -n 20 --no-pager
sudo tail -n 20 /var/log/mongodb/mongod.log | jq -c '{c: .c, msg: .msg, attr: .attr}'
ls -ldZ /var/lib/mongo /data/mongo
sudo ausearch -m AVC -ts recent | audit2why
```

Les droits Unix sont bons (`mongod:mongod`) mais le contexte SELinux de `/data/mongo` est
`default_t` : le domaine `mongod_t` n'a pas le droit d'y écrire.

## 5. Corriger avec le bon contexte

```bash
sudo semanage fcontext -l | grep mongod_var_lib_t           # règle existante pour /var/lib/mongo
sudo semanage fcontext -a -t mongod_var_lib_t '/data/mongo(/.*)?'
sudo restorecon -Rv /data/mongo
ls -ldZ /data/mongo
sudo systemctl start mongod
systemctl is-active mongod
mongosh --quiet --eval 'db.adminCommand({ getCmdLineOpts: 1 }).parsed.storage.dbPath'
```

La règle `semanage fcontext` est permanente : un `restorecon` ou un ré-étiquetage complet du système
garde le bon contexte, contrairement à `chcon`.

## Résultats attendus

- `getCmdLineOpts` montre `cacheSizeGB: 1`, le profiler en `slowOp` et `dbPath: /data/mongo`.
- `ls -ldZ /data/mongo` affiche `mongod_var_lib_t`.
- SELinux est toujours en mode *Enforcing*.

## Questions

1. Pourquoi `setenforce 0` n'est-il pas une correction ?
2. Quelle différence entre `chcon` et `semanage fcontext` + `restorecon` ?
3. Quel autre déplacement provoquerait le même refus ?

<details><summary>Réponses</summary>

1. Il désactive la protection pour tout le système, jusqu'au prochain redémarrage seulement, et masque
   la cause. Le correctif est de donner au répertoire le type attendu par la politique.
2. `chcon` change l'étiquette du fichier, mais un `restorecon` (ou un ré-étiquetage au démarrage) la
   remet selon les règles. `semanage fcontext` ajoute la règle, `restorecon` l'applique.
3. Un journal hors de `/var/log/mongodb` (type `mongod_log_t`), un port autre que 27017-27019
   (`semanage port -a -t mongod_port_t -p tcp <port>`), un keyFile ou des certificats dans un
   répertoire au type inattendu.

</details>

## Fin du TP

mongod tourne avec ses données dans `/data/mongo`. La configuration de référence de fin de journée
est dans `natif/mongod.conf.securise`.
