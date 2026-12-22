## TP00 - *Préparer la VM*

**Durée** : 30 min · **Jour 1** · **Environnement** : VM Rocky Linux 10.3 · **Point du programme** : environnement de TP

## Objectifs

- Vérifier que la VM répond aux prérequis des TP : système, processeur, SELinux, pare-feu, Docker, mémoire.
- Récupérer le dépôt des handlabs et construire les images de la formation.
- Se connecter à la VM depuis Windows (Bureau à distance, SSH ou VS Code).

## 1. Se connecter à la VM

La VM a été créée avec le kit Hyper-V (`Creer-VM-Formation.ps1`). Depuis Windows :

- **Terminal par SSH** (Terminal Windows ou PowerShell) : `ssh formation@rocky-formation.mshome.net`.
  C'est là qu'on colle les commandes des TP.
- **VS Code** : extension *Remote - SSH*, hôte `formation@rocky-formation.mshome.net` : terminal et
  édition des fichiers de configuration dans la même fenêtre.
- **Bureau à distance** : double-cliquer sur le fichier `rocky-formation.rdp` posé sur le Bureau
  (utilisateur `formation`), pour le bureau GNOME et le copier-coller de **fichiers**.

> **Coller les commandes par SSH, pas par le Bureau à distance.** Le presse-papiers RDP convertit le
> texte collé de Windows vers la VM : `\` arrive sous la forme `\u005c` et `à` sous la forme `\u00e0`,
> ce qui casse les commandes. Les fichiers copiés passent sans dommage.

> Le nom `rocky-formation.mshome.net` est fourni par le commutateur « Default Switch » d'Hyper-V.
> Si le nom ne répond pas, utiliser l'IP affichée par `hostname -I` dans la VM.

## 2. Récupérer le dépôt

Dans un terminal de la VM :

```bash
cd ~/formation
git clone https://github.com/crystalloide/MONGODB-HAZELCAST.git
```
```bash
cd MONGODB-HAZELCAST
echo 'export LAB=~/formation/MONGODB-HAZELCAST' >> ~/.bashrc
source ~/.bashrc
```

Dans tous les TP, `$LAB` désigne la racine du dépôt.

## 3. Vérifier la VM

```bash
cd $LAB
```
```bash
bin/verifier-vm.sh
```

Contrôler chaque ligne. Les mêmes vérifications à la main :

```bash
cat /etc/rocky-release                       # Rocky Linux release 10.3
getenforce                                   # Enforcing
sudo firewall-cmd --state                    # running
grep -c avx2 /proc/cpuinfo                   # > 0 (MongoDB 8 exige AVX)
/lib64/ld-linux-x86-64.so.2 --help | grep x86-64-v3
free -h ; nproc ; df -h / /var/lib/docker
```
```bash
docker version --format '{{.Server.Version}}'
```
```bash
docker compose version
id -nG                                       # doit contenir docker
```

> **Si `docker info` échoue avec « permission denied »** : l'utilisateur vient d'être ajouté au groupe
> `docker`. Se déconnecter puis se reconnecter (ou `newgrp docker`).

## 4. Construire les images

Les 5 images partent de `rockylinux/rockylinux:10.3`. La construction télécharge les paquets
(compter 10 à 15 minutes la première fois). Pour MongoDB, le script construit la 8.3.13 et le dernier
patch 8.3 réellement publié pour RHEL 10, cible de la montée de patch du TP 8 :

```bash
cd $LAB
bin/construire-images.sh
```
```bash
docker image ls 'formation/*'
```

| Image | Contenu | Utilisée par |
|---|---|---|
| `formation/rocky-base:10.3` | Rocky Linux 10.3 + outils d'administration | toutes les images |
| `formation/mongodb:8.3.13` et `:<dernier patch>` | `mongodb-org-server` par RPM, point d'entrée sans systemd | stack mongo-rs |
| `formation/hazelcast:5.6.0` | OpenJDK 21 + Hazelcast 5.6.0 Community | stack hz-cluster |
| `formation/mancenter:5.12.1` | Management Center 5.12.1 | stack hz-cluster |
| `formation/toolbox` | mongosh, outils MongoDB, CLC 5.7.0, client de charge Java | toutes les stacks |

> **Secours sans Internet** : une VM déjà prête exporte ses images avec
> `bin/exporter-images.sh exporter`, les autres les chargent avec `bin/exporter-images.sh charger`.

## 5. Repérer le contenu du dépôt

```bash
cd $LAB && ls
```

| Dossier | Rôle |
|---|---|
| `bin/` | vérification de la VM, construction des images, génération des secrets |
| `natif/` | fichiers d'installation native (dépôts, unités systemd, configurations de référence) |
| `mongo-rs/` | stack Docker Compose du Replica Set (TP 6 à 11) |
| `hz-cluster/` | stack Docker Compose du cluster Hazelcast (TP 13 à 18) |
| `synthese/` | TP 19 optionnel : Hazelcast SQL sur MongoDB |
| `mongo/`, `java/`, `datasets/` | scripts de charge, bilan de santé, jeu de données |
| `pannes/` | catalogue de pannes des TP 11 et 18 |
| `tp/` | les énoncés |

## Résultats attendus

- `bin/verifier-vm.sh` se termine sans erreur (`0 erreurs`). Les avertissements sur les images et
  les secrets disparaissent au fil des TP.
- `docker image ls 'formation/*'` liste 6 images.

## Questions

1. Pourquoi les TP gardent-ils SELinux en mode *Enforcing* ?
2. Pourquoi une VM avec Docker Engine plutôt que Docker Desktop sur Windows ?

<details><summary>Réponses</summary>

1. Les serveurs RHEL 10 du client tournent en *Enforcing*. Un TP réussi avec SELinux désactivé ne
   prouve rien pour la production : le TP 2 montre justement un refus SELinux et sa correction.
2. Docker Desktop exige un abonnement en entreprise ; Docker Engine est libre (Apache 2.0). La VM
   Rocky Linux reproduit aussi les gestes des VM RHEL 10 : dnf, systemd, SELinux, firewalld.

</details>
