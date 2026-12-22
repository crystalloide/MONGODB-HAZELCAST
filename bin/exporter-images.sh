#!/bin/bash
# Exporte les images construites dans une archive (secours si Internet manque le jour J),
# ou les recharge.
#   bin/exporter-images.sh exporter [fichier.tar]
#   bin/exporter-images.sh charger  [fichier.tar]
set -euo pipefail
cd "$(dirname "$0")/.."
FICHIER="${2:-images-formation.tar}"
case "${1:-}" in
    exporter)
        mapfile -t imgs < <(docker image ls --filter 'reference=formation/*' --format '{{.Repository}}:{{.Tag}}')
        docker save -o "$FICHIER" "${imgs[@]}"
        ls -lh "$FICHIER" ;;
    charger)
        docker load -i "$FICHIER" ;;
    *) echo "Usage : $0 exporter|charger [fichier.tar]" >&2; exit 1 ;;
esac
