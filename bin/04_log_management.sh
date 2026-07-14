#!/bin/bash
# =======================================================================
# Step 4: Logrotate System Deployment & Automation Bypass
# =======================================================================
set -e

echo "================================================================"
echo "[Step 4] Enforcing log capacity policy and password bypass rules..."
echo "================================================================"

TARGET_USER="agent-admin"
AGENT_HOME="/home/${TARGET_USER}/agent-app"
LOGROTATE_CONF="/etc/logrotate.d/agent-app"

# [1. Logrotate 순환 정책 주입] 로그 파일이 10MB에 도달하면 압축(.gz)을 수행하고 최대 10개까지만 보관합니다.
echo "[Action] Creating system logrotate configuration block..."
cat << 'EOF' > "$LOGROTATE_CONF"
/var/log/agent-app/monitor.log {
    su agent-admin agent-core
    size 10M
    rotate 10
    compress
    missingok
    notifempty
    create 640 agent-admin agent-core
}
EOF
chmod 0644 "$LOGROTATE_CONF"

# [2. monitor.sh 사전 권한 단속] 혹시 기작성된 파일이 있다면 개발자 소유와 실행 권한(750)으로 리세팅합니다.
if [ -f "$AGENT_HOME/bin/monitor.sh" ]; then
    echo "[Action] Found pre-existing monitor.sh script. Adjusting permissions..."
    chown agent-dev:agent-core "$AGENT_HOME/bin/monitor.sh"
    chmod 750 "$AGENT_HOME/bin/monitor.sh"
fi

# [3. 백그라운드 블로킹 예방] 크론 스케줄러가 방화벽 상태를 확인할 때 패스워드 검증 없이 즉시 실행(NOPASSWD)되도록 면제부를 발급합니다.
echo "[Action] Injecting sudoers exemption rule for firewall packet inspections..."
SUDOERS_FILE="/etc/sudoers.d/agent_monitoring"
echo "${TARGET_USER} ALL=(ALL) NOPASSWD: /usr/sbin/ufw" > "$SUDOERS_FILE"
chmod 0440 "$SUDOERS_FILE"

echo "[Success] Step 4 process completely finished."
echo "================================================================"
