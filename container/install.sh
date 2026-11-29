#!/usr/bin/env bash
# Docker 이미지 빌드 시 한 번 실행한다.
set -euo pipefail
source container/agent-app.env

groupadd agent-common
groupadd agent-core
for user in agent-admin agent-dev agent-test; do
    useradd --create-home --user-group --shell /bin/bash --groups agent-common "$user"
done
usermod -aG agent-core agent-admin
usermod -aG agent-core agent-dev

install -d -o root -g agent-common -m 0750 "$AGENT_HOME"
install -d -o root -g agent-core -m 0750 "$AGENT_HOME/bin"
install -o root -g agent-core -m 0750 vendor/agent-app-linux-x86 "$AGENT_HOME/bin/agent-app"
install -o agent-dev -g agent-core -m 0750 monitor.sh "$AGENT_HOME/bin/monitor.sh"
install -m 0644 container/agent-app.env /etc/agent-app.env
sed 's/^/export /' /etc/agent-app.env > /etc/profile.d/agent-app.sh

# Docker의 감사 로그인 ID는 호스트가 관리할 수 있다. SSH와 cron의 일반 PAM 검사는 유지한다.
sed -Ei 's/^(session[[:space:]]+)required([[:space:]]+pam_loginuid\.so)/\1optional\2/' /etc/pam.d/sshd /etc/pam.d/cron

install -m 0644 container/sshd.conf /etc/ssh/sshd_config.d/00-agent.conf
install -m 0644 container/services.conf /etc/supervisor/conf.d/agent.conf
printf '%s\n' 'agent-admin ALL=(root) NOPASSWD: /usr/sbin/ufw status' > /etc/sudoers.d/agent-monitor
chmod 0440 /etc/sudoers.d/agent-monitor
visudo -cf /etc/sudoers.d/agent-monitor

# Docker가 관리하는 커널 설정은 그대로 두고 이 네트워크 네임스페이스의 필터만 설정한다.
sed -i -e 's|^IPT_SYSCTL=.*|IPT_SYSCTL=|' -e 's/^IPT_MODULES=.*/IPT_MODULES=""/' /etc/default/ufw
printf '* * * * * %s/bin/monitor.sh > %s/last-cron.out 2>&1\n' "$AGENT_HOME" "$AGENT_LOG_DIR" |
    crontab -u agent-admin -
