#!/bin/bash
# =======================================================================
# Step 2: SSH Hardening & UFW Firewall Configuration
# =======================================================================
set -e

echo "================================================================"
echo "[Step 2] Hardening SSH access and deploying UFW firewall..."
echo "================================================================"

SSHD_CONFIG="/etc/ssh/sshd_config"

# -----------------------------------------------------------------------
# [방어 코드] SSH 설정 파일이 없으면 openssh-server 패키지를 자동 설치합니다.
# -----------------------------------------------------------------------
if [ ! -f "$SSHD_CONFIG" ]; then
    echo "[Action] SSH configuration not found. Installing openssh-server package..."
    # 패키지 목록을 최신화하고, 묻지도 따지지도 않고(-y) 조용히(-qq) 설치합니다.
    apt-get update -qq && apt-get install -y openssh-server -qq
    echo " -> openssh-server has been installed successfully."
fi

# [1. SSH 백업 및 포트 변경] 무차별 대입 공격을 막기 위해 22번 포트를 20022로 변경합니다.
echo "[Action] Modifying SSH port to 20022 and blocking remote root access..."
cp "$SSHD_CONFIG" "${SSHD_CONFIG}.bak"
sed -i 's/^#\?Port .*/Port 20022/' "$SSHD_CONFIG"
sed -i 's/^#\?PermitRootLogin .*/PermitRootLogin no/' "$SSHD_CONFIG"

# [2. 패스워드 인증 허용] 교육 환경의 편의성을 위해 암호 기반 로그인을 명시적으로 허용합니다.
if grep -q "^#\?PasswordAuthentication" "$SSHD_CONFIG"; then
    sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' "$SSHD_CONFIG"
else
    echo "PasswordAuthentication yes" >> "$SSHD_CONFIG"
fi

# [3. Ubuntu 독립형 SSH 데몬 전환] 소켓 기반 제어를 해제하고 전통적인 독립형 ssh 서비스로 리스타트합니다.
echo "[Action] Restarting standalone SSH daemon process..."
systemctl stop ssh.socket || true
systemctl disable ssh.socket || true
systemctl enable ssh
systemctl restart ssh

# -----------------------------------------------------------------------
# [방어 코드] UFW 방화벽 도구가 설치되어 있지 않으면 자동 설치합니다.
# -----------------------------------------------------------------------
# command -v 명령어는 특정 프로그램이 시스템에 설치되어 있는지 체크해 줍니다.
if ! command -v ufw &>/dev/null; then
    echo "[Action] UFW firewall utility not found. Installing ufw..."
    # 묻지도 따지지도 않고(-y) 조용하게(-qq) ufw를 설치합니다.
    apt-get update -qq && apt-get install -y ufw -qq
    echo " -> UFW has been installed successfully."
fi

# [4. UFW 방화벽 초기화 및 폐쇄 정책] 들어오는 모든 접근을 기본적으로 전부 차단합니다.
echo "[Action] Resetting UFW rules and enforcing default incoming deny policy..."
ufw --force reset
ufw default deny incoming  

# [5. 필수 서비스 포트 개방] 안전 통로(20022)와 앱 바인딩 통로(15034)만 정밀 개방합니다.
echo "[Action] Opening port 20022 (SSH) and port 15034 (Application)..."
ufw allow 20022/tcp comment 'Secure SSH Port'
ufw allow 15034/tcp comment 'Application Binding Port'
ufw --force enable

echo "[Success] Step 2 process completely finished."
echo "================================================================"
