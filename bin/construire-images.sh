#!/bin/bash
# Construit les 5 images de la formation, dans l'ordre des dépendances.
# Usage : bin/construire-images.sh [rocky-base|mongodb|hazelcast|mancenter|toolbox ...]
# Variables : MONGO_VERSIONS (défaut « 8.3.13 8.3.19 »), HZ_VERSION, MC_VERSION, CLC_VERSION, ROCKY_TAG
set -euo pipefail
cd "$(dirname "$0")/.."

MONGO_VERSIONS="${MONGO_VERSIONS:-8.3.13 8.3.19}"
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

for c in "${cibles[@]}"; do
    case $c in
        rocky-base)
            if ! docker pull "docker.io/rockylinux/rockylinux:${ROCKY_TAG}"; then
                echo "Étiquette rockylinux/rockylinux:${ROCKY_TAG} introuvable, repli sur 10" >&2
                ROCKY_TAG=10
            fi
            construire formation/rocky-base:10.3 rocky-base --build-arg "ROCKY_TAG=${ROCKY_TAG}" ;;
        mongodb)
            for v in $MONGO_VERSIONS; do
                construire "formation/mongodb:$v" mongodb --build-arg "MONGO_VERSION=$v"
            done ;;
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
