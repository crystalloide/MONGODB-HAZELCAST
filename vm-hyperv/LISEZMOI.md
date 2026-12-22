# VM de formation MongoDB / Hazelcast — Hyper-V

Ce kit crée, sans intervention, la VM des handlabs :

- **Rocky Linux 10.3**, environnement « Server with GUI » (bureau GNOME), SELinux en mode enforcing, firewalld actif ;
- **Bureau à distance (RDP) avec copier-coller** entre Windows et la VM, dans les deux sens (texte, images, fichiers) ;
  le texte collé de Windows vers la VM demande le correctif `corriger-presse-papiers-rdp.sh` (voir l'étape 3) ;
- **Docker Engine** et le plugin Compose (dépôt officiel Docker), **Visual Studio Code**, git, jq, vim, tmux ;
- un compte stagiaire `formation`, administrateur par `sudo`, membre du groupe `docker`.

MongoDB et Hazelcast ne sont **pas** préinstallés : leur installation fait l'objet des TP 1 et 12.

## Contenu du kit

| Fichier | Rôle |
| --- | --- |
| `Creer-VM-Formation.ps1` | Crée la VM, lance l'installation automatique, attend le premier démarrage, crée le raccourci RDP |
| `Connecter-VM.ps1` | Retrouve l'adresse IP de la VM, met à jour le raccourci RDP du Bureau et ouvre la connexion |
| `ks/rocky10-formation.ks` | Fichier kickstart : installation automatique de Rocky Linux et préparation de la VM |
| `corriger-presse-papiers-rdp.sh` | À lancer dans la VM : corrige le texte collé de Windows vers la VM (Bureau à distance) |

## Prérequis sur le PC Windows

- Windows 11 **Pro, Entreprise ou Éducation** (Hyper-V n'existe pas dans l'édition Famille).
- Virtualisation activée dans le BIOS/UEFI (Intel VT-x ou AMD-V).
- Hyper-V activé. Dans un PowerShell **administrateur**, puis redémarrer :
  ```powershell
  Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
  ```
- 16 Go de RAM au moins sur le PC (la VM en prend 12), et 80 Go libres sur le disque.
- Un accès Internet (mises à jour, Docker, VS Code au premier démarrage).

## Étape 1 — Télécharger l'ISO Rocky Linux 10.3

Télécharger le DVD complet (environ 10 Go) et son fichier de contrôle :

- https://download.rockylinux.org/pub/rocky/10/isos/x86_64/Rocky-10.3-x86_64-dvd1.iso
- https://download.rockylinux.org/pub/rocky/10/isos/x86_64/Rocky-10.3-x86_64-dvd1.iso.CHECKSUM

Vérifier l'empreinte, qui doit être identique à la ligne SHA256 du fichier CHECKSUM :

```powershell
Get-FileHash C:\ISO\Rocky-10.3-x86_64-dvd1.iso -Algorithm SHA256
```

## Étape 2 — Créer la VM

Dans un PowerShell **administrateur**, depuis le dossier du kit :

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\Creer-VM-Formation.ps1 -IsoPath C:\ISO\Rocky-10.3-x86_64-dvd1.iso
```

Paramètres utiles (tous facultatifs) :

| Paramètre | Défaut | Rôle |
| --- | --- | --- |
| `-VMName` | `rocky-formation` | Nom de la VM et nom d'hôte Linux |
| `-VMRoot` | `C:\Hyper-V` | Dossier des fichiers de la VM |
| `-CPU` | `4` | Nombre de vCPU |
| `-MemoryGB` | `12` | Mémoire fixe (16 si le PC le permet) |
| `-DiskGB` | `60` | Taille du disque système |
| `-User` / `-Password` | `formation` / `Formation2027!` | Compte stagiaire (aussi utilisé pour l'accès RDP) |
| `-SwitchName` | `Default Switch` | Commutateur Hyper-V (NAT, accès Internet) |

Déroulement (de 40 à 70 minutes au total) :

1. Le script prépare un petit disque `OEMDRV` qui contient le kickstart, puis crée la VM :
   génération 2, Secure Boot « Microsoft UEFI Certificate Authority », compatibilité processeur désactivée
   (Rocky Linux 10 exige un CPU x86-64-v3), mémoire fixe.
2. La fenêtre de la VM s'ouvre. Au menu de démarrage, choisir **« Install Rocky Linux 10.3 »**
   (sinon le test du DVD démarre seul au bout de 60 secondes et rallonge l'installation).
   Si Windows propose de formater un nouveau disque pendant la préparation, cliquer sur **Annuler**.
3. L'installation se déroule seule, puis la VM s'éteint.
4. Le script retire l'ISO et le disque OEMDRV (qui contient le mot de passe en clair), puis redémarre la VM.
5. Au premier démarrage, la VM installe les mises à jour, Docker Engine et VS Code, redémarre si besoin,
   puis active le Bureau à distance. Journal : `/var/log/formation-firstboot.log`.
6. Le script crée le raccourci `rocky-formation.rdp` sur le Bureau Windows.

## Étape 3 — Se connecter

### Bureau à distance (usage normal, avec copier-coller)

1. Double-cliquer sur `rocky-formation.rdp` sur le Bureau Windows.
2. Saisir `formation` et le mot de passe : c'est l'accès au service RDP.
3. L'écran de connexion GNOME s'affiche : saisir de nouveau `formation` et le mot de passe.
4. Le copier-coller fonctionne avec Ctrl+C / Ctrl+V entre Windows et la VM ; dans le terminal GNOME,
   utiliser Ctrl+Maj+C / Ctrl+Maj+V.

### Corriger le texte collé de Windows vers la VM

Sans correctif, le texte collé arrive avec ses caractères non ASCII et ses barres obliques inverses
écrits en séquences Unicode (`à` → `\u00e0`, `\` → `\u005c`), dans toutes les applications. Les
fichiers copiés passent sans dommage.

Cause : la bibliothèque WinPR de FreeRDP 3 traite le format `text/plain` comme de l'ASCII avec
séquences `\uXXXX` hors de Windows, et `gnome-remote-desktop` lui demande ce format pour convertir le
texte reçu de Windows. Le script `corriger-presse-papiers-rdp.sh` reconstruit le paquet
`gnome-remote-desktop` de la VM en demandant le format UTF-8 (`text/plain;charset=utf-8`), l'installe
et le verrouille (`dnf versionlock`) pour qu'une mise à jour ne l'écrase pas.

Sur la VM, depuis le dépôt des TP (une seule fois, environ 10 minutes) :

```bash
cd ~/formation/MONGODB-HAZELCAST
vm-hyperv/corriger-presse-papiers-rdp.sh
sudo systemctl reboot
```

Le paquet construit est copié dans le dossier personnel (`~/gnome-remote-desktop-*.formation1.*.rpm`).
Sur les autres VM de même version, il suffit de l'installer :
`vm-hyperv/corriger-presse-papiers-rdp.sh ~/gnome-remote-desktop-<version>.formation1.x86_64.rpm`.

Après une mise à jour de `gnome-remote-desktop` (`sudo dnf versionlock delete gnome-remote-desktop`,
puis `sudo dnf upgrade`), relancer le script.

L'adresse IP de la VM peut changer quand Windows redémarre. Dans ce cas, relancer :

```powershell
.\Connecter-VM.ps1
```

### SSH et VS Code (alternative)

- Terminal Windows : `ssh formation@<adresse IP affichée par Connecter-VM.ps1>`
- VS Code sous Windows avec l'extension Remote-SSH : même adresse ; les fichiers de la VM s'éditent dans VS Code.

### Console Hyper-V (maintenance uniquement)

La console Hyper-V ne partage pas le presse-papiers avec Rocky Linux 10. Le menu
**Presse-papiers > Taper le texte du presse-papiers** permet seulement d'y « taper » un texte copié sous Windows.
Ne pas rester connecté en console avec le compte `formation` pendant une session RDP.

## Étape 4 — Vérifier la VM

Dans un terminal de la VM :

```bash
/lib64/ld-linux-x86-64.so.2 --help | grep x86-64-v3   # doit afficher « supported »
getenforce                                            # Enforcing
sudo firewall-cmd --list-all                          # ssh et 3389/tcp ouverts
docker compose version
docker run --rm rockylinux/rockylinux:10.3 cat /etc/rocky-release
code --version
```

Ouvrir une nouvelle session si `docker` refuse l'accès (l'ajout au groupe `docker` prend effet à la connexion suivante).

## Étape 5 — Dupliquer la VM pour les postes des stagiaires

Préparer une seule VM complète, l'éteindre, puis l'exporter :

```powershell
Stop-VM -Name rocky-formation
Export-VM -Name rocky-formation -Path D:\Export
```

Sur chaque PC de formation (Hyper-V activé), copier le dossier exporté, puis importer une copie avec un nouvel identifiant :

```powershell
$vmcx = Get-ChildItem 'D:\Export\rocky-formation\Virtual Machines\*.vmcx' | Select-Object -First 1
Import-VM -Path $vmcx.FullName -Copy -GenerateNewId -VirtualMachinePath C:\Hyper-V -VhdDestinationPath C:\Hyper-V\rocky-formation
Start-VM -Name rocky-formation
.\Connecter-VM.ps1
```

## Dépannage

| Symptôme | Cause probable | Solution |
| --- | --- | --- |
| L'installateur affiche ses écrans et attend une réponse | Le kickstart du disque OEMDRV n'a pas été trouvé | Au menu de démarrage, appuyer sur `e` et ajouter `inst.ks=hd:LABEL=OEMDRV:/ks.cfg` à la ligne `linux`, puis Ctrl+X |
| « Fatal glibc error: CPU does not support x86-64-v3 » ou panique du noyau au démarrage | Le CPU virtuel n'expose pas x86-64-v3 | VM éteinte : `Set-VMProcessor -VMName rocky-formation -CompatibilityForMigrationEnabled $false` |
| La VM ne démarre pas (« Secure Boot violation ») | Mauvais modèle Secure Boot | `Set-VMFirmware -VMName rocky-formation -SecureBootTemplate MicrosoftUEFICertificateAuthority` |
| Le raccourci RDP ne répond pas | Premier démarrage pas terminé, ou activation RDP en échec | Console de la VM : `sudo tail -50 /var/log/formation-firstboot.log`, puis `sudo /opt/formation/activer-rdp.sh` et `sudo grdctl --system status` |
| Écran noir après la connexion GNOME en RDP | Session `formation` déjà ouverte en console | Fermer la session de la console Hyper-V, puis se reconnecter en RDP |
| L'adresse IP a changé | Redémarrage de Windows (Default Switch) | `.\Connecter-VM.ps1` |
| `docker: permission denied` | Groupe `docker` pas encore pris en compte | Fermer la session et se reconnecter |

## Choix techniques

- **Hyper-V plutôt que VirtualBox** : sur un Windows 11 où Hyper-V ou l'isolation du noyau sont actifs,
  VirtualBox masque souvent les instructions x86-64-v3, et Rocky Linux 10 ne démarre pas.
- **RDP de GNOME plutôt que la session avancée de Hyper-V** : la session avancée repose sur xrdp et X11,
  absents de Rocky Linux 10. Le Bureau à distance de GNOME, en mode « connexion à distance », donne le même
  confort : fenêtre redimensionnable et presse-papiers partagé.
- **Mémoire fixe, sans mémoire dynamique** : comportement prévisible pour MongoDB et la JVM Hazelcast.
- **Sécurité** : le mot de passe par défaut est connu de tous, et le certificat RDP est autosigné
  (`authentication level:i:0` dans le raccourci). C'est acceptable sur le commutateur NAT « Default Switch »,
  où la VM n'est joignable que depuis son PC hôte. Changer le mot de passe si la VM sort de ce cadre.
