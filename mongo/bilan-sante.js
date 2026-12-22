// Bilan de santé d'un Replica Set (TP 10), réutilisable sur le cluster du client.
// Lancement : mongors /formation/mongo/bilan-sante.js
//   ou avec le compte de supervision :
//   MONGO_UTILISATEUR=monitoring MONGO_MDP=Monitoring2027 mongors /formation/mongo/bilan-sante.js
// Lecture seule : chaque section qui manque de droits est signalée sans arrêter le bilan.
const lignes = [];
const ok = (t) => lignes.push("[ OK ] " + t);
const av = (t) => lignes.push("[ !! ] " + t);
const titre = (t) => lignes.push("\n== " + t);
const adm = db.getSiblingDB("admin");
function section(nom, f) {
  titre(nom);
  try { f(); } catch (e) { av(`${nom} : ${e.codeName || e.name} (${e.message})`); }
}

section("Versions", () => {
  const bi = adm.runCommand({ buildInfo: 1 });
  ok(`mongod ${bi.version} (${bi.gitVersion.substring(0, 10)})${bi.openssl ? ", OpenSSL " + bi.openssl.running : ""}`);
  const fcv = adm.runCommand({ getParameter: 1, featureCompatibilityVersion: 1 }).featureCompatibilityVersion.version;
  (bi.version.startsWith(fcv) ? ok : av)(`featureCompatibilityVersion = ${fcv}`);
});

let primaire = null;
section("Replica Set", () => {
  const st = rs.status();
  const cfg = rs.conf();
  ok(`${st.set} : ${st.members.length} membres, protocolVersion ${cfg.protocolVersion}`);
  primaire = st.members.find(m => m.stateStr === "PRIMARY");
  primaire ? ok(`Primaire : ${primaire.name}`) : av("Aucun primaire !");
  st.members.forEach(m => {
    const retard = primaire && m.optimeDate ? (primaire.optimeDate - m.optimeDate) / 1000 : 0;
    const etat = `${m.name.padEnd(16)} ${m.stateStr.padEnd(10)} santé=${m.health} retard=${retard}s` +
                 (m.syncSourceHost ? ` source=${m.syncSourceHost}` : "");
    (m.health === 1 && retard < 10) ? ok(etat) : av(etat);
  });
  const votants = cfg.members.filter(m => m.votes > 0).length;
  (votants % 2 === 1 ? ok : av)(`${votants} membres votants` +
    (votants % 2 === 0 ? " (nombre pair : ajouter un membre)" : ""));
  cfg.members.filter(m => m.arbiterOnly).forEach(m =>
    av(`Arbitre ${m.host} : les écritures majority dépendent de tous les membres porteurs de données`));
  const rw = adm.runCommand({ getDefaultRWConcern: 1 });
  ok(`Write concern par défaut : ${JSON.stringify(rw.defaultWriteConcern || {})}`);
});

section("Oplog", () => {
  const local = db.getSiblingDB("local");
  const premier = local.oplog.rs.find().sort({ $natural: 1 }).limit(1).next();
  const dernier = local.oplog.rs.find().sort({ $natural: -1 }).limit(1).next();
  const fenetreH = (dernier.ts.getHighBits() - premier.ts.getHighBits()) / 3600;
  const tailleMo = local.runCommand({ collStats: "oplog.rs" }).maxSize / 1048576;
  (fenetreH >= 24 ? ok : av)(`Fenêtre d'oplog : ${fenetreH.toFixed(1)} h (taille max ${tailleMo.toFixed(0)} Mo) ; 24 h minimum recommandées`);
});

section("Sécurité", () => {
  const opts = adm.runCommand({ getCmdLineOpts: 1 }).parsed;
  const sec = opts.security || {};
  (sec.authorization === "enabled" ? ok : av)(`security.authorization = ${sec.authorization || "désactivé"}`);
  (sec.keyFile || sec.clusterAuthMode ? ok : av)(`Authentification interne : ${sec.clusterAuthMode || (sec.keyFile ? "keyFile" : "aucune")}`);
  const tls = (opts.net && opts.net.tls) || {};
  (tls.mode === "requireTLS" ? ok : av)(`net.tls.mode = ${tls.mode || "désactivé"}`);
  ok(`Écoute : ${opts.net && opts.net.bindIpAll ? "toutes les interfaces" : (opts.net && opts.net.bindIp) || "localhost"}`);
});

section("Comptes", () => {
  const users = adm.getUsers({ filter: {} }).users || adm.getUsers();
  users.forEach(u => ok(`Compte ${u.user}@${u.db} : ${u.roles.map(r => r.role + "@" + r.db).join(", ")}`));
  if (users.filter(u => u.roles.some(r => r.role === "root")).length > 1) av("Plusieurs comptes root");
});

section("Stockage et connexions", () => {
  const ss = adm.runCommand({ serverStatus: 1 });
  const cache = ss.wiredTiger.cache;
  ok(`Cache WiredTiger : ${(cache["bytes currently in the cache"] / 1048576).toFixed(0)} / ${(cache["maximum bytes configured"] / 1048576).toFixed(0)} Mo`);
  ok(`Connexions : ${ss.connections.current} ouvertes, ${ss.connections.available} disponibles`);
  ok(`Démarré depuis ${(ss.uptime / 3600).toFixed(1)} h ; asserts : ${ss.asserts.regular} réguliers, ${ss.asserts.warning} avertissements`);
  adm.runCommand({ listDatabases: 1 }).databases.forEach(d =>
    ok(`Base ${d.name.padEnd(14)} ${(d.sizeOnDisk / 1048576).toFixed(1)} Mo sur disque`));
  const warn = adm.runCommand({ getLog: "startupWarnings" });
  warn.log.length ? av(`${warn.log.length} avertissements de démarrage : db.adminCommand({ getLog: "startupWarnings" })`)
                  : ok("Aucun avertissement de démarrage");
});

titre("À vérifier hors MongoDB");
["Dernière sauvegarde réussie et dernier test de restauration",
 "Espace disque libre sur dbPath et sur les journaux (df -h)",
 "Date d'expiration des certificats (openssl x509 -noout -enddate)",
 "Supervision : alertes sur l'état des membres, le retard de réplication et la fenêtre d'oplog"
].forEach(t => lignes.push("[ ?? ] " + t));
print(lignes.join("\n"));
