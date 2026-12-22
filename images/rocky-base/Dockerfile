# Image de base de toutes les images de la formation : Rocky Linux 10.3
# et les outils d'administration utilisés pendant les TP.
ARG ROCKY_TAG=10.3
FROM docker.io/rockylinux/rockylinux:${ROCKY_TAG}

RUN dnf -y install procps-ng iproute bind-utils nmap-ncat jq openssl \
        vim-minimal less util-linux tar gzip unzip findutils hostname \
        shadow-utils tzdata \
 && dnf clean all && rm -rf /var/cache/dnf

ENV LANG=C.UTF-8
LABEL formation.image="rocky-base"
