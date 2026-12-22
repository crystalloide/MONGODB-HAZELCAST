#!/bin/bash
# Point d'entrée du conteneur mongod (pas de systemd dans les conteneurs).
# 1. Copie les fichiers sensibles montés en lecture seule dans /secrets vers
#    /run/mongo-secrets, avec le propriétaire mongod et les droits 400 :
#    mongod refuse un keyFile lisible par d'autres utilisateurs.
# 2. Lance mongod au premier plan sous l'utilisateur mongod.
set -euo pipefail

SRC=/secrets
DST=/run/mongo-secrets
KEYFILE_MODE="${KEYFILE_MODE:-0400}"   # modifié uniquement par le catalogue de pannes

mkdir -p "$DST"
for f in keyfile server.pem ca.pem; do
    if [ -f "$SRC/$f" ]; then
        mode=0400
        [ "$f" = keyfile ] && mode="$KEYFILE_MODE"
        install -m "$mode" -o mongod -g mongod "$SRC/$f" "$DST/$f"
    fi
done
chown mongod:mongod /var/lib/mongo

echo "demarrer-mongod : $(mongod --version | head -1), configuration ${MONGOD_CONF:-/etc/mongod.conf}"
exec runuser -u mongod -- mongod -f "${MONGOD_CONF:-/etc/mongod.conf}" "$@"
