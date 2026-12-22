#!/bin/bash
# TP 19 : récupère le connecteur MongoDB de Hazelcast et crée le truststore Java.
#  - synthese/user-lib/hazelcast-jet-mongodb-5.6.0.jar : connecteur avec le pilote MongoDB intégré,
#    extrait de la distribution complète de Hazelcast (lib/) ;
#  - secrets/truststore.p12 : CA de la formation (le pilote Java ignore tlsCAFile).
set -euo pipefail
cd "$(dirname "$0")/.."
HZ_VERSION="${HZ_VERSION:-5.6.0}"
JAR="hazelcast-jet-mongodb-${HZ_VERSION}.jar"
mkdir -p synthese/user-lib

if [ ! -f "synthese/user-lib/$JAR" ]; then
    echo "Extraction de $JAR depuis la distribution complète (téléchargement d'environ 800 Mo)..."
    curl -fsSL "https://github.com/hazelcast/hazelcast/releases/download/v${HZ_VERSION}/hazelcast-${HZ_VERSION}.tar.gz" \
        | tar xz -C synthese/user-lib --strip-components=2 "hazelcast-${HZ_VERSION}/lib/${JAR}"
fi
ls -l "synthese/user-lib/$JAR"

if [ ! -f secrets/tls/ca.pem ]; then echo "CA absente : bin/generer-certificats.sh" >&2; exit 1; fi
# keytool est fourni par la toolbox (OpenJDK 21)
rm -f secrets/truststore.p12
docker run --rm -v "$PWD/secrets:/secrets:z" --entrypoint keytool formation/toolbox:latest \
    -importcert -noprompt -alias ca-formation -file /secrets/tls/ca.pem \
    -keystore /secrets/truststore.p12 -storetype PKCS12 -storepass formation
chmod 644 secrets/truststore.p12
echo "secrets/truststore.p12 créé"
