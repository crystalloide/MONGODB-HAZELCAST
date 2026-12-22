#!/bin/bash
# Génère une CA de formation et les certificats TLS dans secrets/tls/.
# Usage : bin/generer-certificats.sh [nom ...]
#   sans argument : vm (instance native), mongo1 à mongo4 et client
#   vm            : certificat de l'instance native (nom et IP de la VM)
#   mongoN        : certificat d'un membre du Replica Set
#   client        : certificat client (authentification par certificat, en option)
# Variable SAN : remplace la liste des noms alternatifs (utilisée par le catalogue de pannes).
# Chaque fichier <nom>.pem contient le certificat suivi de sa clé privée
# (format attendu par net.tls.certificateKeyFile).
set -euo pipefail
cd "$(dirname "$0")/.."
D=secrets/tls
mkdir -p "$D" && chmod 700 secrets "$D"
umask 077

COURT=$(hostname -s)
LONG=$(hostname -f 2>/dev/null || hostname)
IPS=$(hostname -I 2>/dev/null || true)

if [ ! -f "$D/ca.pem" ]; then
    openssl req -x509 -new -nodes -newkey rsa:3072 -sha256 -days 825 \
        -subj "/O=Formation MongoDB Hazelcast/CN=CA de formation" \
        -addext "basicConstraints=critical,CA:TRUE" \
        -addext "keyUsage=critical,keyCertSign,cRLSign" \
        -keyout "$D/ca.key" -out "$D/ca.pem" 2>/dev/null
    echo "CA créée : $D/ca.pem"
fi

san_pour() {   # liste des SAN d'un nom
    local nom=$1 s
    if [ "$nom" = vm ]; then
        s="DNS:${COURT},DNS:${COURT}.mshome.net,DNS:localhost,IP:127.0.0.1"
        [ "$LONG" != "$COURT" ] && s="$s,DNS:${LONG}"
    else
        s="DNS:${nom},DNS:localhost,IP:127.0.0.1,DNS:${COURT},DNS:${COURT}.mshome.net"
    fi
    for ip in $IPS; do
        case $ip in *:*) ;; *) s="$s,IP:$ip" ;; esac
    done
    echo "$s"
}

certificat() {   # certificat <nom>
    local nom=$1 cn=$1 san
    san=${SAN:-$(san_pour "$1")}
    [ "$nom" = vm ] && cn=$COURT
    local csr="$D/${nom}.csr"
    openssl req -new -nodes -newkey rsa:2048 -sha256 \
        -subj "/O=Formation MongoDB Hazelcast/OU=${nom}/CN=${cn}" \
        -keyout "$D/$nom.key" -out "$csr" 2>/dev/null
    openssl x509 -req -in "$csr" -CA "$D/ca.pem" -CAkey "$D/ca.key" -CAcreateserial \
        -days 397 -sha256 -out "$D/$nom.crt" \
        -extfile <(printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth,clientAuth\nkeyUsage=critical,digitalSignature,keyEncipherment\n' "$san") 2>/dev/null
    cat "$D/$nom.crt" "$D/$nom.key" > "$D/$nom.pem"
    rm -f -- "${csr:?}"
    chmod 600 "$D"/*
    echo "  $D/$nom.pem  CN=${cn}  SAN=${san}"
}

noms=("$@")
[ ${#noms[@]} -eq 0 ] && noms=(vm mongo1 mongo2 mongo3 mongo4 client)
for n in "${noms[@]}"; do certificat "$n"; done
# La CA doit rester lisible par l'utilisateur (Compass, mongosh), pas sa clé
chmod 644 "$D/ca.pem"
