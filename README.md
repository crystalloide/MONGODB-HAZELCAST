## MONGODB-HAZELCAST : TPs de la formation MongoDB & Hazelcast

Travaux pratiques de la formation de 3 jours **« MongoDB / Hazelcast : installation sécurisée,
haute disponibilité, exploitation et dépannage »**, pour DBA et administrateurs systèmes.

- **Jours 1 et 2** : MongoDB Community **8.3.13** (montée de patch vers le dernier patch 8.3 publié), installation native
  sur Rocky Linux puis Replica Set sécurisé en conteneurs.
- **Jour 3** : Hazelcast Platform **5.6.0** Community en client-serveur, Management Center
  **5.12.1**, CLC **5.7.0**.
- Tout tourne dans **une VM Rocky Linux 10.3 par stagiaire** (Hyper-V, Windows 11), SELinux en
  mode *Enforcing*, firewalld actif, Docker Engine. Ni Kubernetes ni OpenShift.

## Démarrage rapide

Sur la VM (créée avec le kit [`vm-hyperv/`](vm-hyperv/LISEZMOI.md)), dans un terminal :

```bash
cd ~/formation
rm -Rf ~/formation/MONGODB-HAZELCAST
```
```bash
git clone https://github.com/crystalloide/MONGODB-HAZELCAST.git
```
```bash
cd MONGODB-HAZELCAST
echo 'export LAB=~/formation/MONGODB-HAZELCAST' >> ~/.bashrc && source ~/.bashrc
```
```bash
bin/verifier-vm.sh            # prérequis de la VM
```
```bash
bin/construire-images.sh      # 5 images Rocky Linux 10.3 (10 à 15 min)
```

Puis suivre les énoncés dans l'ordre : [`tp/TP00-preparer-la-vm.md`](tp/TP00-preparer-la-vm.md).

## Les handlabs

| TP | Intitulé | Durée | Environnement |
|---|---|---|---|
| **Jour 1** | **MongoDB : installation, sécurité, bases** | **4 h 40** | |
| [0](tp/TP00-preparer-la-vm.md) | Préparer la VM | 30 min | VM |
| [1](tp/TP01-installer-mongodb.md) | Installer MongoDB 8.3.13 sur Rocky Linux | 45 min | natif |
| [2](tp/TP02-configuration-selinux.md) | Configurer mongod et respecter SELinux | 40 min | natif |
| [3](tp/TP03-authentification-roles.md) | Authentification et rôles | 60 min | natif |
| [4](tp/TP04-tls-reseau.md) | TLS et exposition réseau | 60 min | natif |
| [5](tp/TP05-base-applicative.md) | Une base gérée par une application | 45 min | natif |
| **Jour 2** | **MongoDB : Replica Set, exploitation, dépannage** | **5 h** | |
| [6](tp/TP06-replica-set-securise.md) | Replica Set sécurisé | 60 min | `mongo-rs` |
| [7](tp/TP07-bascule-client.md) | Bascule et comportement du client | 40 min | `mongo-rs` |
| [8](tp/TP08-maintenance-montee-patch.md) | Maintenance roulante et montée de patch | 50 min | `mongo-rs` |
| [9](tp/TP09-sauvegarde-restauration.md) | Sauvegarde et restauration | 45 min | `mongo-rs` |
| [10](tp/TP10-supervision-bilan-sante.md) | Supervision et bilan de santé | 45 min | `mongo-rs` |
| [11](tp/TP11-depannage-mongodb.md) | Dépannage MongoDB | 60 min | `mongo-rs` |
| **Jour 3** | **Hazelcast** | **4 h 20 (+ 30 min)** | |
| [12](tp/TP12-installer-hazelcast.md) | Installer Hazelcast 5.6.0 sur la VM | 35 min | natif |
| [13](tp/TP13-cluster-management-center.md) | Cluster de 3 membres et Management Center | 35 min | `hz-cluster` |
| [14](tp/TP14-queues-maps-client.md) | Queues, maps et client | 35 min | `hz-cluster` |
| [15](tp/TP15-tas-gc-charge.md) | Tas et GC sous charge | 45 min | `hz-cluster` |
| [16](tp/TP16-resilience.md) | Résilience | 40 min | `hz-cluster` |
| [17](tp/TP17-durcissement-community.md) | Durcissement Community | 30 min | `hz-cluster`, `hz-durci` |
| [18](tp/TP18-depannage-hazelcast.md) | Dépannage Hazelcast | 40 min | `hz-cluster` |
| [19](tp/TP19-synthese-sql-mongodb.md) | *Optionnel* — Hazelcast SQL sur MongoDB | 30 min | `mongo-rs` + `hz-cluster` |

## Environnements

```
VM Rocky Linux 10.3 (SELinux Enforcing, firewalld, Docker Engine)
├── natif        mongod 8.3.13 par RPM (TP 1 à 5) · Hazelcast 5.6.0 par RPM (TP 12)
├── mongo-rs     mongo1 mongo2 mongo3 (+ mongo4) · toolbox-mongo · appli-fusion     (TP 6 à 11)
├── hz-cluster   hz1 hz2 hz3 (+ hz-intrus) · mancenter :8080 · toolbox-hz           (TP 13 à 18)
├── hz-durci     mêmes membres, réseaux hz-membres / hz-clients séparés            (TP 17)
└── synthese     hz-cluster relié au réseau mongo-reseau                           (TP 19)
```

Règles communes :

- **Installations natives d'abord** (dnf, systemd, SELinux, firewalld, comme sur les VM RHEL 10
  du client) ; le service natif est arrêté avant de lancer une stack.
- **Pas de systemd dans les conteneurs** : mongod et Hazelcast tournent au premier plan, sous leur
  utilisateur de service.
- **Configuration montée en lecture seule** depuis le dépôt (`:ro,z` pour SELinux), données dans
  des volumes nommés.
- **Fichiers sensibles** (keyFile, clés TLS) générés sur chaque VM dans `secrets/`, jamais versionnés ;
  copiés au démarrage du conteneur avec les droits 400.
- **Mémoire** : cache WiredTiger de 0,25 Go par membre, tas Java de 512 Mo par membre Hazelcast,
  une stack à la fois (sauf au TP 19).

## Comptes de formation

| Usage | Compte | Mot de passe |
|---|---|---|
| VM | `formation` (sudo, groupe docker) | `Formation2027!` |
| MongoDB, administrateur | `admin` (root) | `Formation2027` |
| MongoDB, application | `fusion` (readWrite, dbAdmin sur `supervision`) | `Fusion2027` |
| MongoDB, supervision | `monitoring` (clusterMonitor) | `Monitoring2027` |
| MongoDB, rôle personnalisé | `auditeur` (TP 3) | `Auditeur2027` |
| Management Center | `admin` | `Formation2027!` |

Mots de passe de formation uniquement.

## Contenu du dépôt

| Chemin | Rôle |
|---|---|
| `bin/` | `verifier-vm.sh`, `construire-images.sh`, `exporter-images.sh`, `generer-keyfile.sh`, `generer-certificats.sh`, `tout-arreter.sh` |
| `images/` | Dockerfile des images `rocky-base`, `mongodb`, `hazelcast`, `mancenter`, `toolbox` |
| `natif/` | dépôt MongoDB, configuration et surcharge systemd du Hazelcast natif, `mongod.conf` de référence |
| `mongo-rs/` | stack du Replica Set, `mongod.conf` des membres, script de rattrapage `initialiser-rs.sh` |
| `hz-cluster/` | stacks Hazelcast standard et durcie, surcharges des TP 15 et 16 |
| `synthese/` | TP 19 : surcharge réseau, préparation du connecteur, requêtes SQL |
| `mongo/` | scripts mongosh : écriture continue, charge, requête lente, versions, bilan de santé |
| `java/` | `Charge.java`, client de charge Hazelcast (précompilé dans la toolbox) |
| `datasets/` | générateur du journal d'activité (graine fixe : même jeu sur toutes les VM) |
| `pannes/` | catalogue de 16 pannes (`pannes.sh liste`), injection, mode mystère, réparation |
| `tp/` | énoncés des TP, avec solutions repliées |
| `vm-hyperv/` | kit de création de la VM Hyper-V (PowerShell + kickstart) |

Outils de la toolbox : `mongors` (mongosh sur rs0), `mongomembre <membre>` (connexion directe),
`uri-rs` (chaîne de connexion pour mongodump, mongostat…), `clc` (configuration `default`),
`charge` (client de charge Java).

## Préparation par le formateur

1. Créer une VM avec le kit `vm-hyperv/`, cloner le dépôt, `bin/construire-images.sh`.
2. Dérouler les TP une fois (environ 14 h de TP) : les points notés « à valider » concernent les
   téléchargements (`repository.hazelcast.com`, `repo.mongodb.org`) et les versions publiées.
3. En secours sans Internet : `bin/exporter-images.sh exporter`, puis
   `bin/exporter-images.sh charger` sur les autres VM.

## Licence

GPL-3.0 (voir [LICENSE](LICENSE)).
