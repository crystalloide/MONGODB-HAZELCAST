// Charge de lecture et d'écriture sur supervision.activites (TP 10).
// Lancement : mongors /formation/mongo/charge.js      (DUREE_S=300 par défaut)
// Mélange : recherches par flux et statut (index), agrégations horaires, insertions.
const base = db.getSiblingDB(process.env.BASE || "supervision");
const duree = parseInt(process.env.DUREE_S || "300", 10) * 1000;
const flux = ["FACTURES", "COMMANDES", "PAIE", "STOCKS", "EDI-CLIENTS"];
const statuts = ["OK", "KO", "EN_COURS"];
const fin = Date.now() + duree;
let ops = 0, dernier = Date.now();
print(`Charge sur ${base.getName()}.activites pendant ${duree / 1000} s`);
while (Date.now() < fin) {
  const f = flux[Math.floor(Math.random() * flux.length)];
  const s = statuts[Math.floor(Math.random() * statuts.length)];
  base.activites.find({ flux: f, statut: s }).sort({ horodatage: -1 }).limit(20).toArray();
  if (ops % 10 === 0) {
    base.activites.aggregate([
      { $match: { flux: f } },
      { $group: { _id: { $dateTrunc: { date: "$horodatage", unit: "hour" } }, n: { $sum: 1 }, duree: { $avg: "$duree_ms" } } },
      { $sort: { _id: -1 } }, { $limit: 24 }
    ]).toArray();
  }
  if (ops % 3 === 0) {
    base.activites.insertOne({ horodatage: new Date(), flux: f, statut: s, duree_ms: Math.floor(Math.random() * 3000),
                               partenaire: "PART-" + String(ops % 250).padStart(3, "0"), source: "charge" });
  }
  ops++;
  if (Date.now() - dernier >= 10000) { print(`${new Date().toISOString()}  ${ops} opérations`); dernier = Date.now(); }
}
print(`Terminé : ${ops} opérations`);
