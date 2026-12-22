# TP 3 — Authentification et rôles

**Durée** : 60 min · **Jour 1** · **Environnement** : VM, installation native · **Point du programme** : sécurisation, authentification, RBAC

## Objectifs

- Activer le contrôle d'accès et créer l'administrateur grâce à l'exception localhost.
- Créer les comptes d'un environnement de production : application (type Axway Fusion),
  supervision, rôle personnalisé.
- Vérifier les refus d'accès et reconnaître l'erreur classique d'`authSource`.

## Comptes de la formation

| Compte | Base d'authentification | Rôles | Mot de passe |
|---|---|---|---|
| `admin` | admin | `root` | `Formation2027` |
| `fusion` | admin | `readWrite` et `dbAdmin` sur `supervision` | `Fusion2027` |
| `monitoring` | admin | `clusterMonitor` | `Monitoring2027` |
| `auditeur` | admin | rôle personnalisé `lectureActivites` | `Auditeur2027` |

> Mots de passe de formation uniquement. En production : `passwordPrompt()` et un coffre-fort.

## 1. Activer l'autorisation

```bash
sudo vim /etc/mongod.conf
```

```yaml
security:
  authorization: enabled
```

```bash
sudo systemctl restart mongod
mongosh --quiet --eval 'db.adminCommand({ listDatabases: 1 })'     # refusé : Unauthorized
```

## 2. Créer l'administrateur par l'exception localhost

Tant qu'aucun utilisateur n'existe, une connexion **depuis localhost** peut créer le premier compte :

```bash
mongosh
```

```javascript
use admin
db.createUser({ user: "admin", pwd: "Formation2027", roles: [ { role: "root", db: "admin" } ] })
exit
```

L'exception est maintenant fermée. Se reconnecter avec le compte :

```bash
mongosh -u admin -p Formation2027 --authenticationDatabase admin --quiet --eval 'db.adminCommand({ listDatabases: 1 }).databases.map(d => d.name)'
```

## 3. Créer les comptes applicatif et de supervision

```bash
mongosh -u admin -p Formation2027 --authenticationDatabase admin
```

```javascript
use admin
// Compte de l'application : limité à sa base
db.createUser({
  user: "fusion", pwd: "Fusion2027",
  roles: [ { role: "readWrite", db: "supervision" }, { role: "dbAdmin", db: "supervision" } ]
})
// Compte de supervision : métriques, aucune donnée métier
db.createUser({ user: "monitoring", pwd: "Monitoring2027", roles: [ { role: "clusterMonitor", db: "admin" } ] })

// Rôle personnalisé : lecture d'une seule collection
db.createRole({
  role: "lectureActivites",
  privileges: [ { resource: { db: "supervision", collection: "activites" }, actions: [ "find" ] } ],
  roles: []
})
db.createUser({ user: "auditeur", pwd: "Auditeur2027", roles: [ { role: "lectureActivites", db: "admin" } ] })

db.getUsers().users.map(u => ({ user: u.user, roles: u.roles }))
```

## 4. Vérifier les droits de chaque compte

```bash
# fusion écrit dans sa base...
mongosh "mongodb://fusion:Fusion2027@localhost/supervision?authSource=admin" --quiet \
  --eval 'db.activites.insertOne({ flux: "TEST", statut: "OK", horodatage: new Date() })'
# ... mais ne lit pas une autre base
mongosh "mongodb://fusion:Fusion2027@localhost/admin?authSource=admin" --quiet \
  --eval 'db.system.users.find().toArray()'

# monitoring voit les métriques, pas les données
mongosh "mongodb://monitoring:Monitoring2027@localhost/?authSource=admin" --quiet \
  --eval 'db.serverStatus().connections'
mongosh "mongodb://monitoring:Monitoring2027@localhost/supervision?authSource=admin" --quiet \
  --eval 'db.activites.findOne()'

# auditeur lit activites, n'écrit pas
mongosh "mongodb://auditeur:Auditeur2027@localhost/supervision?authSource=admin" --quiet \
  --eval 'printjson(db.activites.findOne()); db.activites.insertOne({ x: 1 })'
```

Noter pour chaque commande : accepté ou refusé, et le code d'erreur (`Unauthorized`, code 13).

## 5. L'erreur classique d'`authSource`

```bash
mongosh "mongodb://fusion:Fusion2027@localhost/supervision" --quiet --eval 'db.activites.countDocuments()'
```

« Authentication failed » : sans `authSource`, le client s'authentifie sur la base de la chaîne de
connexion (`supervision`), alors que le compte est défini dans `admin`.

Côté serveur :

```bash
sudo jq -c 'select(.c == "ACCESS") | {t: .t["$date"], msg: .msg, user: .attr.principalName, db: .attr.authenticationDatabase, err: .attr.error}' \
  /var/log/mongodb/mongod.log | tail -5
```

Le journal indique la base d'authentification utilisée : le diagnostic se fait en quelques secondes.

## Résultats attendus

- Sans authentification, seules les commandes comme `ping` ou `hello` répondent.
- Chaque compte n'obtient que ses droits ; les refus renvoient `Unauthorized`.
- L'erreur d'`authSource` apparaît dans le journal avec `authenticationDatabase: "supervision"`.

## Questions

1. Pourquoi créer `fusion` dans `admin` plutôt que dans `supervision` ?
2. Que donne `clusterMonitor` de plus que `read` sur `admin` ?
3. Comment vérifier, sur le cluster du client, qu'aucun compte n'a plus de droits que nécessaire ?

<details><summary>Réponses</summary>

1. Les comptes restent au même endroit, quelle que soit la base utilisée ; les droits se donnent par
   base dans les rôles. Les deux choix fonctionnent, l'important est que l'application utilise le bon
   `authSource`.
2. Les commandes de supervision (`serverStatus`, `replSetGetStatus`, `top`, `currentOp`...) sur tout
   le cluster, sans accès en lecture aux données métier.
3. `db.getSiblingDB("admin").getUsers()` et `getRoles({ showPrivileges: true })` ; le script de bilan
   de santé (TP 10) liste les comptes et leurs rôles.

</details>

## Fin du TP

Les connexions locales demandent maintenant un compte :
`mongosh -u admin -p Formation2027 --authenticationDatabase admin`.
