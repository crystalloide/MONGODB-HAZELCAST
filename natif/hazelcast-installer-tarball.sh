#!/bin/bash
# Solution de repli du TP 12 si le dépôt RPM Hazelcast est inaccessible :
# installe la distribution 5.6.0 dans /opt/hazelcast avec un utilisateur et une unité systemd
# équivalents à ceux du RPM (/usr/lib/hazelcast, /usr/bin/hz, hazelcast.service).
set -euo pipefail
V="${HZ_VERSION:-5.6.0}"
sudo dnf -y install java-21-openjdk-headless
curl -fsSL "https://github.com/hazelcast/hazelcast/releases/download/v${V}/hazelcast-${V}-slim.tar.gz" \
    | sudo tar xz -C /opt
sudo ln -sfn "/opt/hazelcast-${V}-slim" /opt/hazelcast
getent passwd hazelcast >/dev/null || sudo useradd -r -d /opt/hazelcast -s /sbin/nologin hazelcast
sudo chown -R hazelcast:hazelcast "/opt/hazelcast-${V}-slim"
sudo ln -sfn /opt/hazelcast/bin/hz /usr/local/bin/hz
sudo tee /etc/systemd/system/hazelcast.service >/dev/null <<'UNIT'
[Unit]
Description=Hazelcast - installation par archive (repli du TP 12)
After=network.target

[Service]
User=hazelcast
Group=hazelcast
Type=simple
SuccessExitStatus=143
ExecStart=/opt/hazelcast/bin/hz start
ExecStop=/bin/kill -15 $MAINPID

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
/opt/hazelcast/bin/hz -V
echo "Installation terminée ; reprendre le TP 12 à l'étape « Configurer le service »."
