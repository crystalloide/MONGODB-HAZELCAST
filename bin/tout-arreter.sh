#!/bin/bash
# Arrête les stacks de la formation et les services natifs (libère les ports).
# Usage : bin/tout-arreter.sh [--volumes]   (--volumes supprime aussi les données)
cd "$(dirname "$0")/.." || exit 1
OPT=(); [ "${1:-}" = --volumes ] && OPT=(--volumes)
docker compose -f hz-cluster/compose-durci.yaml --profile intrus down "${OPT[@]}" --remove-orphans 2>/dev/null
docker compose -f hz-cluster/compose.yaml --profile intrus down "${OPT[@]}" --remove-orphans 2>/dev/null
docker compose -f mongo-rs/compose.yaml --profile extra --profile appli down "${OPT[@]}" --remove-orphans 2>/dev/null
for s in mongod hazelcast; do
    if systemctl is-active -q "$s" 2>/dev/null; then
        echo "Arrêt du service natif $s"; sudo systemctl stop "$s"
    fi
done
docker ps --format 'table {{.Names}}\t{{.Status}}'
