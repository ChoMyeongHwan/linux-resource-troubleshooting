# 리눅스 자원 관제 테스트 가이드

## 1. 사전 준비 (배치 및 권한 설정)

### 1.1 실행 파일 (`agent-leak-app`) 설정
테스트 대상 바이너리를 관제 관리자(`agent-admin`) 실행 경로로 이동하고 실행 권한을 부여합니다.

```bash
# 1. 파일 이동 및 파일명 변경
sudo mv /home/mhcho06254284/agent-leak-app-x86 /home/agent-admin/agent-app/bin/agent-leak-app

# 2. 소유권 변경 (agent-admin 계정 / agent-core 그룹)
sudo chown agent-admin:agent-core /home/agent-admin/agent-app/bin/agent-leak-app

# 3. 실행 권한 부여
sudo chmod +x /home/agent-admin/agent-app/bin/agent-leak-app

```

### 1.2 관제 스크립트 (`monitor.sh`) 설정

작성한 모니터링 스크립트를 공식 실행 경로로 이동하고 최소 권한(750)을 설정합니다.

```bash
# 1. 스크립트 이동
sudo mv ./monitor.sh /home/agent-admin/agent-app/bin/monitor.sh

# 2. 소유권 변경 (agent-dev 계정 / agent-core 그룹)
sudo chown agent-dev:agent-core /home/agent-admin/agent-app/bin/monitor.sh

# 3. 보안 권한 설정 (소유자: rwx, 그룹: r-x, 기타: ---)
sudo chmod 750 /home/agent-admin/agent-app/bin/monitor.sh

```

---

## 2. 주요 환경변수 옵션 Reference

앱 실행 시 전달 가능한 주요 설정값범위입니다.

| 환경변수 | 허용 범위 / 설정값 | 설명 |
| --- | --- | --- |
| `MEMORY_LIMIT` | `50` ~ `512` | 메모리 제한 설정 |
| `CPU_MAX_OCCUPY` | `10` ~ `100` | CPU 최대 점유율 설정 (%) |
| `MULTI_THREAD_ENABEL` | `true` / `false` ( 1 / 0, yes / no 허용) | 멀티스레드 활성화 여부 *(※ 변수명 철자 주의: ENABEL)* |

---

## 3. 테스트 수행 절차

### Step 1. 로그 파일 초기화 (선택/권장)

이전 테스트의 잔여 데이터를 지우고 깨끗한 상태에서 측정을 시작합니다.

```bash
sudo truncate -s 0 /var/log/agent-app/agent_app.log
sudo truncate -s 0 /var/log/agent-app/monitor.log

```

### Step 2. 앱 실행 (Terminal 1)

터미널 세션 꼬임 방지 및 명확한 상태 전달을 위해 **인라인(Inline) 환경변수** 방식을 사용합니다.

```bash
cd /home/agent-admin/agent-app/bin
MEMORY_LIMIT=200 CPU_MAX_OCCUPY=10 MULTI_THREAD_ENABLE=false ./agent-leak-app

```

### Step 3. 관제 스크립트 루프 실행 (Terminal 2)

2초 간격으로 자원을 수집하는 관제 루프를 포그라운드로 실행합니다. (종료 시 `Ctrl + C`)

```bash
while true; do bash /home/agent-admin/agent-app/bin/monitor.sh; sleep 2; done

```

> **💡 참고:** 인라인 환경변수로 실행 시, 초반 CPU 400% 튀는 현상 없이 `12.5%` $\rightarrow$ `25.0%` $\rightarrow$ `...` $\rightarrow$ `100.0%` 순으로 정상적이고 정갈하게 데이터가 수집됩니다.

### Step 4. 실시간 로그 모니터링 (Terminal 3)

별도 터미널에서 관제 로그가 수집되는 과정을 실시간 확인합니다.

```bash
tail -f /var/log/agent-app/monitor.log

```
