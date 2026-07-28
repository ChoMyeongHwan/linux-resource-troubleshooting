# 검증

## 1단계 검증: 시스템 시간대 및 계정/그룹 구성 체계 (`01_init_system.sh` 검증)

서버의 표준 시간대가 한국 시간(KST)으로 잘 나오는지, 그리고 다중 사용자 권한 모델이 설계대로 엮였는지 확인합니다.

```bash
# 1. 타임존이 KST(Asia/Seoul)로 나오는지 확인
date
# (출력 예시: Tue Jul 14 12:10:54 KST 2026)

# 2. 각 유저가 올바른 그룹에 배속되었는지 확인
id agent-admin
# (출력 예시: uid=... groups=...agent-common,agent-core)

id agent-dev
# (출력 예시: uid=... groups=...agent-common,agent-core)

id agent-test
# (출력 예시: uid=... groups=...agent-common) -> agent-core가 없어야 정상!
```

## 2단계 검증: SSH 포트 은닉 및 방화벽 정책 (`02_hardening_security.sh` 검증)

해커들의 포트 스캔을 방어하기 위해 SSH 포트가 변경되었는지, UFW 방화벽이 필요한 구멍만 열어두었는지 점검합니다.

```bash
# 1. SSH가 실제로 20022 포트에서 응답 대기 중인지 확인
sudo ss -tlnp | grep ssh
# (출력 예시: LISTEN 0 128 0.0.0.0:20022)

# 2. 방화벽(UFW)이 켜져 있고 포트가 정밀 개방되었는지 확인
sudo ufw status verbose
# (출력 예시: Status: active, 20022/tcp ALLOW IN, 15034/tcp ALLOW IN)
```

## 3단계 검증: 디렉터리 레이아웃 및 POSIX 확장 권한 (`03_storage_acl.sh` 검증)

에이전트 구동을 위한 필수 폴더들이 생성되었는지, 비밀키 내용이 올바른지, 그룹별 권한 격리(ACL)가 완벽한지 확인합니다.

```bash
# 1. 에이전트 폴더 트리가 잘 생성되었는지 확인
ls -la /home/agent-admin/agent-app
# (Expected: bin, api_keys, upload_files 폴더가 보여야 합니다.)

# 2. 비밀키 내용 검증
cat /home/agent-admin/agent-app/api_keys/secret.key
# (Expected: agent_api_key_test)

# 3. [핵심] 폴더별 ACL 확장 권한 설정 검증
# upload_files는 agent-common 그룹에 완전히 열려있어야 합니다.
getfacl /home/agent-admin/agent-app/upload_files
# (Expected: group:agent-common:rwx, default:group:agent-common:rwx)

# api_keys는 오직 agent-core만 볼 수 있고, 외부인(other)은 아예 막혀있어야 합니다.
getfacl /home/agent-admin/agent-app/api_keys
# (Expected: group:agent-core:rwx, default:group:agent-core:rwx, other::---)
```

## 4단계 검증: 로그 순환 및 크론탭 비밀번호 우회 정책 (`04_log_management.sh` 검증)

관제 로그 용량 제어 정책의 문법이 올바른지, 그리고 백그라운드 크론탭이 막히지 않도록 비밀번호 면제부(SUDOERS)가 발급되었는지 확인합니다.

```bash
# 1. logrotate 설정 문법 검사 (디버그 모드 작동)
sudo logrotate -d /etc/logrotate.d/agent-app
# (Expected: 에러 메시지가 없고 "considering log /var/log/agent-app/monitor.log" 문구가 보이면 성공)

# 2. agent-admin 유저가 ufw 명령을 내릴 때 비밀번호를 안 물어보는지 검증
# (agent-admin 계정으로 전환하여 실행해 봅니다.)
sudo su - agent-admin
sudo ufw status
# (Expected: 비밀번호 입력 창 없이 바로 방화벽 상태가 출력되면 성공!)
exit
```

## 5단계 검증: 가상 환경변수 및 매분 정각 스케줄링 (`05_agent_environment.sh` 검증)

에이전트 부팅에 필요한 8가지 환경변수가 잘 들어가 있는지, 그리고 매분 정각마다 우리 관제 스크립트를 깨워줄 크론탭이 등록되어 있는지 진단합니다. -> 현 과제에서는 생략함.

```bash
# 1. agent-admin 계정으로 전환합니다.
sudo su - agent-admin

# 2. 에이전트 환경변수가 정상 주입되었는지 검색
env | grep AGENT
# (Expected: AGENT_HOME, AGENT_PORT, AGENT_UPLOAD_DIR 등이 깔끔하게 출력되어야 합니다.)

env | grep _LIMIT
# (Expected: MEMORY_LIMIT=50 등의 Before 상태 값이 잘 출력되어야 합니다.)

# 3. 크론 스케줄러 등록 상태 검사
crontab -l
# (Expected: * * * * * /bin/bash -l -c '...' 라인이 보여야 합니다.)
```

## 💡 자주 하는 실수

- **`.bashrc` 반영 유무**: 스크립트를 다 돌린 후 `agent-admin` 계정으로 전환했을 때 환경변수가 빈 값으로 나온다면, 높은 확률로 가상머신 터미널을 재연결하지 않았거나 `source ~/.bashrc` 명령어를 누락한 것입니다.

- **파일 소유권 꼬임**: 간혹 `root` 권한으로 파일을 수정하다가 폴더 소유권이 `root:root`로 돌아가는 경우가 있습니다. 이 경우 `agent-admin` 계정에서 쓰기 작업 시 `Permission Denied` 에러가 발생하므로 `ls -la`로 소유권이 항상 `agent-admin`으로 되어있는지 꼼꼼히 확인해 주는 습관이 중요합니다.
