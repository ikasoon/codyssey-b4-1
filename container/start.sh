#!/usr/bin/env bash
# 컨테이너가 시작될 때마다 런타임 키·권한·방화벽을 준비한다.
set -euo pipefail
set -a
source /etc/agent-app.env
set +a

shared_dir() {
    local path=$1 group=$2
    install -d -o root -g "$group" -m 2770 "$path"
    setfacl -m d:u::rwx,d:g::rwx,d:m::rwx,d:o::--- "$path"
}

shared_dir "$AGENT_UPLOAD_DIR" agent-common
shared_dir "$AGENT_HOME/api_keys" agent-core
shared_dir "$AGENT_LOG_DIR" agent-core
printf '%s\n' agent_api_key_test > "$AGENT_KEY_PATH"
chown root:agent-core "$AGENT_KEY_PATH"
chmod 0660 "$AGENT_KEY_PATH"
ln -sfn t_secret.key "$AGENT_HOME/api_keys/secret.key"

install -d -m 0755 /run/sshd
ssh-keygen -A
install -d -o agent-admin -g agent-admin -m 0700 /home/agent-admin/.ssh
install -o agent-admin -g agent-admin -m 0600 /run/codyssey-admin.pub /home/agent-admin/.ssh/authorized_keys
/usr/sbin/sshd -t

ufw default deny incoming
ufw default allow outgoing
ufw allow 20022/tcp
ufw allow 15034/tcp
ufw --force enable
ufw status verbose

# 이번 기동의 부팅 출력만 검증한다.
: > /run/agent-boot.log
exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
