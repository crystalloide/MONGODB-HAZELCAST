#!/bin/bash
# Construit les 5 images de la formation, dans l'ordre des dépendances.
# Usage : bin/construire-images.sh [rocky-base|mongodb|hazelcast|mancenter|toolbox ...]
# Variables : MONGO_BASE (8.3.13), MONGO_CIBLE (dernier patch 8.3 publié pour RHEL 10),
#             HZ_VERSION, MC_VERSION, CLC_VERSION, ROCKY_TAG
# La version cible de la montée de patch (TP 8) est écrite dans mongo-rs/version-cible.
set -euo pipefail
cd "$(dirname "$0")/.."

MONGO_BASE="${MONGO_BASE:-8.3.13}"
MONGO_CIBLE="${MONGO_CIBLE:-}"
HZ_VERSION="${HZ_VERSION:-5.6.0}"
MC_VERSION="${MC_VERSION:-5.12.1}"
CLC_VERSION="${CLC_VERSION:-5.7.0}"
ROCKY_TAG="${ROCKY_TAG:-10.3}"

cibles=("$@")
[ ${#cibles[@]} -eq 0 ] && cibles=(rocky-base mongodb hazelcast mancenter toolbox)

construire() {   # construire <image:tag> <dossier> [--build-arg ...]
    local tag=$1 dossier=$2; shift 2
    echo; echo "=== $tag"
    local debut=$SECONDS
    docker build -f "images/$dossier/Dockerfile" -t "$tag" "$@" .
    echo "=== $tag construite en $((SECONDS - debut)) s"
}

# Versions de mongodb-org-server réellement publiées dans le dépôt RHEL 10
# (les notes de version annoncent parfois un patch avant la publication des RPM).
versions_mongodb() {
    docker run --rm -i formation/rocky-base:10.3 bash -c \
        'cat > /etc/yum.repos.d/mongodb-org-8.3.repo &&
         dnf -q --disablerepo="*" --enablerepo=mongodb-org-8.3 list --showduplicates mongodb-org-server 2>/dev/null' \
        < natif/mongodb-org-8.3.repo \
      | awk '/^mongodb-org-server/ {sub(/-.*/, "", $2); print $2}' | sort -uV
}

choisir_versions_mongodb() {
    local dispo; dispo=$(versions_mongodb)
    if [ -z "$dispo" ]; then
        echo "Impossible de lire le dépôt MongoDB 8.3 : on tente $MONGO_BASE et ${MONGO_CIBLE:-8.3.19}" >&2
        MONGO_CIBLE=${MONGO_CIBLE:-8.3.19}; return
    fi
    echo "Versions 8.3 publiées pour RHEL 10 : $(echo $dispo)"
    if ! grep -qx "$MONGO_BASE" <<< "$dispo"; then
        echo "ERREUR : mongodb-org-server-$MONGO_BASE absent du dépôt" >&2; exit 1
    fi
    local derniere; derniere=$(tail -1 <<< "$dispo")
    if [ -n "$MONGO_CIBLE" ] && ! grep -qx "$MONGO_CIBLE" <<< "$dispo"; then
        echo "Attention : $MONGO_CIBLE pas encore publiée pour RHEL 10, repli sur $derniere" >&2
        MONGO_CIBLE=$derniere
    fi
    MONGO_CIBLE=${MONGO_CIBLE:-$derniere}
    if [ "$MONGO_CIBLE" = "$MONGO_BASE" ]; then
        echo "Attention : aucun patch plus récent que $MONGO_BASE ; le TP 8 n'aura pas de montée de patch" >&2
    fi
}

for c in "${cibles[@]}"; do
    case $c in
        rocky-base)
            if ! docker pull "docker.io/rockylinux/rockylinux:${ROCKY_TAG}"; then
                echo "Étiquette rockylinux/rockylinux:${ROCKY_TAG} introuvable, repli sur 10" >&2
                ROCKY_TAG=10
            fi
            construire formation/rocky-base:10.3 rocky-base --build-arg "ROCKY_TAG=${ROCKY_TAG}" ;;
        mongodb)
            choisir_versions_mongodb
            for v in $(printf '%s\n' "$MONGO_BASE" "$MONGO_CIBLE" | sort -uV); do
                construire "formation/mongodb:$v" mongodb --build-arg "MONGO_VERSION=$v"
            done
            echo "$MONGO_CIBLE" > mongo-rs/version-cible
            echo "Version cible de la montée de patch (TP 8) : $MONGO_CIBLE (mongo-rs/version-cible)" ;;
        hazelcast)
            construire "formation/hazelcast:${HZ_VERSION}" hazelcast --build-arg "HZ_VERSION=${HZ_VERSION}" ;;
        mancenter)
            construire "formation/mancenter:${MC_VERSION}" mancenter --build-arg "MC_VERSION=${MC_VERSION}" ;;
        toolbox)
            construire formation/toolbox:latest toolbox \
                --build-arg "HZ_VERSION=${HZ_VERSION}" --build-arg "CLC_VERSION=${CLC_VERSION}" ;;
        *) echo "Image inconnue : $c" >&2; exit 1 ;;
    esac
done

echo
docker image ls --filter 'reference=formation/*' --format 'table {{.Repository}}:{{.Tag}}\t{{.Size}}'
