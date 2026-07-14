#!/bin/bash
# =======================================================================
# Step 1: System Timezone & Account Matrix Initialization
# =======================================================================
set -e

echo "================================================================"
echo "[Step 1] Initializing system timezone and creating user accounts..."
echo "================================================================"

# [0. 타임존 설정] 로그 타임스탬프 왜곡을 방지하기 위해 한국 표준시(KST)로 정렬합니다.
echo "[Action] Configuring system timezone to Asia/Seoul (KST)..."
timedatectl set-timezone Asia/Seoul

# [1. 보안 그룹 생성] 최소 권한 정책을 위해 공통 그룹과 핵심 보안 그룹을 분리합니다.
echo "[Action] Generating security groups..."
getent group agent-common >/dev/null || groupadd agent-common
getent group agent-core >/dev/null || groupadd agent-core

# [2. 메인 운영 계정 생성] 미션을 실행하고 에이전트를 가동할 본체 계정입니다.
TARGET_USER="agent-admin"
if ! id "${TARGET_USER}" &>/dev/null; then
    useradd -m -s /bin/bash "${TARGET_USER}"
    echo "${TARGET_USER}:agent123!" | chpasswd &>/dev/null || true
    echo " -> User '${TARGET_USER}' created successfully."
fi

# [3. 개발자 계정 생성] 관제 스크립트를 작성하고 시스템을 감시할 개발자 계정입니다.
if ! id "agent-dev" &>/dev/null; then
    useradd -m -s /bin/bash agent-dev
    echo " -> User 'agent-dev' created successfully."
fi

# [4. 테스터 계정 생성] QA를 진행하되 보안 자원에는 접근하지 못하는 계정입니다.
if ! id "agent-test" &>/dev/null; then
    useradd -m -s /bin/bash agent-test
    echo " -> User 'agent-test' created successfully."
fi

# [5. 그룹 바인딩] 각 사용자 계정의 역할에 맞는 권한 그룹을 할당합니다.
echo "[Action] Binding users to respective security groups..."
usermod -aG agent-common,agent-core "${TARGET_USER}"
usermod -aG agent-common,agent-core agent-dev
usermod -aG agent-common agent-test

echo "[Success] Step 1 process completely finished."
echo "================================================================"
