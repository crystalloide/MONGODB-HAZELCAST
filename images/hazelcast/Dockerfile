# Membre Hazelcast 5.6.0 Community (distribution « slim ») sur OpenJDK 21.
# Construction (depuis la racine du dépôt) :
#   docker build -f images/hazelcast/Dockerfile -t formation/hazelcast:5.6.0 .
FROM formation/rocky-base:10.3
ARG HZ_VERSION=5.6.0

RUN dnf -y install java-21-openjdk-headless \
 && dnf clean all && rm -rf /var/cache/dnf

RUN curl -fsSL "https://github.com/hazelcast/hazelcast/releases/download/v${HZ_VERSION}/hazelcast-${HZ_VERSION}-slim.tar.gz" \
      | tar xz -C /opt \
 && mv "/opt/hazelcast-${HZ_VERSION}-slim" /opt/hazelcast \
 && useradd -r -d /opt/hazelcast -s /sbin/nologin hazelcast \
 && mkdir -p /etc/hazelcast /var/log/hazelcast \
 && chown -R hazelcast:hazelcast /opt/hazelcast /var/log/hazelcast

ENV HAZELCAST_HOME=/opt/hazelcast \
    HAZELCAST_CONFIG=/etc/hazelcast/hazelcast.yaml \
    PATH=/opt/hazelcast/bin:$PATH \
    JAVA_OPTS="-Xms512m -Xmx512m -XX:+UseG1GC"

USER hazelcast
WORKDIR /opt/hazelcast
VOLUME ["/var/log/hazelcast"]
EXPOSE 5701
LABEL formation.image="hazelcast" formation.hazelcast.version="${HZ_VERSION}"
CMD ["hz", "start"]
