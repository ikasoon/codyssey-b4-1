#!/usr/bin/env bash
# Mac에 기본 제공되는 Bash 3.2에서도 실행한다.
set -euo pipefail
cd "$(dirname "$0")"
root=$(pwd -P)
state="$root/.state"
key="$state/id_ed25519"

if [[ $(uname -s) == Darwin ]]; then
    export PATH="$HOME/.orbstack/bin:$HOME/Applications/OrbStack.app/Contents/MacOS/xbin:/Applications/OrbStack.app/Contents/MacOS/xbin:$PATH"
    export DOCKER_CONTEXT=orbstack
fi
if ! command -v docker >/dev/null; then
    echo "OrbStack을 열고 초기 설정을 마친 뒤 다시 실행하세요. docker CLI를 찾지 못했습니다." >&2
    exit 1
fi
if ! docker info >/dev/null; then
    echo "Docker 엔진에 연결할 수 없습니다. Mac에서는 OrbStack의 Docker를 시작하세요." >&2
    exit 1
fi
if docker compose version >/dev/null 2>&1; then
    compose=(docker compose)
elif command -v docker-compose >/dev/null; then
    compose=(docker-compose)
else
    echo "OrbStack에 포함된 Docker Compose를 찾을 수 없습니다." >&2
    exit 1
fi

compose_cmd() { "${compose[@]}" -f "$root/compose.yaml" "$@"; }
inside() { compose_cmd exec -T agent "$@"; }

prepare_key() {
    umask 077
    mkdir -p "$state"
    if [[ ! -f "$key" ]]; then
        ssh-keygen -q -t ed25519 -N '' -C codyssey-local -f "$key"
    fi
    ssh-keygen -y -f "$key" > "$key.pub"
}

connect_ssh() {
    ssh -F /dev/null -i "$key" -p 20022 -o IdentitiesOnly=yes -o BatchMode=yes \
        -o ConnectTimeout=3 -o StrictHostKeyChecking=yes \
        -o UserKnownHostsFile=.state/known_hosts agent-admin@127.0.0.1 "$@"
}

wait_for_ssh() {
    local attempt public_key
    for ((attempt=0; attempt<60; attempt++)); do
        if public_key=$(inside cat /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null); then
            printf '[127.0.0.1]:20022 %s\n' "$public_key" > "$state/known_hosts"
            if connect_ssh true </dev/null 2>/dev/null; then return 0; fi
        fi
        sleep 1
    done
    compose_cmd logs --tail 60 agent >&2
    echo "SSH가 60초 안에 준비되지 않았습니다." >&2
    return 1
}

verify() {
    echo "SSH 127.0.0.1:20022"
    local user
    user=$(connect_ssh id -un)
    [[ "$user" == agent-admin ]] || return 1
    printf '[OK] SSH 로그인 계정 %s\n' "$user"
    inside bash /usr/local/share/codyssey/container/verify.sh
    nc -z -w 3 127.0.0.1 15034
    echo '[OK] 호스트에서 TCP 15034 연결 성공'
}

write_report() {
    local temp
    temp=$(mktemp "$root/.state/report.XXXXXX")
    sed '/^<!-- EVIDENCE -->$/,$d' REPORT.md > "$temp"
    {
        printf '<!-- EVIDENCE -->\n\n검증 완료 · %s UTC\n\n```text\n' "$(date -u '+%F %T')"
        cat "$state/verification.txt"
        printf '```\n'
    } >> "$temp"
    mv "$temp" REPORT.md
}

case "${1:-run}" in
    run)
        mkdir -p -m 0700 "$state"
        if ! mkdir "$state/verify.lock" 2>/dev/null; then
            echo "검증이 진행 중이거나 이전 실행의 잠금이 남아 있습니다. README.md를 확인하세요." >&2
            exit 1
        fi
        trap 'rmdir "$state/verify.lock"' EXIT
        prepare_key
        compose_cmd up --build -d
        wait_for_ssh
        verify 2>&1 | tee "$state/verification.txt"
        write_report
        echo "검증을 마쳤습니다. REPORT.md에 이번 실행의 출력을 기록했습니다."
        ;;
    shell) connect_ssh ;;
    stop) compose_cmd stop ;;
    *) echo '사용법: ./run.sh [run|shell|stop]' >&2; exit 2 ;;
esac
