#!/bin/bash
# TP 0 : vérifie que la VM est prête pour les handlabs.
# Usage : bin/verifier-vm.sh
set -uo pipefail

OK=0; KO=0; AV=0
ok()  { printf '  \e[32m[ OK ]\e[0m %s\n' "$*"; OK=$((OK+1)); }
ko()  { printf '  \e[31m[ KO ]\e[0m %s\n' "$*"; KO=$((KO+1)); }
av()  { printf '  \e[33m[ !! ]\e[0m %s\n' "$*"; AV=$((AV+1)); }
titre() { printf '\n\e[1m%s\e[0m\n' "$*"; }

titre "Système"
. /etc/os-release 2>/dev/null
if [ "${ID:-}" = rocky ] && [ "${VERSION_ID:-}" = "10.3" ]; then ok "Rocky Linux ${VERSION_ID}"
elif [ "${ID:-}" = rocky ]; then av "Rocky Linux ${VERSION_ID:-?} (la formation est prévue en 10.3)"
else ko "Système ${PRETTY_NAME:-inconnu} (Rocky Linux 10.3 attendu)"; fi
ok "Noyau $(uname -r)"

if grep -q 'x86-64-v3 (supported, searched)' <<< "$(/lib64/ld-linux-x86-64.so.2 --help 2>/dev/null)"; then
    ok "Processeur x86-64-v3 (exigé par Rocky Linux 10)"
else
    ko "x86-64-v3 non détecté : désactiver la compatibilité processeur de la VM Hyper-V"
fi
AVX2=$(grep -c avx2 /proc/cpuinfo || true)
[ "$AVX2" -gt 0 ] && ok "AVX2 présent sur $AVX2 vCPU" || ko "AVX2 absent (MongoDB 8 exige AVX)"
NCPU=$(nproc)
[ "$NCPU" -ge 4 ] && ok "$NCPU vCPU" || av "$NCPU vCPU (4 recommandés)"

MEM_GO=$(awk '/MemTotal/ {printf "%d", $2/1024/1024 + 0.5}' /proc/meminfo)
if [ "$MEM_GO" -ge 11 ]; then ok "${MEM_GO} Go de RAM"
elif [ "$MEM_GO" -ge 8 ]; then av "${MEM_GO} Go de RAM (12 Go recommandés)"
else ko "${MEM_GO} Go de RAM (12 Go recommandés, 8 Go minimum)"; fi

DISPO_GO=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
DOCKER_DIR=/var/lib/docker; [ -d "$DOCKER_DIR" ] || DOCKER_DIR=/var
DISPO_DOCKER=$(df -BG --output=avail "$DOCKER_DIR" 2>/dev/null | tail -1 | tr -dc '0-9')
if [ "${DISPO_DOCKER:-0}" -ge 20 ]; then ok "${DISPO_DOCKER} Go libres pour Docker, ${DISPO_GO} Go dans le dossier personnel"
else av "${DISPO_DOCKER:-?} Go libres pour Docker (20 Go recommandés)"; fi

titre "Sécurité"
SE=$(getenforce 2>/dev/null || echo absent)
[ "$SE" = Enforcing ] && ok "SELinux : Enforcing" || ko "SELinux : $SE (Enforcing attendu, comme en production)"
if systemctl is-active -q firewalld; then ok "firewalld actif (zone $(firewall-cmd --get-default-zone 2>/dev/null))"
else ko "firewalld inactif"; fi

titre "Docker"
if command -v docker >/dev/null; then
    ok "$(docker --version)"
    if docker info >/dev/null 2>&1; then ok "Démon Docker joignable par $(id -un)"
    elif grep -qw docker <<< "$(id -nG)"; then ko "Démon Docker injoignable (systemctl status docker)"
    else ko "$(id -un) n'est pas dans le groupe docker : sudo usermod -aG docker $(id -un), puis se reconnecter"; fi
    if docker compose version >/dev/null 2>&1; then ok "$(docker compose version)"; else ko "Plugin docker compose absent"; fi
else
    ko "Docker absent (dépôt Docker CE pour RHEL)"
fi

titre "Ports libres (natif et stacks)"
for p in 27017 27018 27019 5701 5702 5703 8080; do
    if [ -n "$(ss -Hltn "sport = :$p" 2>/dev/null)" ]; then
        av "Port $p déjà utilisé : $(ss -Hltnp "sport = :$p" 2>/dev/null | awk '{print $NF}' | head -1)"
    else
        ok "Port $p libre"
    fi
done

titre "Noyau et mémoire (production MongoDB / Hazelcast)"
THP=$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null)
ok "THP : $THP (MongoDB 8 recommande always ; Hazelcast recommande never)"
ok "vm.swappiness = $(sysctl -n vm.swappiness) ; swap : $(free -h | awk '/Swap/ {print $2}')"
ok "Fichiers ouverts (ulimit -n) : $(ulimit -n)"

titre "Réseau"
IP=$(hostname -I | awk '{print $1}')
ok "Nom : $(hostname) ; IP : ${IP:-aucune}"
if curl -fsS -o /dev/null --max-time 10 https://repo.mongodb.org/; then ok "Accès à repo.mongodb.org"; else ko "repo.mongodb.org injoignable"; fi
if curl -fsS -o /dev/null --max-time 10 https://github.com/; then ok "Accès à github.com"; else ko "github.com injoignable"; fi
if curl -sS -o /dev/null --max-time 10 https://repository.hazelcast.com/; then ok "Accès à repository.hazelcast.com"; else av "repository.hazelcast.com injoignable"; fi

titre "Images et secrets de la formation"
RACINE="$(cd "$(dirname "$0")/.." && pwd)"
CIBLE=$(cat "$RACINE/mongo-rs/version-cible" 2>/dev/null || echo "8.3.x")
if docker info >/dev/null 2>&1; then
    for i in formation/rocky-base:10.3 formation/mongodb:8.3.13 "formation/mongodb:$CIBLE" \
             formation/hazelcast:5.6.0 formation/mancenter:5.12.1 formation/toolbox:latest; do
        if docker image inspect "$i" >/dev/null 2>&1; then ok "$i"; else av "$i absente : bin/construire-images.sh"; fi
    done
fi
if [ -f "$RACINE/secrets/keyfile" ]; then ok "keyFile généré"; else av "keyFile absent : bin/generer-keyfile.sh"; fi
if [ -f "$RACINE/secrets/tls/ca.pem" ]; then ok "CA générée"; else av "Certificats absents : bin/generer-certificats.sh"; fi

printf '\n\e[1mBilan : %d OK, %d avertissements, %d erreurs\e[0m\n' "$OK" "$AV" "$KO"
[ "$KO" -eq 0 ]
