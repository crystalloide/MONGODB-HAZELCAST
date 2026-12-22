#!/bin/bash
# Catalogue de pannes des TP 11 (MongoDB) et 18 (Hazelcast).
#
#   pannes/pannes.sh liste                 liste des pannes
#   pannes/pannes.sh injecter <id>         injecte une panne (ex. m3, h2)
#   pannes/pannes.sh mystere mongo|hz      injecte une panne tirée au hasard, sans la nommer
#   pannes/pannes.sh etat                  panne en cours (sans la révéler si elle est mystère)
#   pannes/pannes.sh solution              révèle la panne en cours et son diagnostic
#   pannes/pannes.sh reparer               annule la panne en cours
#
# Chaque panne se répare sans reconstruire la stack. Le refus SELinux est traité au TP 2.
set -uo pipefail

R="$(cd "$(dirname "$0")/.." && pwd)"
E="$R/pannes/etat"
O="$R/pannes/overrides"
mkdir -p "$E"
DC_M=(docker compose -f "$R/mongo-rs/compose.yaml")
DC_H=(docker compose -f "$R/hz-cluster/compose.yaml")
MONGORS=(docker exec -i toolbox-mongo mongors)
SILENCE=0

dire() { [ "$SILENCE" -eq 1 ] || echo "$@"; }
executer() { if [ "$SILENCE" -eq 1 ]; then "$@" >/dev/null 2>&1; else "$@"; fi; }

# ---------------------------------------------------------------------------
# Catalogue : id|stack|titre|symptôme|diagnostic|correctif
# ---------------------------------------------------------------------------
CATALOGUE=(
"m1|mongo|Membre isolé du réseau|mongo3 injoignable (health 0) dans rs.status(), les autres membres continuent|rs.status(), journaux de mongo1 (« Heartbeat failed », HostUnreachable), nc -zv mongo3 27017 depuis la toolbox, docker inspect mongo3|Rattacher mongo3 au réseau : docker network connect mongo-reseau mongo3"
"m2|mongo|Perte de majorité|Plus de primaire : le primaire repasse SECONDARY, les écritures échouent (NotWritablePrimary)|rs.status() sur le membre restant : 1 membre joignable sur 3, majorité = 2|Redémarrer au moins un membre : docker compose start mongo2 mongo3"
"m3|mongo|Certificat sans le bon SAN|mongo2 apparaît injoignable pour les autres membres ; les clients ne peuvent pas s'y connecter|Journaux de mongo1 (« hostname mismatch », SSLHandshakeFailed), openssl x509 -noout -ext subjectAltName sur le certificat de mongo2|Régénérer le certificat avec mongo2 dans le SAN et recréer le conteneur"
"m4|mongo|keyFile différent sur un membre|mongo3 démarre mais n'est pas reconnu : authentification interne refusée|Journaux de mongo3 et de mongo1 (« Authentication failed », __system), comparaison des empreintes du keyFile (sha256sum)|Remonter le même keyFile sur tous les membres et recréer mongo3"
"m5|mongo|mongod.conf invalide|mongo2 s'arrête aussitôt (code de sortie 2), absent du Replica Set|docker compose ps -a, docker compose logs mongo2 (erreur d'analyse YAML, ligne et colonne)|Corriger le fichier (tabulation interdite en YAML) et recréer mongo2"
"m6|mongo|Versions mélangées|Aucune erreur visible : un membre n'a pas la même version que les autres (montée de patch interrompue)|db.version() et buildInfo sur chaque membre, docker compose ps (image)|Terminer la montée de patch (ou revenir à la version de départ) de façon homogène, secondaires d'abord"
"m7|mongo|Disque plein|mongo3 s'arrête brutalement pendant les écritures répliquées|docker compose logs mongo3 (« No space left on device », WiredTiger), df -h /var/lib/mongo dans le conteneur avant l'arrêt|Libérer ou agrandir l'espace disque, puis redémarrer mongo3 (il rattrape son retard par l'oplog)"
"m8|mongo|authSource manquant dans l'application|L'application échoue en boucle : « Authentication failed »|docker compose logs appli, journaux du primaire (attr.authenticationDatabase = supervision), db.getUser(\"fusion\") dans admin|Ajouter authSource=admin à la chaîne de connexion de l'application"
"m9|mongo|Index supprimé sous charge|Requêtes lentes, CPU des membres en hausse, journaux pleins de « Slow query »|Profiler (system.profile), currentOp, explain(\"executionStats\") : COLLSCAN au lieu d'IXSCAN|Recréer l'index { flux: 1, statut: 1, horodatage: -1 }"
"m10|mongo|keyFile aux droits trop ouverts|mongo2 s'arrête au démarrage|docker compose logs mongo2 (« permissions on ... are too open »), ls -l /run/mongo-secrets dans le conteneur|Remettre les droits 400 (ou 600) sur le keyFile et recréer mongo2"
"h1|hz|Nom de cluster différent|hz3 forme un cluster d'un seul membre ; hz1 et hz2 n'en voient que deux|Journaux de hz3 (Members {size:1}), variable HZ_CLUSTERNAME dans docker inspect hz3, Management Center|Retirer la surcharge du nom de cluster et recréer hz3"
"h2|hz|Membre sur le mauvais réseau|hz2 isolé : cluster de 2 membres d'un côté, hz2 seul de l'autre|Journaux de hz2 (UnknownHost / connexions refusées vers hz1 et hz3), docker inspect hz2 (réseaux), nc -zv hz2 5701 depuis la toolbox|Rattacher hz2 au réseau hz-reseau et le recréer"
"h3|hz|Split-brain|Deux clusters (hz1+hz2 et hz3), puis fusion à la reconnexion|Journaux (« Members {size:2} », « Merging »), Management Center, map commandes protégée côté minoritaire|Rétablir le réseau : docker network connect hz-reseau hz3, puis observer la fusion"
"h4|hz|Tas insuffisant|Pauses GC longues sur hz1, OutOfMemoryError, hz1 quitte le cluster|Journal GC (/journaux/hz1/gc.log : Pause Full), journaux de hz1 (OutOfMemoryError), mémoire dans le Management Center|Tas plus grand (Xmx) ou éviction sur la map ; ici : recréer hz1 avec 512 Mo et vider la map gros"
"h5|hz|Limite mémoire du conteneur trop basse|hz2 disparaît sans erreur Java ; code de sortie 137|docker inspect -f '{{.State.OOMKilled}} {{.State.ExitCode}}' hz2, docker stats, comparaison Xmx (512 Mo) et limite (300 Mo)|Limite ≥ Xmx / 0,75 (ici 700 Mo) ou Xmx réduit ; recréer hz2"
"h6|hz|Client mal configuré|Toutes les commandes clc restent bloquées puis échouent (délai dépassé)|clc config list, cat ~/.hazelcast/configs/default/config.yaml, nom du cluster dans les journaux des membres|Corriger cluster.name dans la configuration CLC « default »"
)

champ() { # champ <id> <n>
    local l
    for l in "${CATALOGUE[@]}"; do
        [ "${l%%|*}" = "$1" ] && { echo "$l" | cut -d'|' -f"$2"; return 0; }
    done
    return 1
}

courante() { cat "$E/courante" 2>/dev/null; }

verifier_stack() { # verifier_stack mongo|hz
    if [ "$1" = mongo ]; then
        [ "$(docker inspect -f '{{.State.Running}}' mongo1 2>/dev/null)" = true ] || { echo "Stack mongo-rs arrêtée (cd mongo-rs && docker compose up -d)" >&2; exit 1; }
    else
        [ "$(docker inspect -f '{{.State.Running}}' hz1 2>/dev/null)" = true ] || { echo "Stack hz-cluster arrêtée (cd hz-cluster && docker compose up -d)" >&2; exit 1; }
    fi
}

# ---------------------------------------------------------------------------
# Injections
# ---------------------------------------------------------------------------
inj_m1() { executer docker network disconnect mongo-reseau mongo3; }
rep_m1() { docker network connect mongo-reseau mongo3; }

inj_m2() { executer "${DC_M[@]}" stop mongo2 mongo3; }
rep_m2() { "${DC_M[@]}" start mongo2 mongo3; }

inj_m3() {
    local d="$R/secrets/tls" f="$E/mongo2-mauvais-san"
    openssl req -new -nodes -newkey rsa:2048 -subj "/O=Formation MongoDB Hazelcast/OU=mongo2/CN=mongo2" \
        -keyout "$f.key" -out "$f.csr" 2>/dev/null
    openssl x509 -req -in "$f.csr" -CA "$d/ca.pem" -CAkey "$d/ca.key" -CAcreateserial -days 30 -sha256 \
        -extfile <(printf 'subjectAltName=DNS:mongo-2,DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth,clientAuth\n') \
        -out "$f.crt" 2>/dev/null
    cat "$f.crt" "$f.key" > "$f.pem"; chmod 600 "$f".*
    executer "${DC_M[@]}" -f "$O/m3-certificat.yaml" up -d mongo2
}
rep_m3() { "${DC_M[@]}" up -d --force-recreate mongo2; }

inj_m4() {
    openssl rand -base64 756 > "$E/keyfile-autre"; chmod 600 "$E/keyfile-autre"
    executer "${DC_M[@]}" -f "$O/m4-keyfile.yaml" up -d mongo3
}
rep_m4() { "${DC_M[@]}" up -d --force-recreate mongo3; }

inj_m5() { executer "${DC_M[@]}" -f "$O/m5-yaml.yaml" up -d mongo2; }
rep_m5() { "${DC_M[@]}" up -d --force-recreate mongo2; }

inj_m6() {   # mongo3 passe dans l'autre version que celle de mongo1
    local cible v
    cible=$(cat "$R/mongo-rs/version-cible" 2>/dev/null \
            || docker image ls formation/mongodb --format '{{.Tag}}' | sort -V | tail -1)
    v=$cible
    [[ "$(docker inspect -f '{{.Config.Image}}' mongo1)" == *:"$cible" ]] && v=8.3.13
    docker image inspect "formation/mongodb:$v" >/dev/null 2>&1 || { echo "Image formation/mongodb:$v absente" >&2; return 1; }
    export MONGO3_VERSION=$v
    executer "${DC_M[@]}" up -d mongo3
    unset MONGO3_VERSION
}
rep_m6() {
    MONGO3_VERSION=$(docker inspect -f '{{.Config.Image}}' mongo1 | cut -d: -f2)
    export MONGO3_VERSION
    "${DC_M[@]}" up -d mongo3
    unset MONGO3_VERSION
}

inj_m7() {
    executer "${DC_M[@]}" -f "$O/m7-disque.yaml" up -d mongo3
    dire "Attente de la synchronisation initiale de mongo3..."
    local etat
    for _ in $(seq 1 60); do
        etat=$("${MONGORS[@]}" --eval 'rs.status().members.find(m => m.name === "mongo3:27017").stateStr' 2>/dev/null)
        [ "$etat" = SECONDARY ] && break
        sleep 3
    done
    local libre
    libre=$(docker exec mongo3 df --output=avail -BM /var/lib/mongo | tail -1 | tr -dc '0-9')
    docker exec mongo3 fallocate -l "$(( libre - 8 ))M" /var/lib/mongo/remplissage.bin
    dire "Écritures sur le primaire..."
    executer "${MONGORS[@]}" --eval '
      const c = db.getSiblingDB("supervision").remplissage;
      const bloc = "x".repeat(16384);
      for (let i = 0; i < 2000; i++) c.insertOne({ i: i, bloc: bloc }, { writeConcern: { w: 1 } });'
}
rep_m7() {
    "${MONGORS[@]}" --eval 'db.getSiblingDB("supervision").remplissage.drop()' >/dev/null 2>&1
    "${DC_M[@]}" up -d --force-recreate mongo3
}

inj_m8() { executer "${DC_M[@]}" -f "$O/m8-authsource.yaml" up -d appli; }
rep_m8() { "${DC_M[@]}" up -d --force-recreate appli; }

inj_m9() {
    "${MONGORS[@]}" --eval '
      const c = db.getSiblingDB("supervision").activites;
      const ix = c.getIndexes().find(i => i.key.flux === 1);
      if (!ix) { print("AUCUN"); quit(); }
      c.dropIndex(ix.name); print(JSON.stringify(ix.key));' > "$E/m9-index.json" 2>/dev/null
    if grep -q AUCUN "$E/m9-index.json"; then
        echo '{"flux":1,"statut":1,"horodatage":-1}' > "$E/m9-index.json"
    fi
    docker exec -d toolbox-mongo bash -c 'DUREE_S=1800 mongors /formation/mongo/charge.js > /tmp/charge.log 2>&1'
    docker exec -d toolbox-mongo bash -c 'DUREE_S=1800 mongors /formation/mongo/charge.js > /tmp/charge2.log 2>&1'
}
rep_m9() {
    local cle; cle=$(cat "$E/m9-index.json" 2>/dev/null || echo '{"flux":1,"statut":1,"horodatage":-1}')
    "${MONGORS[@]}" --eval "printjson(db.getSiblingDB('supervision').activites.createIndex($cle))"
    docker exec toolbox-mongo pkill -f charge.js 2>/dev/null || true
}

inj_m10() { executer "${DC_M[@]}" -f "$O/m10-droits-keyfile.yaml" up -d mongo2; }
rep_m10() { "${DC_M[@]}" up -d --force-recreate mongo2; }

inj_h1() { executer "${DC_H[@]}" -f "$R/pannes/overrides/h1-nom-cluster.yaml" up -d hz3; }
rep_h1() { "${DC_H[@]}" up -d --force-recreate hz3; }

inj_h2() {
    docker network inspect hz-isole >/dev/null 2>&1 || executer docker network create hz-isole
    executer docker network disconnect hz-reseau hz2
    executer docker network connect hz-isole hz2
    executer docker restart hz2
}
rep_h2() { docker network disconnect hz-isole hz2 2>/dev/null; "${DC_H[@]}" up -d --force-recreate hz2; }

inj_h3() {
    executer docker exec toolbox-hz clc -q map -n commandes set avant-coupure ok
    executer docker network disconnect hz-reseau hz3
}
rep_h3() { docker network connect hz-reseau hz3 2>/dev/null || true; echo "Réseau rétabli : fusion attendue sous 30 à 60 s (journaux de hz3)."; }

inj_h4() {
    executer "${DC_H[@]}" -f "$O/h4-tas.yaml" up -d hz1
    sleep 20
    docker exec -d toolbox-hz charge map gros 200000 1024
}
rep_h4() {
    docker exec toolbox-hz pkill -f Charge 2>/dev/null || true
    "${DC_H[@]}" up -d --force-recreate hz1
    sleep 20
    docker exec toolbox-hz clc -q map -n gros clear 2>/dev/null || true
}

inj_h5() {
    executer "${DC_H[@]}" -f "$O/h5-limite-memoire.yaml" up -d hz2
    sleep 20
    docker exec -d toolbox-hz charge map gros 200000 1024
}
rep_h5() {
    docker exec toolbox-hz pkill -f Charge 2>/dev/null || true
    "${DC_H[@]}" up -d --force-recreate hz2
    sleep 20
    docker exec toolbox-hz clc -q map -n gros clear 2>/dev/null || true
}

inj_h6() { executer docker exec toolbox-hz clc config add default cluster.name=formaton cluster.address=hz1:5701; }
rep_h6() { docker exec toolbox-hz clc config add default cluster.name=formation cluster.address=hz1:5701; }

# ---------------------------------------------------------------------------
injecter() { # injecter <id> [mystere]
    local id=$1 stack
    stack=$(champ "$id" 2) || { echo "Panne inconnue : $id (pannes/pannes.sh liste)" >&2; exit 1; }
    if [ -f "$E/courante" ]; then
        echo "Une panne est déjà en cours : pannes/pannes.sh reparer d'abord" >&2; exit 1
    fi
    verifier_stack "$stack"
    [ "${2:-}" = mystere ] && SILENCE=1
    if "inj_$id"; then
        echo "$id" > "$E/courante"
        [ "${2:-}" = mystere ] && touch "$E/mystere"
        if [ "$SILENCE" -eq 1 ]; then
            echo "Une panne a été injectée dans la stack $stack. À vous de la trouver !"
        else
            echo "Panne $id injectée : $(champ "$id" 3)"
            echo "Symptôme attendu : $(champ "$id" 4)"
        fi
    else
        echo "Échec de l'injection de $id" >&2; exit 1
    fi
}

case "${1:-}" in
    liste)
        printf '%-4s %-6s %s\n' ID STACK PANNE
        for l in "${CATALOGUE[@]}"; do
            IFS='|' read -r id st titre _ <<< "$l"
            printf '%-4s %-6s %s\n' "$id" "$st" "$titre"
        done ;;
    injecter)
        [ -n "${2:-}" ] || { echo "Usage : $0 injecter <id>" >&2; exit 1; }
        injecter "$2" ;;
    mystere)
        case "${2:-}" in
            mongo) choix=(m1 m2 m3 m4 m5 m6 m7 m8 m9 m10) ;;
            hz)    choix=(h1 h2 h3 h4 h5 h6) ;;
            *) echo "Usage : $0 mystere mongo|hz" >&2; exit 1 ;;
        esac
        injecter "${choix[RANDOM % ${#choix[@]}]}" mystere ;;
    etat)
        id=$(courante)
        if [ -z "$id" ]; then echo "Aucune panne en cours."
        elif [ -f "$E/mystere" ]; then echo "Une panne mystère est en cours (stack $(champ "$id" 2))."
        else echo "Panne en cours : $id — $(champ "$id" 3)"; fi ;;
    solution)
        id=$(courante)
        [ -n "$id" ] || { echo "Aucune panne en cours."; exit 0; }
        echo "Panne      : $id — $(champ "$id" 3)"
        echo "Symptôme   : $(champ "$id" 4)"
        echo "Diagnostic : $(champ "$id" 5)"
        echo "Correctif  : $(champ "$id" 6)"
        rm -f -- "$E/mystere" ;;
    reparer)
        id=$(courante)
        [ -n "$id" ] || { echo "Aucune panne en cours."; exit 0; }
        echo "Réparation de $id — $(champ "$id" 3)"
        "rep_$id"
        rm -f -- "$E/courante" "$E/mystere"
        echo "Réparé. Vérifier l'état : rs.status() ou le nombre de membres Hazelcast." ;;
    *)
        sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
