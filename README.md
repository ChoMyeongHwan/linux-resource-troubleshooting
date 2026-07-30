# linux-resource-troubleshooting

리눅스 서버 환경에서 동작하는 `agent-leak-app` 프로세스 및 시스템 리소스를 실시간 관제하고, **OOM(메모리 누수), CPU 과점유, Deadlock(교착 상태)** 등의 이상 징후를 탐지 및 자동 조치 검증하는 통합 관제 프로젝트입니다.

---

## 📌 1. 프로젝트 개요

* **목적**: 비대화형(Non-interactive) 환경에서도 안정적으로 동작하는 자원 관제 스크립트(`monitor.sh`)를 구축하여 애플리케이션 장애를 사전/사후 감지하고, 원인 분석 및 해결책을 제시합니다.
* **관제 대상**: `agent-leak-app` (Port: 15034)
* **주요 기능**:
    * 프로세스 생존 및 네트워크 포트/방화벽(UFW) 바인딩 실시간 점검
    * OS 커널 레벨 물리 메모리(RSS) 및 앱 내부 측정 부하 이원화 수집
    * 데드락(CPU 0% 지속 및 `futex` 락 대기) 감지 및 관제 로그 중복 방지 제어

---

## 🛠️ 2. 관제 스크립트 (`monitor.sh`)

관제 스크립트는 2초 주기로 백그라운드 구동되어 시스템 리소스를 수집하고, 단일 행 통합 규격으로 `/var/log/agent-app/monitor.log`에 기록합니다.

### 실행 방법

```bash
# 2초 주기로 monitor.sh 백그라운드 관제 루프 실행
while true; do bash /home/agent-admin/agent-app/bin/monitor.sh; sleep 2; done

```

### 주요 관제 항목

| 항목 | 관제 지표 및 방식 | 경고/트리거 기준 |
| --- | --- | --- |
| **Health Check** | `pgrep` 기반 PID 조회 및 `ss -tuln` 포트 확인 | PID 미존재 시 `NOT_RUNNING`, 포트 다운 시 `[WARNING]` |
| **Firewall** | `sudo -n ufw status` (비대화형 hang 방지) | 비활성화 시 `[WARNING: UFW Inactive]` |
| **CPU Usage** | OS 커널 CPU(`ps -p`) 및 앱 내부 연산 부하(`APP_CPU`) 분리 | `APP_CPU > CPU_MAX_OCCUPY` 시 경고 |
| **Memory Usage** | Pure OS 물리 메모리(`RSS`) 기준 퍼센트 연산 | `MEM_PCT > 80%` 시 경고 |
| **Deadlock** | CPU 점유율 0% 지속 횟수 및 `wchan(futex)` 추적 | CPU 0% 4주기(8초) 연속 지속 시 `[CRITICAL]` 1회 기록 |

---

## 🐛 3. 장애 유형별 관제 및 해결 리포트 (GitHub Issues)

자세한 장애 재현 로그 및 이슈 리포트는 각 GitHub Issue 링크에서 확인하실 수 있습니다.

### [Issue #1] 힙 메모리 누수(Memory Leak) 관제 및 자가 회복 검증

* **현상**: 메모리가 해제되지 않고 지속 적재되어 `MemoryGuard`에 의해 자가 종료(`Killed`) 발생.
* **조치 및 검증**: `MEMORY_LIMIT=512MB`로 상향 주입 시 525MB 지점에서 내부 캐시 플러시(`Memory Cache Flushed`)가 발동하여 25MB(3.5%)로 초기화되며 프로세스가 계속 생존함을 입증.

### [Issue #2] CPU 과점유 임계값 초과 및 연산 제어(Cooldown) 검증

* **현상**: `CPU_MAX_OCCUPY=80` 주입 시 연산 부하 증가로 절대 안전선(50%)을 초과하여 `Watchdog`에 의해 비상 종료(`SIGTERM`) 발생.
* **조치 및 검증**: `CPU_MAX_OCCUPY=10` 주입 시 피크(10%) 도달 시마다 자율 식히기(`Starting cooldown...`)가 정상 트리거되어 프로세스가 종료 없이 계속 생존함을 입증.

### [Issue #3] 동시성 스레드 교착 상태(Deadlock) 감지 및 제어 검증

* **현상**: `MULTI_THREAD_ENABLE=true` 활성화 시 `Shared_Memory_A`와 `Socket_Pool_B` 자원에 대한 스레드 간 상호 순환 대기(`BLOCKED`)로 CPU 0.0% 멈춤 현상 발생.
* **조치 및 검증**: `monitor.sh`가 연속 4주기 CPU 0% 및 `LOCK_WAIT(futex)` 상태를 추적해 `[CRITICAL: DEADLOCK DETECTED]` 라벨을 정확히 1회 적재함을 확인. `MULTI_THREAD_ENABLE=false` 설정 변경으로 단일 스레드 모드 전환 조치.

---

## 📋 4. [Bonus] 애플리케이션 태스크 스케줄링 알고리즘 분석

### 1) 분석 목적

정상 구동 상태(`MULTI_THREAD_ENABLE=false`)에서 `agent-leak-app` 내부 `[Scheduler]` 모듈이 관측된 태스크(`Thread-A`, `Thread-B`, `Thread-C`)를 처리하는 스케줄링 알고리즘을 로그 기반으로 추론합니다.

### 2) 로그 타임라인 분석

```text
2026-07-30 21:21:21,649 [INFO] [Scheduler] Task Scheduler Initialized.
2026-07-30 21:21:21,649 [INFO] [Scheduler] Registered Tasks: ['Thread-A', 'Thread-B', 'Thread-C']

# [Thread-A] 시작 ~ 완료 (총 소요 시간: 207ms)
2026-07-30 21:21:21,649 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-07-30 21:21:21,856 [INFO] [Thread-A] Task Completed. (100%)

# [Thread-B] 시작 ~ 완료 (총 소요 시간: 206ms)
2026-07-30 21:21:21,908 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-07-30 21:21:22,114 [INFO] [Thread-B] Task Completed. (100%)

# [Thread-C] 시작 ~ 완료 (총 소요 시간: 207ms)
2026-07-30 21:21:22,166 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-07-30 21:21:22,373 [INFO] [Thread-C] Task Completed. (100%)

```

### 3) 가설 비교 및 도출 결론

1. **가설 A. 비선점형 FCFS (First-Come, First-Served) 스케줄링 (가장 유력)**
    * `Registered Tasks` 배열에 정의된 순서(`Thread-A` $\rightarrow$ `Thread-B` $\rightarrow$ `Thread-C`)대로 실행 및 완료 순서가 100% 일치합니다.
    * 선점(Preemption)이나 문맥 교대(Context Switching) 없이, 한 태스크가 100% 완료될 때까지 CPU를 독점 처리했습니다.


2. **가설 B. Time Quantum이 큰 라운드 로빈 (Round-Robin)**
    * 이론적으로 라운드 로빈의 Time Quantum $Q$가 각 태스크의 실행 시간($T \approx 207\text{ms}$)보다 크거나 같을 경우($Q \ge T$), 선점 없이 FCFS와 동일한 트레이스를 출력합니다.


3. **최종 결론**
    * 단일 타임라인 로그 특성상 "FCFS 방식이거나, Time Quantum이 태스크 실행 시간보다 큰 Round-Robin 방식"으로 정의할 수 있으며, 부팅 환경변수(`Concurrency: False`)를 고려할 때 **비선점형 순차 실행(FCFS) 구조로 판단하는 것이 가장 타당**합니다.
