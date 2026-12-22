#!/bin/bash
# Rattrapage du TP 6 : initialise rs0 et crée les comptes, si ce n'est pas déjà fait.
# Usage (depuis la VM) : mongo-rs/scripts/initialiser-rs.sh
set -euo pipefail
ADMIN_MDP="${MONGO_ADMIN_MDP:-Formation2027}"
FUSION_MDP="${FUSION_MDP:-Fusion2027}"
MONITORING_MDP="${MONITORING_MDP:-Monitoring2027}"
LOCAL=(docker exec -i mongo1 mongosh --quiet --tls --tlsCAFile /run/mongo-secrets/ca.pem --host localhost)

echo "Attente de mongo1 à mongo3..."
for m in mongo1 mongo2 mongo3; do
    for _ in $(seq 1 30); do
        [ "$(docker inspect -f '{{.State.Health.Status}}' "$m" 2>/dev/null)" = healthy ] && break
        sleep 2
    done
done

# 1. rs.initiate par l'exception localhost (aucun utilisateur n'existe encore)
"${LOCAL[@]}" <<'JS'
try {
  const s = rs.status();
  print("Replica Set déjà initialisé : " + s.set);
} catch (e) {
  if (e.codeName === "NotYetInitialized") {
    printjson(rs.initiate({
      _id: "rs0",
      members: [
        { _id: 0, host: "mongo1:27017", priority: 2 },
        { _id: 1, host: "mongo2:27017", priority: 1 },
        { _id: 2, host: "mongo3:27017", priority: 1 }
      ]
    }));
  } else if (e.codeName === "Unauthorized") {
    print("Replica Set déjà initialisé et comptes déjà créés.");
  } else { throw e; }
}
JS

echo "Attente de l'élection de mongo1..."
for _ in $(seq 1 30); do
    if [ "$("${LOCAL[@]}" --eval 'db.hello().isWritablePrimary' 2>/dev/null)" = true ]; then break; fi
    sleep 2
done

# 2. Premier utilisateur par l'exception localhost, sur le primaire
"${LOCAL[@]}" <<JS
const admin = db.getSiblingDB("admin");
try {
  admin.createUser({ user: "admin", pwd: "${ADMIN_MDP}", roles: [ { role: "root", db: "admin" } ] });
  print("Compte admin créé.");
} catch (e) { print("Compte admin : " + e.codeName); }
JS

# 3. Comptes applicatif et de supervision, en tant qu'admin
"${LOCAL[@]}" -u admin -p "${ADMIN_MDP}" --authenticationDatabase admin <<JS
const admin = db.getSiblingDB("admin");
function creer(u) {
  if (admin.getUser(u.user)) { print("Compte " + u.user + " : existe déjà"); return; }
  admin.createUser(u); print("Compte " + u.user + " créé.");
}
creer({ user: "fusion", pwd: "${FUSION_MDP}",
        roles: [ { role: "readWrite", db: "supervision" }, { role: "dbAdmin", db: "supervision" } ] });
creer({ user: "monitoring", pwd: "${MONITORING_MDP}", roles: [ { role: "clusterMonitor", db: "admin" } ] });
rs.status().members.forEach(m => print(m.name + "  " + m.stateStr));
JS
