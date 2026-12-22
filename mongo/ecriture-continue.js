// Écriture en continu dans supervision.activites (TP 7, application simulée des TP 10 et 11).
// Lancement :  mongors /formation/mongo/ecriture-continue.js
//   ou       :  mongosh "<uri>" /formation/mongo/ecriture-continue.js
// Variables : BASE (supervision), PAUSE_MS (200), MAX (0 = sans fin)
// Chaque écriture utilise w: "majority" ; les retryable writes (actives par défaut)
// rejouent une fois l'écriture interrompue par une élection.
const base = db.getSiblingDB(process.env.BASE || "supervision");
const pause = parseInt(process.env.PAUSE_MS || "200", 10);
const max = parseInt(process.env.MAX || "0", 10);
const flux = ["FACTURES", "COMMANDES", "PAIE", "STOCKS", "EDI-CLIENTS"];
let n = 0, erreurs = 0, dernier = Date.now();
print(`Écriture continue dans ${base.getName()}.activites (pause ${pause} ms), Ctrl+C pour arrêter`);
while (max === 0 || n < max) {
  const debut = Date.now();
  try {
    base.activites.insertOne({
      horodatage: new Date(),
      flux: flux[n % flux.length],
      partenaire: "PART-" + String(n % 250).padStart(3, "0"),
      statut: "OK",
      duree_ms: Math.floor(Math.random() * 900) + 20,
      noeud: "appli-" + (process.env.HOSTNAME || "toolbox"),
      source: "ecriture-continue"
    }, { writeConcern: { w: "majority", wtimeout: 5000 } });
    n++;
    const ms = Date.now() - debut;
    if (ms > 1000) print(`${new Date().toISOString()}  écriture lente : ${ms} ms`);
  } catch (e) {
    erreurs++;
    print(`${new Date().toISOString()}  ERREUR ${e.codeName || e.name} : ${e.message}`);
    sleep(1000);
  }
  if (Date.now() - dernier >= 5000) {
    let primaire = "?";
    try { primaire = db.hello().primary; } catch (e) { /* pas de primaire */ }
    print(`${new Date().toISOString()}  ${n} écritures, ${erreurs} erreurs, primaire ${primaire}`);
    dernier = Date.now();
  }
  sleep(pause);
}
