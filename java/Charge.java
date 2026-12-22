import com.hazelcast.client.HazelcastClient;
import com.hazelcast.client.config.ClientConfig;
import com.hazelcast.collection.IQueue;
import com.hazelcast.core.HazelcastInstance;
import com.hazelcast.map.IMap;

import java.util.Arrays;
import java.util.Random;
import java.util.concurrent.TimeUnit;

/**
 * Client de charge Hazelcast pour les handlabs (client-serveur, comme Axway Fusion).
 *
 * Lancement (dans le conteneur toolbox) :
 *   charge map     <nom> <nombre> [taille_octets]   remplit une IMap
 *   charge queue   <nom> <nombre>                   remplit une IQueue
 *   charge compte  <map|queue> <nom>                affiche la taille
 *   charge continu <nom> [taille_octets]            écrit en boucle (Ctrl+C pour arrêter)
 *
 * Variables d'environnement :
 *   HZ_CLUSTER   nom du cluster        (défaut : formation)
 *   HZ_ADRESSES  adresses des membres  (défaut : hz1:5701,hz2:5701,hz3:5701)
 */
public class Charge {

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            usage();
            return;
        }
        ClientConfig config = new ClientConfig();
        config.setClusterName(env("HZ_CLUSTER", "formation"));
        config.getNetworkConfig().setAddresses(Arrays.asList(env("HZ_ADRESSES", "hz1:5701,hz2:5701,hz3:5701").split(",")));
        config.getConnectionStrategyConfig().getConnectionRetryConfig().setClusterConnectTimeoutMillis(20_000);

        HazelcastInstance client = HazelcastClient.newHazelcastClient(config);
        try {
            switch (args[0]) {
                case "map" -> remplirMap(client, args[1], entier(args, 2, 10_000), entier(args, 3, 1_024));
                case "queue" -> remplirQueue(client, args[1], entier(args, 2, 10_000));
                case "compte" -> compter(client, args[1], args.length > 2 ? args[2] : "donnees");
                case "continu" -> continu(client, args[1], entier(args, 2, 10_240));
                default -> usage();
            }
        } finally {
            client.shutdown();
        }
    }

    private static void remplirMap(HazelcastInstance client, String nom, int nombre, int taille) {
        IMap<Integer, byte[]> map = client.getMap(nom);
        byte[] valeur = new byte[taille];
        new Random(42).nextBytes(valeur);
        long debut = System.nanoTime();
        for (int i = 0; i < nombre; i++) {
            map.set(i, valeur);
            if ((i + 1) % 10_000 == 0) {
                System.out.printf("%,d entrées écrites%n", i + 1);
            }
        }
        System.out.printf("IMap %s : %,d entrées de %,d octets en %.1f s, taille actuelle %,d%n",
                nom, nombre, taille, (System.nanoTime() - debut) / 1e9, map.size());
    }

    private static void remplirQueue(HazelcastInstance client, String nom, int nombre) {
        IQueue<String> queue = client.getQueue(nom);
        int refus = 0;
        for (int i = 0; i < nombre; i++) {
            if (!queue.offer("evenement-" + i)) {
                refus++;
            }
        }
        System.out.printf("IQueue %s : %,d offres, %,d refusées (queue pleine), taille actuelle %,d%n",
                nom, nombre, refus, queue.size());
    }

    private static void compter(HazelcastInstance client, String type, String nom) {
        int taille = "queue".equals(type) ? client.getQueue(nom).size() : client.getMap(nom).size();
        System.out.printf("%s %s : %,d éléments%n", type, nom, taille);
    }

    private static void continu(HazelcastInstance client, String nom, int taille) throws InterruptedException {
        IMap<Long, byte[]> map = client.getMap(nom);
        byte[] valeur = new byte[taille];
        long i = 0;
        System.out.println("Écriture en continu dans " + nom + " (Ctrl+C pour arrêter)...");
        while (true) {
            map.set(i++, valeur);
            if (i % 5_000 == 0) {
                System.out.printf("%,d entrées écrites, taille %,d%n", i, map.size());
                TimeUnit.MILLISECONDS.sleep(50);
            }
        }
    }

    private static int entier(String[] args, int index, int defaut) {
        return args.length > index ? Integer.parseInt(args[index].replace("_", "")) : defaut;
    }

    private static String env(String nom, String defaut) {
        String valeur = System.getenv(nom);
        return valeur == null || valeur.isBlank() ? defaut : valeur;
    }

    private static void usage() {
        System.out.println("""
                Usage :
                  charge map     <nom> <nombre> [taille_octets]
                  charge queue   <nom> <nombre>
                  charge compte  <map|queue> <nom>
                  charge continu <nom> [taille_octets]
                Variables : HZ_CLUSTER (formation), HZ_ADRESSES (hz1:5701,hz2:5701,hz3:5701)""");
    }
}
