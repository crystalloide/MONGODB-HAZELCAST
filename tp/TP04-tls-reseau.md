# TP 4 — TLS et exposition réseau

**Durée** : 60 min · **Jour 1** · **Environnement** : VM, installation native · **Point du programme** : sécurisation, TLS, réseau

## Objectifs

- Créer une autorité de certification (CA) de formation, un certificat serveur et un certificat client.
- Passer mongod en `requireTLS`, puis se connecter avec mongosh et avec Compass depuis Windows.
- Reconnaître les refus TLS typiques : CA inconnue, nom absent du certificat, client sans TLS.
- Ouvrir le réseau au strict nécessaire : `bindIp` et règle firewalld limitée au poste Windows.

## 1. Générer la CA et les certificats

```bash
cd $LAB
bin/generer-certificats.sh vm client
openssl x509 -in secrets/tls/vm.pem -noout -subject -issuer -dates -ext subjectAltName,extendedKeyUsage
openssl verify -CAfile secrets/tls/ca.pem secrets/tls/vm.crt
```

Le certificat `vm` porte dans ses SAN le nom court de la VM, `<nom>.mshome.net`, `localhost`,
`127.0.0.1` et l'IP actuelle de la VM. `vm.pem` contient le certificat **et** sa clé privée,
format attendu par `net.tls.certificateKeyFile`.

> Les fichiers de `secrets/` ne sont jamais versionnés (`.gitignore`).

## 2. Installer les fichiers pour mongod

```bash
sudo mkdir -p /etc/mongodb/tls
sudo install -o mongod -g mongod -m 0400 secrets/tls/vm.pem /etc/mongodb/tls/vm.pem
sudo install -o root   -g root   -m 0644 secrets/tls/ca.pem /etc/mongodb/tls/ca.pem
sudo restorecon -Rv /etc/mongodb
ls -lZ /etc/mongodb/tls
```

## 3. Activer TLS et ouvrir l'écoute

```bash
IP=$(hostname -I | awk '{print $1}'); echo "IP de la VM : $IP"
sudo vim /etc/mongod.conf
```

```yaml
net:
  port: 27017
  bindIp: 127.0.0.1,172.x.y.z               # remplacer par l'IP de la VM
  tls:
    mode: requireTLS
    certificateKeyFile: /etc/mongodb/tls/vm.pem
    CAFile: /etc/mongodb/tls/ca.pem
    allowConnectionsWithoutCertificates: true
```

```bash
sudo systemctl restart mongod && systemctl is-active mongod
sudo ss -ltn | grep 27017                   # 127.0.0.1 et l'IP de la VM
```

> L'IP vient du DHCP du commutateur « Default Switch » et peut changer après un redémarrage de
> Windows : mongod refuserait alors de démarrer (adresse introuvable). En production, les serveurs
> ont une adresse fixe.

## 4. Se connecter avec TLS

```bash
H=$(hostname -I | awk '{print $1}')        # l'IP figure dans les SAN du certificat
mongosh --tls --tlsCAFile /etc/mongodb/tls/ca.pem --host $H \
        -u admin -p Formation2027 --authenticationDatabase admin \
        --quiet --eval 'db.adminCommand({ connectionStatus: 1 }).authInfo.authenticatedUsers'
```

Pour éviter de répéter les options, un fichier `~/.mongoshrc.js` ne suffit pas (il s'exécute après
la connexion) : on garde un alias.

```bash
echo "alias mgo='mongosh --tls --tlsCAFile /etc/mongodb/tls/ca.pem --host 127.0.0.1 -u admin -p Formation2027 --authenticationDatabase admin'" >> ~/.bashrc
source ~/.bashrc
mgo --quiet --eval 'db.version()'
```

## 5. Provoquer les refus TLS

Exécuter chaque commande, noter le message côté client **et** côté serveur
(`sudo tail -n 3 /var/log/mongodb/mongod.log | jq -c '{c: .c, msg: .msg, err: .attr.error}'`).

```bash
# a. Client sans TLS
mongosh --host $H --quiet --eval 'db.version()'

# b. CA inconnue : on présente le magasin de CA du système à la place de la CA de formation
mongosh --tls --tlsCAFile /etc/pki/tls/certs/ca-bundle.crt --host $H --quiet --eval 'db.version()'

# c. Nom absent du SAN : localhost.localdomain mène à 127.0.0.1, mais n'est pas dans le certificat
mongosh --tls --tlsCAFile /etc/mongodb/tls/ca.pem --host localhost.localdomain --quiet --eval 'db.version()'

# d. Désactiver la vérification du nom (à ne jamais faire en production)
mongosh --tls --tlsCAFile /etc/mongodb/tls/ca.pem --tlsAllowInvalidHostnames --host localhost.localdomain \
        -u admin -p Formation2027 --authenticationDatabase admin --quiet --eval 'db.version()'
```

Bonus : connexion avec le certificat client (présenté, vérifié, mais l'authentification reste par
mot de passe) :

```bash
mongosh --tls --tlsCAFile /etc/mongodb/tls/ca.pem --tlsCertificateKeyFile $LAB/secrets/tls/client.pem \
        --host $H -u admin -p Formation2027 --authenticationDatabase admin --quiet --eval 'db.version()'
```

## 6. Restreindre le pare-feu au poste Windows

Le poste Windows joint la VM depuis l'adresse de la passerelle du commutateur Hyper-V :

```bash
GW=$(ip route | awk '/^default/ {print $3; exit}')
echo "Poste Windows : $GW"
sudo firewall-cmd --permanent --remove-port=27017/tcp
sudo firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=${GW}/32 port port=27017 protocol=tcp accept"
sudo firewall-cmd --reload
sudo firewall-cmd --list-rich-rules
```

## 7. Se connecter avec Compass depuis Windows

1. Copier `secrets/tls/ca.pem` sur le Bureau Windows (copier-coller de fichier par le Bureau à
   distance, ou `scp formation@rocky-formation.mshome.net:formation/MONGODB-HAZELCAST/secrets/tls/ca.pem .`).
2. Dans Compass, nouvelle connexion :
   `mongodb://admin@rocky-formation.mshome.net:27017/?authSource=admin&tls=true&directConnection=true`
3. Onglet **TLS/SSL** : *Certificate Authority* = `ca.pem`. Saisir le mot de passe.
4. Parcourir la base `supervision`.

Depuis PowerShell, vérifier aussi : `Test-NetConnection rocky-formation.mshome.net -Port 27017`.

## Résultats attendus

| Test | Résultat |
|---|---|
| a. sans TLS | connexion fermée par le serveur ; journal : `Error receiving request from client... SSL handshake` |
| b. CA inconnue | client : `self-signed certificate in certificate chain` |
| c. nom absent du SAN | client : `Hostname/IP does not match certificate's altnames` |
| d. vérification désactivée | connexion acceptée : le chiffrement ne protège plus d'un serveur usurpé |
| Compass | connexion établie, données visibles |

## Questions

1. Pourquoi `allowConnectionsWithoutCertificates: true` ?
2. Que se passe-t-il à l'expiration du certificat serveur ? Comment s'en prémunir ?
3. Pourquoi deux protections, `bindIp` et firewalld ?

<details><summary>Réponses</summary>

1. Les clients s'authentifient par mot de passe (SCRAM) : on chiffre et on vérifie le serveur, sans
   exiger de certificat client. Sans cette option, tout client devrait présenter un certificat signé
   par la CA.
2. Les clients refusent la connexion : panne totale. Superviser la date (`openssl x509 -enddate`),
   renouveler à l'avance ; mongod 5.0+ recharge les certificats à chaud avec
   `db.adminCommand({ rotateCertificates: 1 })`.
3. Défense en profondeur : une erreur de configuration de l'une est compensée par l'autre.
   `bindIp` limite les interfaces, firewalld limite les sources.

</details>

## Fin du TP

Comparer la configuration avec la référence : `diff /etc/mongod.conf $LAB/natif/mongod.conf.securise`.
