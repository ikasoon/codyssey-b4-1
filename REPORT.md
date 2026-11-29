# B4-1 필수 과제 수행 내역서

| 항목 | 적용한 설정 | 검증 증거 |
|---|---|---|
| SSH | `Port 20022`, `PermitRootLogin no`, agent-admin의 공개 키 인증 | Mac 또는 CI에서 실제 SSH 로그인, 유효 설정과 리스너 |
| 방화벽 | 컨테이너 안에서 `ufw default deny incoming`, `ufw allow 20022/tcp`, `ufw allow 15034/tcp`, `ufw --force enable` | 활성 상태, 인바운드 기본 정책과 허용 포트 전체 목록 |
| 계정·그룹 | `useradd`, `groupadd`, `usermod -aG`. 공용 그룹은 admin·dev·test, 핵심 그룹은 admin·dev | 세 계정의 id와 폴더별 파일 생성·삭제 또는 접근 거부 |
| 폴더·ACL | upload_files는 agent-common, api_keys와 /var/log/agent-app은 agent-core. 모드 2770, 기본 ACL 적용 | stat, getfacl |
| 제공 앱 | 22.04 amd64 컨테이너에서 agent-admin으로 실행. 환경은 /etc/agent-app.env, 포트 15034 | 부팅 5단계 [OK], Agent READY, 0.0.0.0 리스너와 호스트 연결 |
| 관제 스크립트 | /opt/agent-app/bin/monitor.sh, agent-dev:agent-core, 750. 프로세스와 소켓 소유자를 확인 | 수동 출력, 포트 장애 및 앱 중지 시 종료 코드 1 |
| 자원·로그 | CPU > 20%, MEM > 10%, 루트 디스크 > 80%이면 경고. UFW 비활성도 경고. 정상 점검은 monitor.log에 한 줄 추가 | 자원 수치, 최근 행, 고정 포맷 검사 |
| 크기 관리 | 기록 전 10,000,000바이트를 넘으면 회전. 현재 1개와 백업 9개, flock으로 동시 쓰기 보호 | 임시 파일로 경계와 보존 개수 검증 |
| cron | agent-admin의 crontab으로 매분 실행. 최근 cron 실행의 콘솔 출력은 last-cron.out에 보존 | 등록 행, 대기 전후 로그와 cron 출력의 일치 |

설정 명령은 [이미지 설치](container/install.sh)와 [컨테이너 기동](container/start.sh)에 있다. 앱의 키 파일은 `/opt/agent-app/api_keys/t_secret.key`이고 내용은 과제 지정 테스트 문자열이다. 제공 앱 실행 시에만 키 디렉터리를 환경 변수에 넘기고, 앱이 찾는 `secret.key`를 같은 파일로 연결한다.

## 배포 전 검사

제공 ZIP의 x86 실행 파일과 포함된 파일을 바이트 단위로 대조했다. Bash 문법과 YAML 구성을 확인했다. 고정 입력으로 관제 함수를 실행해 장애 종료, UFW 경고 후 기록, 세 임계값, 로그 용량 경계와 동시 쓰기를 검증했다. 아래에는 Docker에서 실행한 결과만 기록한다.

## 실제 실행 증거

<!-- EVIDENCE -->

검증 완료 · 2026-11-29 03:06:03 UTC

```text
SSH 127.0.0.1:20022
[OK] SSH 로그인 계정 agent-admin

=== 검증 환경 ===
2026-11-29 03:05:38 UTC
x86_64
PRETTY_NAME="Ubuntu 22.04.5 LTS"

=== 1. SSH 및 방화벽 ===
port 20022
permitrootlogin no
LISTEN 0      128    0.0.0.0:20022 0.0.0.0:* users:(("sshd",pid=207,fd=3))
LISTEN 0      128       [::]:20022    [::]:* users:(("sshd",pid=207,fd=4))
Status: active
Logging: on (low)
Default: deny (incoming), allow (outgoing), deny (routed)
New profiles: skip

To                         Action      From
--                         ------      ----
20022/tcp                  ALLOW IN    Anywhere                 
15034/tcp                  ALLOW IN    Anywhere                 
20022/tcp (v6)             ALLOW IN    Anywhere (v6)            
15034/tcp (v6)             ALLOW IN    Anywhere (v6)            

=== 2. 사용자, 그룹, 공유 및 제한 디렉터리 ===
agent-common:x:1000:agent-admin,agent-dev,agent-test
agent-core:x:1001:agent-admin,agent-dev
uid=1000(agent-admin) gid=1002(agent-admin) groups=1002(agent-admin),1000(agent-common),1001(agent-core)
[OK] agent-admin /opt/agent-app/upload_files 파일 생성·삭제
[OK] agent-admin /opt/agent-app/api_keys 파일 생성·삭제
[OK] agent-admin /var/log/agent-app 파일 생성·삭제
uid=1001(agent-dev) gid=1003(agent-dev) groups=1003(agent-dev),1000(agent-common),1001(agent-core)
[OK] agent-dev /opt/agent-app/upload_files 파일 생성·삭제
[OK] agent-dev /opt/agent-app/api_keys 파일 생성·삭제
[OK] agent-dev /var/log/agent-app 파일 생성·삭제
uid=1002(agent-test) gid=1004(agent-test) groups=1004(agent-test),1000(agent-common)
[OK] agent-test /opt/agent-app/upload_files 파일 생성·삭제
[OK] agent-test /opt/agent-app/api_keys 접근 차단
[OK] agent-test /var/log/agent-app 접근 차단
# file: /opt/agent-app/upload_files
# owner: root
# group: agent-common
# flags: -s-
user::rwx
group::rwx
other::---
default:user::rwx
default:group::rwx
default:mask::rwx
default:other::---

# file: /opt/agent-app/api_keys
# owner: root
# group: agent-core
# flags: -s-
user::rwx
group::rwx
other::---
default:user::rwx
default:group::rwx
default:mask::rwx
default:other::---

# file: /var/log/agent-app
# owner: root
# group: agent-core
# flags: -s-
user::rwx
group::rwx
other::---
default:user::rwx
default:group::rwx
default:mask::rwx
default:other::---

agent-dev agent-core 750 /opt/agent-app/bin/monitor.sh
AGENT_HOME=/opt/agent-app
AGENT_KEY_PATH=/opt/agent-app/api_keys/t_secret.key
AGENT_LOG_DIR=/var/log/agent-app
AGENT_PORT=15034
AGENT_UPLOAD_DIR=/opt/agent-app/upload_files
total 8
lrwxrwxrwx  1 root agent-core 12 Nov 29 03:05 secret.key -> t_secret.key
-rw-rw----+ 1 root agent-core 19 Nov 29 03:05 t_secret.key

=== 3. 제공 앱 부팅 및 실행 계정 ===
[1/5] Checking User Account               [OK]
[2/5] Verifying Environment Variables     [OK]
[3/5] Checking Required Files             [OK]
[4/5] Checking Port Availability          [OK]
[5/5] Verifying Log Permission            [OK]
Agent READY
USER         PID COMMAND
agent-a+     205 script
agent-a+     208 sh
agent-a+     209 agent-app
agent-a+     210 agent-app
agent-a+     241 sshd <defunct>
LISTEN 0      1      0.0.0.0:15034 0.0.0.0:*

=== 4. 수동 점검, 로그 포맷 및 두 종류의 실패 ===
[OK] 앱 프로세스 PID=209
[OK] TCP 15034 LISTEN (PID=210)
[OK] UFW active
CPU 0.2% | MEM 4.4% | DISK_USED 1%
[2026-11-29 03:05:40] PID:210 CPU:0.2% MEM:4.4% DISK_USED:1%
[2026-11-29 03:05:40] PID:210 CPU:0.2% MEM:4.4% DISK_USED:1%
[OK] 앱 프로세스 PID=209
[FAIL] 앱이 TCP 22 포트를 열고 있지 않습니다.
포트 없음 → 종료 코드 1
agent-app: stopped
[FAIL] 앱 프로세스가 실행 중이지 않습니다.
앱 중지 → 종료 코드 1
agent-app: started

=== 5. 임시 파일로 10MB 경계와 보존 개수 확인 ===
[OK] 10,000,000바이트 경계, 현재 로그 1개와 백업 9개

=== 6. agent-admin crontab 및 다음 분 자동 기록 ===
* * * * * /opt/agent-app/bin/monitor.sh > /var/log/agent-app/last-cron.out 2>&1
cron                             RUNNING   pid 206, uptime 0:00:05
대기 전 [2026-11-29 03:05:40] PID:210 CPU:0.2% MEM:4.4% DISK_USED:1%
cron 출력과 일치하는 새 행 [2026-11-29 03:06:02] PID:416 CPU:1.2% MEM:4.7% DISK_USED:1%
[2026-11-29 03:05:40] PID:210 CPU:0.2% MEM:4.4% DISK_USED:1%
[2026-11-29 03:06:02] PID:416 CPU:1.2% MEM:4.7% DISK_USED:1%
[PASS] 필수 항목 검증 완료
Connection to 127.0.0.1 port 15034 [tcp/*] succeeded!
[OK] 호스트에서 TCP 15034 연결 성공
```


