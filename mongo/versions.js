// Version de mongod sur chaque membre du Replica Set (TP 8 et diagnostic du TP 11).
// Lancement : mongors /formation/mongo/versions.js
// Chaque membre est interrogé directement (directConnection), avec le même compte.
const u = process.env.MONGO_UTILISATEUR || process.env.MONGO_ADMIN || "admin";
const p = process.env.MONGO_MDP || process.env.MONGO_ADMIN_MDP || "Formation2027";
const ca = process.env.MONGO_CA || "/formation/secrets/tls/ca.pem";
const fcv = db.adminCommand({ getParameter: 1, featureCompatibilityVersion: 1 }).featureCompatibilityVersion.version;
print(`featureCompatibilityVersion : ${fcv}`);
rs.status().members.forEach(m => {
  let version = "injoignable";
  try {
    const c = new Mongo(`mongodb://${u}:${encodeURIComponent(p)}@${m.name}/?authSource=admin&tls=true&tlsCAFile=${ca}&directConnection=true&serverSelectionTimeoutMS=3000`);
    version = c.getDB("admin").version();
  } catch (e) { version = "erreur : " + (e.codeName || e.message); }
  print(`${m.name.padEnd(14)} ${m.stateStr.padEnd(10)} ${version}`);
});
