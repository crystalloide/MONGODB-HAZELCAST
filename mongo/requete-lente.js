// Requête volontairement lente pour le TP 10 (profiler, currentOp, killOp).
// Lancement : mongors /formation/mongo/requete-lente.js
// Le $lookup sur un champ non indexé (partenaire) force une boucle imbriquée :
// chaque document lu provoque un parcours complet de la collection.
const base = db.getSiblingDB(process.env.BASE || "supervision");
print("Requête lente lancée (commentaire : tp10-requete-lente)...");
const debut = Date.now();
const r = base.activites.aggregate([
  { $limit: 20000 },                   // 20 000 x 100 000 comparaisons : plusieurs minutes
  { $lookup: { from: "activites", localField: "partenaire", foreignField: "partenaire", as: "memes" } },
  { $project: { partenaire: 1, n: { $size: "$memes" } } },
  { $group: { _id: "$partenaire", executions: { $max: "$n" } } },
  { $sort: { executions: -1 } }, { $limit: 5 }
], { comment: "tp10-requete-lente", maxTimeMS: 900000, allowDiskUse: true }).toArray();
printjson(r);
print(`Durée : ${((Date.now() - debut) / 1000).toFixed(1)} s`);
