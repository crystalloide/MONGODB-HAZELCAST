# mongod 8.3.x installé par RPM, comme sur les VM RHEL 10 du client.
# Construction (depuis la racine du dépôt) :
#   docker build -f images/mongodb/Dockerfile --build-arg MONGO_VERSION=8.3.13 -t formation/mongodb:8.3.13 .
FROM formation/rocky-base:10.3
ARG MONGO_VERSION=8.3.13

COPY natif/mongodb-org-8.3.repo /etc/yum.repos.d/mongodb-org-8.3.repo
RUN dnf -y install mongodb-org-server-${MONGO_VERSION} mongodb-mongosh \
 && dnf clean all && rm -rf /var/cache/dnf \
 && (id mongod >/dev/null 2>&1 || useradd -r -d /var/lib/mongo -s /sbin/nologin mongod) \
 && mkdir -p /var/lib/mongo /run/mongo-secrets \
 && chown mongod:mongod /var/lib/mongo

COPY images/mongodb/demarrer-mongod.sh /usr/local/bin/demarrer-mongod.sh
RUN chmod 755 /usr/local/bin/demarrer-mongod.sh

VOLUME ["/var/lib/mongo"]
EXPOSE 27017
LABEL formation.image="mongodb" formation.mongodb.version="${MONGO_VERSION}"
ENTRYPOINT ["/usr/local/bin/demarrer-mongod.sh"]
