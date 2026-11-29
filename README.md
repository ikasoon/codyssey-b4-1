# Codyssey B4-1 · Docker 시스템 관제

Intel Mac의 OrbStack에서 Ubuntu 22.04 컨테이너 하나로 필수 과제를 재현한다. 제공 ZIP에서 원본 Linux x86-64 실행 파일만 꺼내 포함했다.

## Mac에서 실행

1. Intel용 [OrbStack](https://orbstack.dev/download)을 열고 Docker가 실행될 때까지 기다린다. 앱을 설치할 폴더를 선택할 수 있으면 `~/Applications`를 사용할 수 있다. 명령 도구의 시스템 설치나 소켓 링크를 위한 관리자 요청은 건너뛰어도 된다.
2. ZIP을 풀거나 GitHub에서 이 저장소를 클론한다. 터미널에서 `compose.yaml`이 있는 폴더로 이동한다.
3. 다음 명령을 실행한다. 첫 실행은 이미지와 Ubuntu 패키지를 내려받는다. Mac의 20022·15034 포트가 비어 있어야 한다.

```bash
./run.sh
```

스크립트가 SSH 키를 만들고 Docker 이미지를 빌드한다. 실제 키로 SSH 로그인을 확인한 뒤 컨테이너에서 필수 항목을 검사한다. 다음 cron 실행을 최대 2분 기다리며, 검증 중에는 실습 앱을 잠시 중지했다가 다시 시작한다. 마지막 성공 메시지가 나오면 **[REPORT.md](REPORT.md)**와 **[monitor.sh](monitor.sh)**가 제출물이다.

```bash
./run.sh shell   # SSH로 agent-admin 계정에 접속
./run.sh stop    # 컨테이너 종료. 로그 볼륨과 제출 자료는 보존
```

셸에서 `/opt/agent-app/bin/monitor.sh`, `crontab -l`, `tail -n 3 /var/log/agent-app/monitor.log`로 직접 시연할 수 있다. `exit`로 Mac 터미널에 돌아온다. `./run.sh`를 다시 실행하면 같은 환경을 시작하고 증거를 새로 수집한다. 실행 실패 시 콘솔의 첫 오류를 확인한다. 검증 단계 출력은 `.state/verification.txt`에도 남는다.

동시에 한 번의 검증만 실행한다. 강제 종료 직후 잠금 오류가 계속되면 다른 검증이 끝났는지 확인한 뒤 빈 잠금 폴더만 `rmdir .state/verify.lock`으로 정리한다.

## 평가에서 확인할 구현

- **권한 범위.** Mac에서 사용하는 명령에는 sudo가 없다. Docker 컨테이너의 관리 프로세스가 계정, SSH, cron과 UFW를 준비한다. 방화벽을 위해 전용 네트워크 네임스페이스에 `NET_ADMIN`을 추가했다. SSH와 앱은 Mac의 `127.0.0.1`에 포워딩한다. [Compose 설정](compose.yaml)
- **앱과 모니터.** 앱과 cron은 `agent-admin`으로 실행한다. 모니터는 `pgrep`과 `/proc/<PID>/exe`로 실행 파일을 확인하고 `ss -ltnp`로 같은 실행 파일의 TCP 리스너를 찾는다. UFW 조회 한 명령만 컨테이너 안에서 `sudo -n`으로 허용한다. [monitor.sh](monitor.sh)
- **수치 해석.** CPU와 메모리는 컨테이너에서 보이는 Linux `/proc/stat`과 `/proc/meminfo` 기준이다. 디스크는 `df -P /`로 본 루트 파일시스템 기준이다. PID는 리슨 소켓을 소유한 앱 프로세스다. 각 줄을 쓰기 전 용량을 확인하고 10MB를 넘으면 회전한다.
- **재현 범위.** Ubuntu의 amd64 이미지 다이제스트와 원본 앱 SHA-256을 고정했다. Ubuntu 패키지는 빌드 시점의 Jammy 저장소에서 설치하므로 패치 버전이 달라질 수 있다. `.state/` 안의 개인 키는 Git과 Docker 빌드 입력에서 제외한다.

GitHub에 올릴 때는 `.github`를 포함해 이 폴더의 내용을 저장소 루트에 넣는다. **Actions → Verify Docker assignment → Run workflow**를 선택하면 Linux x86-64 러너에서 같은 검증을 실행한다. 성공한 실행의 `codyssey-docker-report`에서 수행 내역서를 받을 수 있다.

[OrbStack 관리자 권한 안내](https://docs.orbstack.dev/faq) · [OrbStack Docker 컨텍스트](https://docs.orbstack.dev/docker/)
