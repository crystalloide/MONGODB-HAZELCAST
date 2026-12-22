# TP 12 — Installer Hazelcast 5.6.0 sur la VM

**Durée** : 35 min · **Jour 3** · **Environnement** : VM, installation native · **Point du programme** : installation

## Objectifs

- Installer OpenJDK 21 et Hazelcast 5.6.0 par le dépôt RPM officiel.
- Configurer le service systemd sans modifier l'unité du paquet : configuration dans `/etc`, tas
  fixe, G1 explicite, journal GC.
- Lire les journaux de démarrage : adresse, cluster, partitions.

Le client utilise Hazelcast intégré à Axway Fusion. Installer un membre à la main permet de voir ce
que la plateforme cache : la JVM, ses options et la configuration du membre.

## 1. Installer Java et Hazelcast

```bash
sudo dnf install -y java-21-openjdk-headless
java -version

sudo curl -fsSL -o /etc/yum.repos.d/hazelcast-rpm-stable.repo \
     https://repository.hazelcast.com/rpm/stable/hazelcast-rpm-stable.repo
cat /etc/yum.repos.d/hazelcast-rpm-stable.repo
dnf list --showduplicates hazelcast | tail -5
sudo dnf install -y hazelcast-5.6.0
hz -V
```

> **Si le dépôt Hazelcast est inaccessible** (clé GPG refusée, réseau) : `$LAB/natif/hazelcast-installer-tarball.sh`
> installe la même version depuis l'archive GitHub, avec un utilisateur et une unité équivalents.

## 2. Explorer l'installation

```bash
rpm -ql hazelcast | grep -vE '/lib/|licenses' | head -30
ls -l /usr/bin/hz*                       # liens vers /usr/lib/hazelcast/bin
getent passwd hazelcast
systemctl cat hazelcast                  # ExecStart=hz-start, User=hazelcast
ls /usr/lib/hazelcast/config/
```

Par défaut, le membre lirait `/usr/lib/hazelcast/config/hazelcast.xml`, qui active la découverte
**multicast** : tout membre du même réseau avec le même nom de cluster le rejoindrait.

## 3. Configurer le membre

Configuration dans `/etc/hazelcast` (hors du paquet, conservée aux mises à jour) :

```bash
sudo mkdir -p /etc/hazelcast
sudo cp $LAB/natif/hazelcast-natif.yaml /etc/hazelcast/hazelcast.yaml
cat /etc/hazelcast/hazelcast.yaml
```

Surcharge de l'unité systemd (*drop-in*), sans toucher au fichier du paquet :

```bash
cat $LAB/natif/hazelcast.service.d/formation.conf
sudo mkdir -p /etc/systemd/system/hazelcast.service.d
sudo cp $LAB/natif/hazelcast.service.d/formation.conf /etc/systemd/system/hazelcast.service.d/
sudo systemctl daemon-reload
systemctl cat hazelcast                  # unité du paquet + surcharge
```

Options JVM retenues, celles que le client règle dans Axway Fusion :

| Option | Rôle |
|---|---|
| `-Xms512m -Xmx512m` | tas fixe : pas de redimensionnement, mémoire réservée dès le départ |
| `-XX:+UseG1GC` | ramasse-miettes G1, explicite (c'est le défaut de Java 21, mais l'écrire évite les surprises) |
| `-Xlog:gc*:file=...` | journal GC tournant : 5 fichiers de 20 Mo |

## 4. Démarrer et lire les journaux

```bash
sudo systemctl enable --now hazelcast
systemctl status hazelcast --no-pager
journalctl -u hazelcast -n 60 --no-pager
```

Repérer dans le journal :

- le fichier de configuration chargé (`Loading configuration '/etc/hazelcast/hazelcast.yaml'`) ;
- la version et l'adresse (`Hazelcast Platform 5.6.0 (20251015) starting at [127.0.0.1]:5701`) ;
- le nom du cluster (`Cluster name: natif`) ;
- `Members {size:1, ver:1}` : le membre est seul ;
- `is STARTED` : le membre accepte les clients ;
- l'avertissement de `hz-start`, script obsolète appelé par l'unité du paquet.

Les 271 partitions (valeur par défaut) ne sont réparties qu'à la première utilisation d'une structure
de données.

```bash
journalctl -u hazelcast | grep -E 'Loading configuration|starting at|Cluster name|Members \{|is STARTED'
ps -o user,pid,rss,args -C java | tr ' ' '\n' | grep -E '^-X|^-XX' | sort -u
sudo ss -ltnp | grep 5701
sudo tail -n 5 /var/log/hazelcast/gc.log
```

## 5. Arrêt propre

```bash
sudo systemctl stop hazelcast
journalctl -u hazelcast -n 10 --no-pager      # « Hazelcast Shutdown is completed »
```

`SuccessExitStatus=143` dans l'unité : l'arrêt par SIGTERM (128 + 15) est un arrêt normal.

## Résultats attendus

- `hz -V` affiche la version 5.6.0.
- Le membre démarre sous l'utilisateur `hazelcast` avec les options JVM de la surcharge.
- `/var/log/hazelcast/gc.log` se remplit.

## Questions

1. Pourquoi une surcharge (*drop-in*) plutôt que modifier `/usr/lib/systemd/system/hazelcast.service` ?
2. Pourquoi désactiver le multicast en production ?
3. Que se passerait-il sans `-Xms` ni `-Xmx` sur une VM de 12 Go ?

<details><summary>Réponses</summary>

1. Le fichier du paquet est remplacé à chaque mise à jour ; la surcharge dans `/etc/systemd/system`
   est conservée et montre clairement ce qui diffère du standard.
2. N'importe quel membre (ou poste de développement) du même réseau et du même nom de cluster
   rejoindrait le cluster et recevrait des données. La liste explicite des membres (TCP-IP) maîtrise
   la composition du cluster.
3. La JVM prendrait par défaut un tas maximum de 25 % de la RAM (3 Go), qui grandit à la demande :
   comportement variable d'un serveur à l'autre, et risque de concurrence avec les autres services.

</details>

## Fin du TP

```bash
sudo systemctl disable --now hazelcast
```

Le port 5701 doit être libre pour la stack du TP 13.
