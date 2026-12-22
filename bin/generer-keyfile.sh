#!/bin/bash
# Génère le keyFile partagé par les membres du Replica Set (authentification interne).
# Usage : bin/generer-keyfile.sh [--force]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p secrets && chmod 700 secrets
if [ -f secrets/keyfile ] && [ "${1:-}" != --force ]; then
    echo "secrets/keyfile existe déjà (--force pour le remplacer)"; exit 0
fi
umask 077
openssl rand -base64 756 > secrets/keyfile
chmod 600 secrets/keyfile
echo "secrets/keyfile créé ($(wc -c < secrets/keyfile) octets, droits $(stat -c %a secrets/keyfile))"
