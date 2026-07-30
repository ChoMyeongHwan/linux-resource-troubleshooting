#!/bin/bash
# =======================================================================
# [Shebang 라인]
# #!/bin/bash 는 이 파일을 리눅스 표준 Bash 해석기로 위에서부터 한 줄씩
# 실행하라고 OS에 알려주는 선언문입니다.
# =======================================================================

# =======================================================================
# 파일명: monitor.sh (초상세 주석 반영 최종본)
# 목적  : agent-leak-app 프로세스의 CPU/Memory/Disk/Firewall 상태를
#         주기적으로 관측하여 로그로 남기고, 이상 징후(OOM, CPU 과점유,
#         Deadlock)를 자동으로 감지해 경고를 남기는 관제 스크립트.
# =======================================================================


# -----------------------------------------------------------------------
# STEP 0. 글로벌 환경 설정 및 기본 경로 등록
# -----------------------------------------------------------------------

# [PATH 환경변수 기본 경로 명시]
# 크론탭(cron)이나 백그라운드 서비스처럼 비대화형(Non-interactive) 셸 환경에서
# 스크립트가 실행될 경우, PATH 환경변수가 빈약하여 pgrep, ss, awk 등의 
# 기본 명령어 위치를 찾지 못해 "command not found" 에러로 죽는 문제를 차단합니다.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# [로그 저장 경로 및 파일 설정]
# AGENT_LOG_DIR : 관제 로그와 애플리케이션 로그가 모이는 공통 디렉터리
# LOG_FILE      : ${MONITOR_LOG_FILE:-기본값} 구문을 통해 외부에서 지정한
#                 로그 파일 경로가 있으면 그것을 1순위로 쓰고, 없으면 기본 경로 사용
AGENT_LOG_DIR="/var/log/agent-app"
LOG_FILE="${MONITOR_LOG_FILE:-$AGENT_LOG_DIR/monitor.log}"

# [관제 대상 지정 및 임계값 설정]
PROCESS_NAME="agent-leak-app" # pgrep으로 찾을 대상 실행파일 명칭
PORT="15034"                   # 바인딩되어야 하는 필수 네트워크 포트
DEADLOCK_THRESHOLD=4          # CPU 사용률 0%가 연속 N회 지속될 때 데드락으로 판정할 기준값

# [데드락 카운터 상태 파일]
# 프로세스가 재시작되거나 다른 관제 스크립트 인스턴스와 충돌하는 것을 막기 위해
# 프로세스명을 파일명에 명시한 개별 상태 파일 생성
DEADLOCK_STATE_FILE="/tmp/monitor_deadlock_${PROCESS_NAME}.state"

# [로그 디렉터리 사전 점검 및 쓰기 권한 확인]
# mkdir -p : 디렉터리가 이미 존재하면 에러 없이 통과하고 없으면 자동 생성
# [ ! -w ] : 로그 디렉터리에 실제 쓰기 권한이 없는 권한 문제 발생 시
#            로그 유실을 막기 위해 표준 에러(>&2)로 알리고 즉시 실행 중단(exit 2)
mkdir -p "$AGENT_LOG_DIR" 2>/dev/null
if [ ! -w "$AGENT_LOG_DIR" ]; then
    echo "[FATAL] Log directory not writable: $AGENT_LOG_DIR" >&2
    exit 2
fi

# [애플리케이션 원본 로그 파일 경로 탐색]
# 환경에 따라 agent_app.log 또는 agent-leak-app.log 로 남을 수 있으므로
# 존재 여부를 1순위, 2순위로 체크하여 변수에 매핑
APP_LOG_FILE="$AGENT_LOG_DIR/agent_app.log"
[[ ! -f "$APP_LOG_FILE" ]] && [[ -f "$AGENT_LOG_DIR/agent-leak-app.log" ]] && APP_LOG_FILE="$AGENT_LOG_DIR/agent-leak-app.log"

# [현재 시각 및 경고 버퍼 초기화]
NOW=$(date "+%Y-%m-%d %H:%M:%S") # 타임스탬프 (YYYY-MM-DD HH:MM:SS)
WARN_MSG=""                      # 이번 주기 관측에서 발생한 경고 문구 모음 버퍼


# -----------------------------------------------------------------------
# [공용 유틸 함수] sanitize_int
# -----------------------------------------------------------------------
# 목적: 외부 파싱 문자열(/proc 파일, df 출력 등)에 섞여 들어올 수 있는
#       개행문자, 공백, 특수문자를 제거하여 pure 정수만 남깁니다.
# [ $a -gt $b ] 같은 산술 연산 시 "integer expression expected" 에러를 방지합니다.
sanitize_int() {
    local val
    # tr -cd '0-9' : 0~9 숫자를 제외(-c, complement)한 모든 문자를 삭제(-d)
    val=$(echo "${1:-}" | tr -cd '0-9')
    # 파싱 결과가 비어있으면 지정한 2번째 파라미터(기본값)를 반환
    echo "${val:-$2}"
}


# =======================================================================
# STEP 1. 프로세스 생존 점검 (Health Check)
# =======================================================================

# [함수] find_pid
# pgrep -n -f : -f 옵션으로 실행 커맨드라인 전체를 검색하여
#               리눅스 커널의 comm 15자 이름 잘림(truncate) 문제를 해결합니다.
#               -n 옵션으로 가장 최근에 생성된 자식 프로세스 PID 1개만 추출합니다.
find_pid() {
    local pid
    pid=$(pgrep -n -f "$PROCESS_NAME" 2>/dev/null | head -n 1 || true)
    if [ -z "$pid" ]; then
        # -f 검색이 너무 광범위할 경우를 대비해 comm 완전 일치(-x)도 백업으로 시도
        pid=$(pgrep -n -x "$PROCESS_NAME" 2>/dev/null | head -n 1 || true)
    fi
    echo "$pid"
}

# -----------------------------------------------------------------------
# [함수] log_not_running (APP_CPU:0.0% 추가로 포맷 규격 통일)
# -----------------------------------------------------------------------
log_not_running() {
    # 1. 관제 로그 파일의 맨 마지막 줄을 읽어와 이미 NOT_RUNNING으로 남았는지 확인
    local last_line
    last_line=$(tail -n 1 "$LOG_FILE" 2>/dev/null || true)

    # 2. 직전 로그가 이미 NOT_RUNNING 상태라면 중복 기록하지 않고 조용히 리턴
    if echo "$last_line" | grep -q "STATUS:NOT_RUNNING"; then
        return 0
    fi

    # 3. 최초 1회 사망 시에만 [CRITICAL] 사망 원인을 찾아 로그 파일에 1회 기록
    local last_critical
    last_critical=$(grep "\[CRITICAL\]" "$APP_LOG_FILE" 2>/dev/null | tail -n 1 \
        | awk -F'\[CRITICAL\] ' '{print $2}' | tr -d '\r')

    # APP_CPU:0.0% 를 추가하여 실행 중일 때의 관제 로그 규격과 동일하게 맞춤
    if [ -n "$last_critical" ]; then
        echo "[$NOW] PROCESS:${PROCESS_NAME} CPU:0.0% APP_CPU:0.0% MEM:0.0% DISK:0G FIREWALL:unknown STATUS:NOT_RUNNING [REASON: $last_critical]" >> "$LOG_FILE"
    else
        echo "[$NOW] PROCESS:${PROCESS_NAME} CPU:0.0% APP_CPU:0.0% MEM:0.0% DISK:0G FIREWALL:unknown STATUS:NOT_RUNNING [REASON: PID_NOT_FOUND]" >> "$LOG_FILE"
    fi

    # 데드락 상태 파일 정리
    rm -f "$DEADLOCK_STATE_FILE"
}

# 실제 PID 조회 실행
PID=$(find_pid)

# PID를 찾지 못했으면 프로세스가 사망한 것이므로 사망 로그 기록 후 즉시 종료(exit 1)
if [ -z "$PID" ]; then
    log_not_running
    exit 1
fi


# =======================================================================
# STEP 2. 네트워크 포트 바인딩 점검
# =======================================================================

# [함수] check_port
# ss -tuln : -t(tcp), -u(udp), -l(listening), -n(숫자 포트)
# grep -q ":$PORT " : 화면 출력 없이 포트 바인딩 여부만 확인.
#                    포트 번호 뒤에 공백을 붙여 150340 같은 유사 포트 오탐 방지.
check_port() {
    if ! ss -tuln 2>/dev/null | grep -q ":$PORT "; then
        echo "[WARNING: Port $PORT Down]"
    fi
}
PORT_WARN=$(check_port)
[ -n "$PORT_WARN" ] && WARN_MSG="$WARN_MSG $PORT_WARN"


# =======================================================================
# STEP 3. 방화벽(UFW) 상태 점검
# =======================================================================

# [함수] check_firewall
# sudo -n : 비대화형(non-interactive) 옵션을 부여하여 비밀번호 입력 요구로 인해
#           스크립트 전체가 대기(hang) 상태로 무한 멈춤에 빠지는 현상을 차단합니다.
check_firewall() {
    local status
    if sudo -n ufw status 2>/dev/null | grep -q "Status: active"; then
        status="active"
    elif command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet ufw 2>/dev/null; then
        status="active"
    else
        status="inactive"
    fi
    echo "$status"
}
FW_STATUS=$(check_firewall)
[ "$FW_STATUS" != "active" ] && WARN_MSG="$WARN_MSG [WARNING: UFW Inactive]"


# =======================================================================
# STEP 4. 동적 환경변수 로드 (프로세스 /proc/$PID/environ 최우선)
# =======================================================================
read_env_from_proc() {
    local key="$1" default="$2" val
    val=$(tr '\0' '\n' < "/proc/$PID/environ" 2>/dev/null | grep "^${key}=" | cut -d= -f2)
    echo "${val:-$default}"
}

# 1순위: 대상 프로세스($PID)가 실제 주입받아 구동 중인 /proc 환경변수
# 2순위: monitor.sh 실행 셸 환경변수
# 3순위: 디폴트 백업값 (256)
PROC_MEM_LIMIT=$(read_env_from_proc "MEMORY_LIMIT" "")
MEMORY_LIMIT="${PROC_MEM_LIMIT:-${MEMORY_LIMIT:-256}}"
MEMORY_LIMIT=$(sanitize_int "$MEMORY_LIMIT" 256)

PROC_CPU_LIMIT=$(read_env_from_proc "CPU_MAX_OCCUPY" "")
CPU_MAX_OCCUPY="${PROC_CPU_LIMIT:-${CPU_MAX_OCCUPY:-50}}"
CPU_MAX_OCCUPY=$(sanitize_int "$CPU_MAX_OCCUPY" 50)


# =======================================================================
# STEP 5. 자원 수집 (Pure OS RES/RSS 기반 관제)
# =======================================================================

# 1) CPU 사용률 (%) 수집
# ps -p "$PID" -o %cpu= : 지정한 PID의 CPU 점유율만 헤더 없이 출력
CPU_USAGE=$(ps -p "$PID" -o %cpu= 2>/dev/null | tr -d ' ')
CPU_USAGE="${CPU_USAGE:-0.0}" # 순간적 파싱 실패 시 기본값 0.0 보정

# [추가] 앱 내부 CpuWorker 부하 수치 파싱 (agent_app.log)
APP_CPU_LOAD=$(grep "\[CpuWorker\] Current Load:" "$APP_LOG_FILE" 2>/dev/null \
    | tail -n 1 | awk -F'Current Load: ' '{print $2}' | tr -d '%\r ')
APP_CPU_LOAD="${APP_CPU_LOAD:-0.0}"

# 2) 물리 메모리 RES/RSS (KB -> MB 변환) 수집
# rss= : Resident Set Size (top 명령어의 RES열과 동일한 OS 정식 물리 메모리 지표)
PS_RSS_KB=$(ps -p "$PID" -o rss= 2>/dev/null | tr -d ' ')
PS_RSS_KB="${PS_RSS_KB:-0}"
PS_RSS_MB=$((PS_RSS_KB / 1024)) # KB를 1024로 나누어 MB 정수로 환산

# 3) 메모리 점유율 퍼센트(%) 환산 연산
# Bash는 소수점 연산을 지원하지 않으므로 부동소수점 연산이 가능한 awk에 위임합니다.
# limit > 0 방어 코드로 0으로 나누는 에러(Division by Zero)를 차단합니다.
MEM_PCT=$(awk -v rss="$PS_RSS_MB" -v limit="$MEMORY_LIMIT" \
    'BEGIN { if (limit > 0) printf "%.1f", (rss / limit) * 100; else print "0.0" }')

# 4) 디스크 가용 용량 및 사용률 수집
DISK_AVAIL=$(df -h / | awk 'NR==2 {print $4}') # 루트 파티션의 사람이 읽기 쉬운 가용용량(예: 396G)
DISK_USED_PCT=$(df / | tail -1 | awk '{print $5}' | tr -d '%') # 사용률 숫자만 추출
DISK_USED_PCT=$(sanitize_int "$DISK_USED_PCT" 0)


# =======================================================================
# STEP 6. 데드락(Deadlock) 감지 및 스레드 상태 요약
# =======================================================================

# [함수] check_deadlock
# 프로세스는 살아있으나 CPU 사용률이 연속 N회(DEADLOCK_THRESHOLD) 0%를 기록하면
# 뮤텍스/락 대기(futex)로 인한 교착상태(Deadlock)로 판정합니다.
check_deadlock() {
    local prev_pid=0 prev_count=0 is_dead=0

    # 상태 파일에서 이전 관측 결과("PID:카운트") 로드
    if [ -f "$DEADLOCK_STATE_FILE" ]; then
        IFS=':' read -r prev_pid prev_count < "$DEADLOCK_STATE_FILE"
    fi

    # PID가 변경되었다면(재시작됨) 이전 카운트를 0으로 리셋
    if [ "$prev_pid" != "$PID" ]; then
        prev_count=0
    fi

    # CPU 점유율이 0%인지 부동소수점 비교 (awk 이용)
    if awk -v cpu="$CPU_USAGE" 'BEGIN { exit !(cpu == 0) }'; then
        prev_count=$((prev_count + 1))
    else
        prev_count=0 # CPU가 안 움직이다가 다시 움직이면 카운트 초기화
    fi

    # 최신 상태 기록
    echo "${PID}:${prev_count}" > "$DEADLOCK_STATE_FILE"

    # 최초 감지 시 1, 지속 상태 시 2, 정상 상태 시 0 반환
    if [ "$prev_count" -eq "$DEADLOCK_THRESHOLD" ]; then
        is_dead=1  # 최초 감지 시점 (1회만 로그에 CRITICAL 표기용)
    elif [ "$prev_count" -gt "$DEADLOCK_THRESHOLD" ]; then
        is_dead=2  # 데드락 지속 상태 (화면 출력용)
    fi
    echo "$is_dead"
}
IS_DEADLOCK=$(check_deadlock)

# 스레드 단위(-L) 조회 후 상위 3개 스레드의 커널 대기 상태(wchan) 요약
# futex 포함 시 -> LOCK_WAIT, R 상태 포함 시 -> RUNNING 으로 표기
THREAD_INFO=$(ps -L -p "$PID" -o lwp,stat,wchan:15 --sort=-pcpu --no-headers 2>/dev/null | head -n 3 | awk '{
    if ($3 ~ /futex/)   { printf "TID:%s(LOCK_WAIT) ", $1 }
    else if ($2 ~ /R/)  { printf "TID:%s(RUNNING) ", $1 }
    else                { printf "TID:%s(%s/%s) ", $1, $2, $3 }
}')


# =======================================================================
# STEP 7. 임계값 비교 및 실시간 경고 통보
# =======================================================================

# Bash 정수 비교(-gt)를 위해 소수점 잘라내기 정제 (${변수%.*})
APP_CPU_INT=$(sanitize_int "${APP_CPU_LOAD%.*}" 0)
MEM_INT=$(sanitize_int "${MEM_PCT%.*}" 0)

# 앱 내부 CPU 부하(APP_CPU_LOAD)가 임계값을 넘으면 경고 메시지 누적
[ "$APP_CPU_INT" -gt "$CPU_MAX_OCCUPY" ] && WARN_MSG="$WARN_MSG [WARNING: APP_CPU High (${APP_CPU_LOAD}% > ${CPU_MAX_OCCUPY}%)]"
[ "$MEM_INT" -gt 80 ] && WARN_MSG="$WARN_MSG [WARNING: MEM High (${MEM_PCT}% > 80%)]"
[ "$DISK_USED_PCT" -gt 80 ] && WARN_MSG="$WARN_MSG [WARNING: DISK High (${DISK_USED_PCT}% > 80%)]"


# =======================================================================
# STEP 8. 영구 로그 저장 (PDF 규격 단일 행 포맷 준수)
# =======================================================================

# 미션 규격 한 줄 요약 포맷 생성
SUMMARY_LINE="[$NOW] PROCESS:${PROCESS_NAME} CPU:${CPU_USAGE}% APP_CPU:${APP_CPU_LOAD}% MEM:${MEM_PCT}% DISK:${DISK_AVAIL} FIREWALL:${FW_STATUS}"

# append(>>) 리다이렉션으로 monitor.log 파일 맨 뒤에 한 줄 적재
# IS_DEADLOCK=1 (최초 1회 감지) 시에만 [CRITICAL] 라벨을 파일에 기재
if [ "$IS_DEADLOCK" -eq 1 ]; then
    echo "$SUMMARY_LINE [THREADS: ${THREAD_INFO}]$WARN_MSG [CRITICAL: DEADLOCK DETECTED]" >> "$LOG_FILE"
else
    echo "$SUMMARY_LINE$WARN_MSG" >> "$LOG_FILE"
fi


# =======================================================================
# STEP 9. 콘솔 디버깅용 화면 출력 (사람이 바로 확인하는 요약 UI)
# =======================================================================

echo "====== SYSTEM MONITOR RESULT ======"
echo "[HEALTH CHECK]"
echo "Checking process '$PROCESS_NAME'... [OK] (PID: $PID)"
echo "Checking port $PORT... $( [ -z "$PORT_WARN" ] && echo "[OK]" || echo "[FAIL]" )"
echo "Checking firewall(UFW)... [$FW_STATUS]"
echo "[RESOURCE MONITORING] (Pure OS RSS 관제)"
echo "Target Process CPU Usage : OS: ${CPU_USAGE}% / App: ${APP_CPU_LOAD}% (Limit: ${CPU_MAX_OCCUPY}%)"
echo "Target Process MEM Usage : ${MEM_PCT}% (OS_RSS: ${PS_RSS_MB}MB / Limit: ${MEMORY_LIMIT}MB)"
echo "DISK Free                : ${DISK_AVAIL} (Used: ${DISK_USED_PCT}%)"
echo "Active Threads           : ${THREAD_INFO:-None}"
if [ -n "$WARN_MSG" ]; then
    echo "[ALERTS] : $WARN_MSG"
fi
# -eq 1 을 -ge 1 로 변경하여 화면에는 데드락 동안 지속 표시되도록 보완
if [ "$IS_DEADLOCK" -ge 1 ]; then
    echo "[CRITICAL] DEADLOCK DETECTED (CPU stuck at 0% for ${DEADLOCK_THRESHOLD}+ cycles)"
fi
echo "[INFO] Log appended securely: $LOG_FILE"
echo "==================================="
