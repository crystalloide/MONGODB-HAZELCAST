#version=RHEL10
# =============================================================================
#  Kickstart - VM de formation MongoDB / Hazelcast
#  Rocky Linux 10.3, environnement "Server with GUI", VM Hyper-V génération 2
#
#  Les valeurs @@HOSTNAME@@, @@USER@@ et @@PASSWORD@@ sont remplacées par
#  Creer-VM-Formation.ps1 avant la copie sur le disque OEMDRV.
#  Anaconda charge automatiquement le fichier ks.cfg d'un volume nommé OEMDRV.
# =============================================================================

# --- Installation ------------------------------------------------------------
text
cdrom
eula --agreed
firstboot --disable

# --- Langue, clavier, fuseau horaire -----------------------------------------
lang fr_FR.UTF-8
keyboard --xlayouts='fr'
timezone Europe/Paris --utc

# --- Réseau : DHCP sur le commutateur Hyper-V ---------------------------------
network --bootproto=dhcp --device=link --onboot=on --activate --hostname=@@HOSTNAME@@

# --- Comptes : root verrouillé, stagiaire administrateur par sudo ------------
rootpw --lock
user --name=@@USER@@ --groups=wheel --password=@@PASSWORD@@ --plaintext --gecos="Stagiaire formation"

# --- Sécurité, comme sur les serveurs RHEL 10 du client ----------------------
selinux --enforcing
firewall --enabled --service=ssh
services --enabled=sshd,chronyd

# --- Disque système : écrit par la section %pre ------------------------------
%include /tmp/partitionnement.ks
bootloader --timeout=3

# --- Fin d'installation : la VM s'éteint, le script PowerShell retire --------
# --- le DVD et le disque OEMDRV puis la redémarre ------------------------------
poweroff

# =============================================================================
%pre --interpreter=/bin/bash --log=/tmp/ks-pre.log
# Le disque système est le plus grand disque de la VM :
# le disque OEMDRV ne fait que 128 Mo, le DVD n'est pas un disque.
DISQUE=$(lsblk -dnbo NAME,SIZE,TYPE | awk '$3=="disk" && $1 !~ /^(zram|loop)/ {print $2, $1}' | sort -n | tail -1 | awk '{print $2}')
echo "Disque système retenu : ${DISQUE}"
cat > /tmp/partitionnement.ks <<EOF
ignoredisk --only-use=${DISQUE}
zerombr
clearpart --all --initlabel --drives=${DISQUE}
autopart --type=lvm --nohome
EOF
%end

# =============================================================================
%packages
@^graphical-server-environment
gnome-remote-desktop
hyperv-daemons
policycoreutils-python-utils
setroubleshoot-server
openssl
git
vim-enhanced
bash-completion
jq
tmux
wget
nmap-ncat
bind-utils
%end

# =============================================================================
%post --interpreter=/bin/bash --log=/root/ks-post.log
set -x
USER_FORMATION=@@USER@@

install -d -m 0755 /opt/formation /var/lib/formation

# -----------------------------------------------------------------------------
# Script d'activation du Bureau à distance (RDP) de GNOME, mode « connexion à
# distance » : Windows se connecte par RDP, l'écran de connexion GNOME s'affiche,
# le presse-papiers est partagé dans les deux sens.
# Rejouable à la main : sudo /opt/formation/activer-rdp.sh
# -----------------------------------------------------------------------------
cat > /opt/formation/activer-rdp.sh <<'ACTIVER_RDP'
#!/bin/bash
# Active le Bureau à distance (RDP) de GNOME en mode « connexion à distance ».
# Usage : sudo /opt/formation/activer-rdp.sh [utilisateur_rdp] [mot_de_passe_rdp]
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Ce script doit être lancé avec sudo." >&2
  exit 1
fi

RDP_USER="${1:-@@USER@@}"
RDP_PASS="${2:-@@PASSWORD@@}"

GRD_HOME=$(getent passwd gnome-remote-desktop | cut -d: -f6)
CERT_DIR="${GRD_HOME}/.local/share/gnome-remote-desktop"

# Certificat TLS autosigné du service RDP (généré une seule fois)
install -d -o gnome-remote-desktop -g gnome-remote-desktop -m 0700 \
  "${GRD_HOME}/.local" "${GRD_HOME}/.local/share" "${CERT_DIR}"
if [ ! -s "${CERT_DIR}/rdp-tls.crt" ]; then
  runuser -u gnome-remote-desktop -- openssl req -x509 -newkey rsa:4096 -sha256 \
    -days 3650 -nodes -subj "/CN=$(hostname -s)" \
    -keyout "${CERT_DIR}/rdp-tls.key" -out "${CERT_DIR}/rdp-tls.crt"
fi

# Configuration du service système gnome-remote-desktop
grdctl --system rdp set-tls-key  "${CERT_DIR}/rdp-tls.key"
grdctl --system rdp set-tls-cert "${CERT_DIR}/rdp-tls.crt"
grdctl --system rdp set-credentials "${RDP_USER}" "${RDP_PASS}"
grdctl --system rdp enable

systemctl set-default graphical.target
systemctl enable --now gdm
systemctl enable gnome-remote-desktop.service
systemctl restart gnome-remote-desktop.service

# Port RDP ouvert dans firewalld (la VM n'est joignable que depuis le poste Windows)
firewall-cmd --permanent --add-port=3389/tcp
firewall-cmd --reload

grdctl --system status
echo "Bureau à distance actif : connectez-vous depuis Windows avec la Connexion Bureau à distance."
ACTIVER_RDP

# -----------------------------------------------------------------------------
# Script de premier démarrage, en deux phases :
#   phase 1 : mises à jour, Docker Engine, VS Code, puis redémarrage si besoin ;
#   phase 2 : activation du Bureau à distance.
# Journal : /var/log/formation-firstboot.log
# -----------------------------------------------------------------------------
cat > /opt/formation/firstboot.sh <<'FIRSTBOOT'
#!/bin/bash
set -uo pipefail
exec >>/var/log/formation-firstboot.log 2>&1

USER_FORMATION=@@USER@@
ETAT=/var/lib/formation
etape() { echo; echo "--- $(date '+%F %T') $*"; }

etape "Début du premier démarrage"

if [ ! -f "${ETAT}/phase1.done" ]; then
  etape "Attente du réseau"
  for _ in $(seq 1 60); do
    curl -fsS -o /dev/null --max-time 5 https://download.docker.com && break
    sleep 5
  done

  etape "Mise à jour du système"
  dnf -y upgrade --refresh || echo "AVERTISSEMENT : mise à jour incomplète"

  etape "Docker Engine et plugin Compose (dépôt officiel Docker)"
  if ! command -v docker >/dev/null 2>&1; then
    curl -fsSL https://download.docker.com/linux/rhel/docker-ce.repo -o /etc/yum.repos.d/docker-ce.repo
    dnf -y install --allowerasing docker-ce docker-ce-cli containerd.io \
      docker-buildx-plugin docker-compose-plugin || echo "ERREUR : Docker non installé"
  fi
  systemctl enable --now docker || true
  usermod -aG docker "${USER_FORMATION}"

  etape "Visual Studio Code (dépôt Microsoft)"
  if ! rpm -q code >/dev/null 2>&1; then
    rpm --import https://packages.microsoft.com/keys/microsoft.asc
    cat > /etc/yum.repos.d/vscode.repo <<'VSCODE'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
VSCODE
    dnf -y install code || echo "AVERTISSEMENT : VS Code non installé"
  fi

  etape "Image de base des handlabs"
  docker pull rockylinux/rockylinux:10.3 || echo "AVERTISSEMENT : image non téléchargée"

  etape "Dossier de travail des handlabs"
  install -d -o "${USER_FORMATION}" -g "${USER_FORMATION}" "/home/${USER_FORMATION}/formation"

  touch "${ETAT}/phase1.done"

  if ! dnf needs-restarting -r >/dev/null 2>&1; then
    etape "Redémarrage nécessaire après la mise à jour"
    systemctl reboot
    exit 0
  fi
fi

etape "Activation du Bureau à distance (RDP)"
if /opt/formation/activer-rdp.sh; then
  touch "${ETAT}/firstboot.done"
  etape "Premier démarrage terminé"
else
  echo "ERREUR : activation RDP en échec. Relancer à la main : sudo /opt/formation/activer-rdp.sh"
fi
FIRSTBOOT

chmod 0750 /opt/formation/activer-rdp.sh /opt/formation/firstboot.sh

cat > /etc/systemd/system/formation-firstboot.service <<'UNIT'
[Unit]
Description=Préparation de la VM de formation (premier démarrage)
Wants=network-online.target
After=network-online.target
ConditionPathExists=!/var/lib/formation/firstboot.done

[Service]
Type=oneshot
ExecStart=/opt/formation/firstboot.sh
TimeoutStartSec=0
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable formation-firstboot.service

# -----------------------------------------------------------------------------
# Bureau GNOME : pas d'assistant de premier lancement, pas de verrouillage
# d'écran ni de mise en veille pendant les TP.
# -----------------------------------------------------------------------------
install -d -o "${USER_FORMATION}" -g "${USER_FORMATION}" "/home/${USER_FORMATION}/.config"
echo "yes" > "/home/${USER_FORMATION}/.config/gnome-initial-setup-done"
chown "${USER_FORMATION}:${USER_FORMATION}" "/home/${USER_FORMATION}/.config/gnome-initial-setup-done"

install -d /etc/dconf/db/local.d /etc/dconf/profile
if [ ! -f /etc/dconf/profile/user ]; then
  printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
fi
cat > /etc/dconf/db/local.d/00-formation <<'DCONF'
[org/gnome/desktop/session]
idle-delay=uint32 0

[org/gnome/desktop/screensaver]
lock-enabled=false

[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-type='nothing'
DCONF
dconf update || true

systemctl set-default graphical.target
%end
