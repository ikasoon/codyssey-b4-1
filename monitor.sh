#!/usr/bin/env bash
# agent-admin의 crontab이 매분 실행한다. CPU·메모리는 컨테이너에 보이는 Linux /proc 기준이다.
set -euo pipefail
export LC_ALL=C
umask 0007

APP=/opt/agent-app/bin/agent-app
PORT=15034
LOG=/var/log/agent-app/monitor.log
MAX_BYTES=10000000
BACKUPS=9

check_app() {
    local sockets pid found=false
    # 같은 계정·이름의 후보 중 설치한 실행 파일과 경로가 같은지 확인한다.
    while read -r pid; do
        if [[ "$(readlink "/proc/$pid/exe")" == "$APP" ]]; then
            echo "[OK] 앱 프로세스 PID=$pid" >&2
            found=true
            break
        fi
    done < <(pgrep -u agent-admin -x agent-app)
    if [[ "$found" != true ]]; then
        echo "[FAIL] 앱 프로세스가 실행 중이지 않습니다." >&2
        return 1
    fi

    # 제공 앱은 자식 프로세스에서 포트를 열 수 있다. 실제 소유자의 PID를 기록한다.
    sockets=$(ss -H -ltnp "sport = :$PORT")
    for pid in $(printf '%s\n' "$sockets" | grep -oE 'pid=[0-9]+' | cut -d= -f2); do
        if [[ "$(readlink "/proc/$pid/exe")" == "$APP" ]]; then
            echo "[OK] TCP $PORT LISTEN (PID=$pid)" >&2
            printf '%s\n' "$pid"
            return 0
        fi
    done
    echo "[FAIL] 앱이 TCP $PORT 포트를 열고 있지 않습니다." >&2
    return 1
}

check_firewall() {
    local status
    if ! status=$(sudo -n /usr/sbin/ufw status); then
        echo "[WARNING] UFW 상태를 조회할 수 없습니다."
    elif [[ "$status" == *"Status: active"* ]]; then
        echo "[OK] UFW active"
    else
        echo "[WARNING] UFW inactive"
    fi
}

cpu_sample() {
    # user부터 steal까지 합산한다. guest 항목은 user/nice에 이미 포함돼 있다.
    awk '/^cpu / {
        for (i = 2; i <= 9; i++) total += $i
        printf "%.0f %.0f\n", total, $5 + $6
        exit
    }' /proc/stat
}

cpu_usage() {
    local total_before idle_before total_after idle_after
    read -r total_before idle_before < <(cpu_sample)
    sleep 1
    read -r total_after idle_after < <(cpu_sample)
    awk -v total="$((total_after - total_before))" -v idle="$((idle_after - idle_before))" \
        'BEGIN { if (total <= 0) exit 1; printf "%.1f", 100 * (total - idle) / total }'
}

memory_usage() {
    awk '/^MemTotal:/ {total = $2} /^MemAvailable:/ {available = $2}
         END {if (total <= 0 || available == "") exit 1
              printf "%.1f", 100 * (total - available) / total}' /proc/meminfo
}

warn_if_above() {
    local label=$1 value=$2 limit=$3
    if awk -v value="$value" -v limit="$limit" 'BEGIN {exit !(value > limit)}'; then
        printf '[WARNING] %s %s%% > %s%%\n' "$label" "$value" "$limit"
    fi
}

append_log() (
    # 수동 실행과 cron이 겹쳐도 회전과 기록은 한 번에 한 프로세스만 수행한다.
    local line=$1 size=0 index
    exec 9>"$LOG.lock"
    flock -x 9
    if [[ -f "$LOG" ]]; then size=$(stat -c %s "$LOG"); fi
    if (( size + ${#line} + 1 > MAX_BYTES )); then
        for ((index=BACKUPS; index>1; index--)); do
            if [[ -f "$LOG.$((index-1))" ]]; then
                mv -f "$LOG.$((index-1))" "$LOG.$index"
            fi
        done
        mv -f "$LOG" "$LOG.1"
    fi
    printf '%s\n' "$line" >> "$LOG"
)

main() {
    local pid cpu memory disk line
    pid=$(check_app) || return 1
    check_firewall
    cpu=$(cpu_usage)
    memory=$(memory_usage)
    disk=$(df -P / | awk 'NR == 2 {sub(/%$/, "", $5); print $5}')
    printf 'CPU %s%% | MEM %s%% | DISK_USED %s%%\n' "$cpu" "$memory" "$disk"
    warn_if_above CPU "$cpu" 20
    warn_if_above MEM "$memory" 10
    warn_if_above DISK_USED "$disk" 80

    printf -v line '[%s] PID:%s CPU:%s%% MEM:%s%% DISK_USED:%s%%' \
        "$(date '+%Y-%m-%d %H:%M:%S')" "$pid" "$cpu" "$memory" "$disk"
    append_log "$line"
    printf '%s\n' "$line"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
