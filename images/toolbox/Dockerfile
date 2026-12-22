# Poste d'administration en conteneur : clients MongoDB et Hazelcast.
# Construction (depuis la racine du dépôt, le contexte doit être la racine) :
#   docker build -f images/toolbox/Dockerfile -t formation/toolbox .
FROM formation/rocky-base:10.3
ARG HZ_VERSION=5.6.0
ARG CLC_VERSION=5.7.0

COPY natif/mongodb-org-8.3.repo /etc/yum.repos.d/mongodb-org-8.3.repo
RUN dnf -y install mongodb-mongosh mongodb-database-tools \
        java-21-openjdk-devel python3 \
 && dnf clean all && rm -rf /var/cache/dnf

# Bibliothèques du client Java Hazelcast (pour le client de charge)
RUN curl -fsSL "https://github.com/hazelcast/hazelcast/releases/download/v${HZ_VERSION}/hazelcast-${HZ_VERSION}-slim.tar.gz" \
      | tar xz -C /opt \
 && mv "/opt/hazelcast-${HZ_VERSION}-slim" /opt/hazelcast

# Hazelcast CLC (ligne de commande client)
RUN curl -fsSL "https://github.com/hazelcast/hazelcast-commandline-client/releases/download/v${CLC_VERSION}/hazelcast-clc_v${CLC_VERSION}_linux_amd64.tar.gz" \
      | tar xz -C /tmp \
 && install -m 755 "/tmp/hazelcast-clc_v${CLC_VERSION}_linux_amd64/clc" /usr/local/bin/clc \
 && rm -rf /tmp/hazelcast-clc_*

# Client de charge précompilé
COPY java/Charge.java /opt/formation/java/Charge.java
RUN javac -proc:none -encoding UTF-8 -cp "/opt/hazelcast/lib/*" -d /opt/formation/classes /opt/formation/java/Charge.java

COPY images/toolbox/charge images/toolbox/mongors images/toolbox/uri-rs images/toolbox/mongomembre images/toolbox/init-toolbox /usr/local/bin/
RUN chmod 755 /usr/local/bin/charge /usr/local/bin/mongors /usr/local/bin/uri-rs /usr/local/bin/mongomembre /usr/local/bin/init-toolbox

WORKDIR /formation
LABEL formation.image="toolbox"
ENTRYPOINT ["/usr/local/bin/init-toolbox"]
CMD ["sleep", "infinity"]
