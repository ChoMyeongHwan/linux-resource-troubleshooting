#!/bin/bash
# =======================================================================
# Step 3: AGENT Directory Layout & Advanced ACL Binding
# =======================================================================
set -e

echo "================================================================"
echo "[Step 3] Building directory layout and assigning POSIX ACLs..."
echo "================================================================"

TARGET_USER="agent-admin"
AGENT_HOME="/home/${TARGET_USER}/agent-app"

# [1. ACL 유틸리티 검사] 확장 권한 관리를 담당하는 커널 제어 패키지를 확보합니다.
if ! command -v setfacl &>/dev/null; then
    echo "[Action] Installing POSIX ACL package..."
    apt-get update -qq && apt-get install -y acl -qq
fi

# [2. 인프라 디렉터리 일괄 생성] 업로드 공간, 비밀키 공간, 실행 파일 공간, 시스템 로그 공간을 개설합니다.
echo "[Action] Creating base directories for the agent application..."
mkdir -p "$AGENT_HOME/upload_files" "$AGENT_HOME/api_keys" "$AGENT_HOME/bin"
mkdir -p "/var/log/agent-app"

# [3. 인증용 비밀키 더블 패키징] 명세 규격 상의 미세한 파일명 불일치를 상쇄하기 위해 두 버전 모두 생성합니다.
echo "[Action] Generating api authentication token keys..."
echo "agent_api_key_test" > "$AGENT_HOME/api_keys/secret.key"
echo "agent_api_key_test" > "$AGENT_HOME/api_keys/t_secret.key"

# [4. 소유권 기본 정렬] 전체 파일의 메인 마스터를 agent-admin으로 통일합니다.
chown -R "${TARGET_USER}:${TARGET_USER}" "$AGENT_HOME"
chown -R "${TARGET_USER}:${TARGET_USER}" "/var/log/agent-app"
chmod 750 "$AGENT_HOME"

# [5. 공유 공간 ACL 설정] upload_files는 공통 그룹(agent-common) 누구나 자유롭게 읽고 쓰며 미래 파일도 권한을 상속받게 합니다.
echo "[Action] Applying shared ACL permissions on upload_files directory..."
setfacl -b "$AGENT_HOME/upload_files"
setfacl -m g:agent-common:rwx "$AGENT_HOME/upload_files"
setfacl -d -m g:agent-common:rwx "$AGENT_HOME/upload_files"
chmod 770 "$AGENT_HOME/upload_files"

# [6. 보안 구역 ACL 설정] api_keys와 시스템 로그 폴더는 오직 핵심 운영진(agent-core)만 제어권을 주고 외부인은 완전 차단합니다.
echo "[Action] Isolating api_keys and system log paths via core ACL matrix..."
setfacl -b "$AGENT_HOME/api_keys"
setfacl -m g:agent-core:rwx "$AGENT_HOME/api_keys"
setfacl -d -m g:agent-core:rwx "$AGENT_HOME/api_keys"
setfacl -m o::- "$AGENT_HOME/api_keys"
chmod 770 "$AGENT_HOME/api_keys"

setfacl -b "/var/log/agent-app"
setfacl -m g:agent-core:rwx "/var/log/agent-app"
setfacl -d -m g:agent-core:rwx "/var/log/agent-app"
chmod 770 "/var/log/agent-app"

# [7. 비밀키 파일 권한 최종 잠금] 소유자와 그룹 멤버만 다룰 수 있게 엄격히 잠급니다 (rw-rw----).
chown -R "${TARGET_USER}:agent-core" "$AGENT_HOME/api_keys"
chmod 660 "$AGENT_HOME/api_keys/"*

echo "[Success] Step 3 process completely finished."
echo "================================================================"
