#!/bin/bash
# =======================================================================
# 파일명: master_setup.sh
# 목적: 분리된 5개의 인프라/보안/환경 구축 모듈 스크립트를 순차적 일괄 실행
# 실행 방법: sudo bash ./master_setup.sh
# =======================================================================

# [안전 장치] 실행 중 하위 스크립트 중 하나라도 에러가 나면 파이프라인 전체를 즉시 중단합니다.
set -e

# [방어 코드] 시스템 설정을 건드리므로 반드시 관리자(sudo) 권한으로 실행하도록 통제합니다.
if [ "$EUID" -ne 0 ]; then
    echo "================================================================"
    echo "❌ [Error] This master script must be run with sudo privileges!"
    echo "👉 Please run: sudo bash $0"
    echo "================================================================"
    exit 1
fi

echo "================================================================"
echo "🚀 [Master] Starting Infrastructure Automated Pipeline..."
echo "================================================================"

# 실행할 하위 스크립트 목록을 배열(Array)에 실무 순서대로 적재합니다.
SCRIPT_PIPELINE=(
    "01_init_system.sh"
    "02_hardening_security.sh"
    "03_storage_acl.sh"
    "04_log_management.sh"
    "05_agent_environment.sh"
)

# 배열에 등록된 스크립트를 1번부터 5번까지 반복문(Loop)을 돌며 사냥합니다.
for RUN_SCRIPT in "${SCRIPT_PIPELINE[@]}"; do
    # 현재 실행할 파일이 디렉터리에 실존하는지 철저히 사전 검사합니다.
    if [ -f "./${RUN_SCRIPT}" ]; then
        echo "--------------------------------------------------------"
        echo "🏃 [Pipeline] Executing Module: ${RUN_SCRIPT}"
        echo "--------------------------------------------------------"
        
        # [치트키 반영] 파일 자체에 실행 권한이 없어도 bash 인터프리터로 즉시 강제 실행합니다.
        # 부모의 sudo 권한이 자식 스크립트에게 그대로 상속되어 매끄럽게 실행됩니다.
        bash "./${RUN_SCRIPT}"
    else
        # 만약 파일이 하나라도 유실되었다면 시스템 꼬임을 방지하고자 즉시 셧다운합니다.
        echo "❌ [Pipeline Error] Required module file missing: ./${RUN_SCRIPT}"
        exit 1
    fi
done

echo "================================================================"
echo "🎉 [Success] Master infrastructure pipeline completely finished!"
echo "💡 Final step instructions:"
echo "   1) Switch to admin user : sudo su - agent-admin"
echo "   2) Reload environment   : source ~/.bashrc"
echo "================================================================"
