#!/bin/bash
# =======================================================================
# Step 5: Global Environment Injection & Cron Scheduler Binding
# =======================================================================
set -e

echo "================================================================"
echo "[Step 5] Synchronizing runtime environment variables and cron engine..."
echo "================================================================"

TARGET_USER="agent-admin"
AGENT_HOME="/home/${TARGET_USER}/agent-app"
USER_BASHRC="/home/${TARGET_USER}/.bashrc"

# [1. 중복 방지 기반 환경변수 영구 주입] 에이전트 구동 필수 경로 및 최초 Before(장애 상태) 유도 환경변수를 세팅합니다.
if ! grep -q "AGENT_ENVIRONMENT_VARIABLES" "$USER_BASHRC"; then
    echo "[Action] Appending agent runtime flags into .bashrc configuration..."
    cat << 'EOF' >> "$USER_BASHRC"

# ==========================================
# AGENT ENVIRONMENT VARIABLES (B1-1 / B1-2)
# ==========================================
export AGENT_HOME=/home/agent-admin/agent-app
export AGENT_PORT=15034
export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files
export AGENT_KEY_PATH=$AGENT_HOME/api_keys
export AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=50            # [Before] 최초 OOM 유도를 위해 초기 제한을 50MB로 지정
export CPU_MAX_OCCUPY=10          # CPU 과점유 방지를 위해 10%로 지정
export MULTI_THREAD_ENABLE=false  # 멀티스레드 비활성화
EOF
fi

# B1-2 과제에서는 해당 단계 생략
# # [2. 크론탭 스케줄 엔진 등록] 매분 정각마다 백그라운드에서 환경변수를 로드한 뒤 monitor.sh 관제 스크립트를 깨우는 규칙입니다.
# echo "[Action] Registering monitor.sh routine to system cron engine..."
# CRON_JOB="* * * * * /bin/bash -l -c '$AGENT_HOME/bin/monitor.sh'"
# (crontab -u "${TARGET_USER}" -l 2>/dev/null | grep -v "monitor.sh" ; echo "$CRON_JOB") | crontab -u "${TARGET_USER}" -

# # [3. 등록 결과 실시간 검증 검사]
# echo ">> Verified Registered Cron Tasks for ${TARGET_USER} <<"
# crontab -u "${TARGET_USER}" -l || echo "No cron job registered yet."

echo "================================================================"
echo "🎉 [Success] All 5 independent infrastructure build steps are perfectly established!"
echo "💡 Please run 'source ~/.bashrc' as '${TARGET_USER}' to initialize variables."
echo "================================================================"
