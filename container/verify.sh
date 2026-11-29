#!/usr/bin/env bash
# 컨테이너 내부의 실제 상태를 검사한다. 실패 시 첫 원인을 표준 오류로 보낸다.
set -euo pipefail
export LC_ALL=C
source /etc/agent-app.env
monitor="$AGENT_HOME/bin/monitor.sh"
log="$AGENT_LOG_DIR/monitor.log"
boot=/run/agent-boot.log

fail() { echo "[FAIL] $*" >&2; exit 1; }
section() { printf '\n=== %s ===\n' "$*"; }

verify_network() {
    section '1. SSH 및 방화벽'
    local config rules allowed
    config=$(/usr/sbin/sshd -T -C user=root,host=localhost,addr=127.0.0.1)
    printf '%s\n' "$config" | grep -E '^(port |permitrootlogin )'
    [[ "$(awk '$1=="port"{print $2}' <<< "$config")" == 20022 ]] || fail 'SSH 포트'
    grep -qx 'permitrootlogin no' <<< "$config" || fail 'root 로그인 정책'
    ss -Hltnp 'sport = :20022' | grep sshd || fail 'sshd 리슨'
    [[ -z "$(ss -Hltn 'sport = :22')" ]] || fail '22번 포트 리슨'
    rules=$(ufw status verbose)
    printf '%s\n' "$rules"
    grep -qx 'Status: active' <<< "$rules" || fail 'UFW 비활성'
    grep -q 'Default: deny (incoming)' <<< "$rules" || fail '인바운드 기본 정책'
    allowed=$(awk '/ALLOW IN|LIMIT IN/ {print $1}' <<< "$rules" | sort -u)
    [[ "$allowed" == $'15034/tcp\n20022/tcp' ]] || fail '인바운드 허용 포트'
}

verify_permissions() {
    section '2. 사용자, 그룹, 공유 및 제한 디렉터리'
    local user path group probe
    getent group agent-common agent-core
    for user in agent-admin agent-dev agent-test; do
        id "$user"
        [[ " $(id -nG "$user") " == *" agent-common "* ]] || fail "$user 공용 그룹"
        if [[ "$user" == agent-test ]]; then
            [[ " $(id -nG "$user") " != *" agent-core "* ]] || fail "$user 핵심 그룹"
        else
            [[ " $(id -nG "$user") " == *" agent-core "* ]] || fail "$user 핵심 그룹"
        fi
        for path in "$AGENT_UPLOAD_DIR" "$AGENT_HOME/api_keys" "$AGENT_LOG_DIR"; do
            if [[ "$user" == agent-test && "$path" != "$AGENT_UPLOAD_DIR" ]]; then
                if runuser -u "$user" -- test -x "$path"; then fail "$user $path 접근 허용"; fi
                printf '[OK] %s %s 접근 차단\n' "$user" "$path"
            else
                probe=$(runuser -u "$user" -- mktemp "$path/.verify.XXXXXX")
                runuser -u "$user" -- rm "$probe"
                printf '[OK] %s %s 파일 생성·삭제\n' "$user" "$path"
            fi
        done
    done
    for path in "$AGENT_UPLOAD_DIR" "$AGENT_HOME/api_keys" "$AGENT_LOG_DIR"; do
        group=agent-core
        if [[ "$path" == "$AGENT_UPLOAD_DIR" ]]; then group=agent-common; fi
        [[ "$(stat -c '%G %a' "$path")" == "$group 2770" ]] || fail "$path 그룹·권한"
        getfacl -p "$path"
    done
    stat -c '%U %G %a %n' "$monitor"
    [[ "$(stat -c '%U:%G:%a' "$monitor")" == agent-dev:agent-core:750 ]] || fail 'monitor.sh 권한'
    runuser -l agent-admin -c 'env | grep "^AGENT_" | sort'
    [[ "$(runuser -l agent-admin -c 'echo "$AGENT_KEY_PATH"')" == "$AGENT_KEY_PATH" ]] || fail '로그인 환경 변수'
    [[ "$(cat "$AGENT_KEY_PATH")" == agent_api_key_test ]] || fail '키 내용'
    [[ "$AGENT_KEY_PATH" -ef "$AGENT_HOME/api_keys/secret.key" ]] || fail '키 호환 링크'
    ls -l "$AGENT_HOME/api_keys/"
}

wait_for_app() {
    local attempt
    for ((attempt=0; attempt<45; attempt++)); do
        if [[ -n "$(ss -Hltn 'sport = :15034')" ]] && grep -qF 'Agent READY' "$boot"; then
            return 0
        fi
        sleep 1
    done
    cat "$boot" >&2
    supervisorctl status >&2 || true
    fail '앱 부팅 또는 15034 리슨 대기 시간 초과'
}

verify_app() {
    section '3. 제공 앱 부팅 및 실행 계정'
    wait_for_app
    local step
    for step in 1 2 3 4 5; do
        grep -E "\\[$step/5\\].*\\[OK\\]" "$boot" | tail -n 1 || fail "Boot Sequence $step"
    done
    grep -F 'Agent READY' "$boot" | tail -n 1
    ps -u agent-admin -o user,pid,comm
    ss -Hltn 'sport = :15034' | grep -F '0.0.0.0:15034' || fail '앱 리슨 주소'
}

verify_monitor() {
    section '4. 수동 점검, 로그 포맷 및 두 종류의 실패'
    local status=0 output
    output=$(runuser -u agent-admin -- "$monitor")
    printf '%s\n' "$output"
    grep -Fxq '[OK] UFW active' <<< "$output" || fail 'agent-admin의 UFW 조회'
    local pattern='^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9]+\.[0-9]% MEM:[0-9]+\.[0-9]% DISK_USED:[0-9]+%$'
    tail -n 1 "$log" | grep -E "$pattern" || fail '로그 포맷'

    # 앱은 정상 실행 중이다. 이 호출에서만 점검 대상 포트를 비어 있는 22로 바꾼다.
    runuser -u agent-admin -- bash -c 'source "$1"; PORT=22; main' _ "$monitor" || status=$?
    printf '포트 없음 → 종료 코드 %s\n' "$status"
    [[ $status == 1 ]] || fail '포트 장애 시 exit 1 필요'

    # 전용 실습 컨테이너에서 실제 앱 중지를 검사한 뒤 복구한다.
    trap 'supervisorctl start agent-app >/dev/null || true' EXIT
    supervisorctl stop agent-app
    status=0
    runuser -u agent-admin -- "$monitor" || status=$?
    printf '앱 중지 → 종료 코드 %s\n' "$status"
    [[ $status == 1 ]] || fail '프로세스 장애 시 exit 1 필요'
    supervisorctl start agent-app
    trap - EXIT
    wait_for_app
}

verify_rotation() (
    section '5. 임시 파일로 10MB 경계와 보존 개수 확인'
    source "$monitor"
    local scratch index
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    LOG="$scratch/monitor.log"
    truncate -s 9999998 "$LOG"
    append_log A
    [[ $(stat -c %s "$LOG") == 10000000 && ! -e "$LOG.1" ]] || fail '10MB 경계'
    append_log B
    [[ $(stat -c %s "$LOG.1") == 10000000 && $(cat "$LOG") == B ]] || fail '10MB 초과 회전'
    for ((index=1; index<=10; index++)); do
        truncate -s 10000000 "$LOG"
        append_log "$index"
    done
    [[ $(find "$scratch" -type f -name 'monitor.log.[0-9]*' | wc -l) -eq 9 ]] || fail '보존 개수'
    printf '[OK] 10,000,000바이트 경계, 현재 로그 1개와 백업 9개\n'
)

verify_cron() {
    section '6. agent-admin crontab 및 다음 분 자동 기록'
    local entry before after attempt
    entry="* * * * * $monitor > $AGENT_LOG_DIR/last-cron.out 2>&1"
    crontab -u agent-admin -l
    [[ $(crontab -u agent-admin -l | grep -Fxc "$entry") == 1 ]] || fail 'cron 작업 누락·중복'
    supervisorctl status cron
    before=$(tail -n 1 "$log")
    printf '대기 전 %s\n' "$before"
    for ((attempt=0; attempt<60; attempt++)); do
        sleep 2
        after=$(tail -n 1 "$log")
        if [[ -n "$after" && "$after" != "$before" ]] &&
           grep -Fxq "$after" "$AGENT_LOG_DIR/last-cron.out" 2>/dev/null; then
            printf 'cron 출력과 일치하는 새 행 %s\n' "$after"
            tail -n 3 "$log"
            return 0
        fi
    done
    fail '2분 안에 cron이 기록한 새 로그를 확인하지 못했습니다.'
}

section '검증 환경'
date -u '+%F %T UTC'
uname -m
grep '^PRETTY_NAME=' /etc/os-release
verify_network
verify_permissions
verify_app
verify_monitor
verify_rotation
verify_cron
echo '[PASS] 필수 항목 검증 완료'
