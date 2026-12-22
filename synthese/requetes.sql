-- TP 19 : requêtes SQL Hazelcast sur la collection supervision.activites du Replica Set.
-- Exécution : dans la toolbox (docker exec -it toolbox-hz bash), lancer clc puis coller les requêtes une par une.

CREATE OR REPLACE DATA CONNECTION mongoFormation
TYPE Mongo
SHARED
OPTIONS (
  'connectionString' = 'mongodb://fusion:Fusion2027@mongo1:27017,mongo2:27017,mongo3:27017/?replicaSet=rs0&authSource=admin&tls=true',
  'database' = 'supervision'
);

-- Colonnes explicites ; sans liste de colonnes, Hazelcast déduit le schéma d'un document existant.
CREATE OR REPLACE MAPPING activites (
  _id OBJECT,
  flux VARCHAR,
  partenaire VARCHAR,
  statut VARCHAR,
  duree_ms INT
)
DATA CONNECTION mongoFormation;

SELECT flux, statut, COUNT(*) AS executions, AVG(duree_ms) AS duree_moyenne
FROM activites
GROUP BY flux, statut
ORDER BY flux, statut;
