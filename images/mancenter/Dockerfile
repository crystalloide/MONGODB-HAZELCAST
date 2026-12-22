# Hazelcast Management Center (limité à 3 membres sans licence).
# Construction (depuis la racine du dépôt) :
#   docker build -f images/mancenter/Dockerfile -t formation/mancenter:5.12.1 .
FROM formation/rocky-base:10.3
ARG MC_VERSION=5.12.1

RUN dnf -y install java-21-openjdk-headless \
 && dnf clean all && rm -rf /var/cache/dnf

RUN curl -fsSL -o /tmp/mc.zip \
      "https://repository.hazelcast.com/download/management-center/hazelcast-management-center-${MC_VERSION}.zip" \
 && unzip -q /tmp/mc.zip -d /opt \
 && mv /opt/hazelcast-management-center-* /opt/management-center \
 && rm -f /tmp/mc.zip \
 && useradd -r -d /opt/management-center -s /sbin/nologin mancenter \
 && mkdir -p /data \
 && chown -R mancenter:mancenter /opt/management-center /data

# hazelcast.mc.home : base H2, utilisateurs et connexions aux clusters (volume /data).
# MC_INIT_CMD, MC_ADMIN_USER et MC_ADMIN_PASSWORD sont lus par hz-mc start.
ENV MC_HOME=/opt/management-center \
    JAVA_OPTS_DEFAULT="-Dhazelcast.mc.home=/data -Djava.net.preferIPv4Stack=true" \
    MIN_HEAP_SIZE=256m \
    MAX_HEAP_SIZE=512m

USER mancenter
WORKDIR /opt/management-center
VOLUME ["/data"]
EXPOSE 8080
LABEL formation.image="mancenter" formation.mancenter.version="${MC_VERSION}"
CMD ["/opt/management-center/bin/hz-mc", "start"]
