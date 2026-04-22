#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────
# OCI 설정 도우미 스크립트
# ~/.oci/config 파일 생성 및 검증
# ─────────────────────────────────────────────

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "============================================"
echo " Oracle Cloud OCI 설정 도우미"
echo "============================================"
echo ""

# ── Docker로 OCI CLI 실행 준비 ───────────────────
setup_docker_oci() {
    echo ">> Docker를 이용해 OCI CLI를 설정합니다."
    echo ""

    if ! command -v docker &>/dev/null; then
        echo "[ERROR] Docker가 설치되어 있지 않습니다."
        echo "        https://docs.docker.com/engine/install/ 에서 설치하세요."
        exit 1
    fi

    echo ">> OCI CLI 이미지를 Pull합니다 (처음 한 번만)..."
    docker pull ghcr.io/oracle/oci-cli:latest

    mkdir -p "$HOME/.oci"
    chmod 700 "$HOME/.oci"

    echo ""
    echo ">> OCI CLI 설정을 시작합니다."
    echo "   아래 정보를 미리 준비하세요:"
    echo "   1. Oracle Cloud Console → 우상단 프로필 → My profile"
    echo "   2. 좌측 메뉴 → API keys → Add API key"
    echo "   3. 'Generate API key pair' 선택 후 Private Key 다운로드"
    echo "   4. 다운로드한 .pem 파일을 ~/.oci/ 에 복사"
    echo "   5. 'Add' 클릭 후 표시되는 Configuration 내용 복사"
    echo ""
    read -r -p "준비되었으면 Enter를 누르세요..."
    echo ""

    docker run -it --rm \
        -v "$HOME/.oci:/oracle/.oci" \
        ghcr.io/oracle/oci-cli:latest \
        setup config

    echo ""
    echo ">> 설정이 완료되었습니다."
}

# ── 네이티브 OCI CLI로 설정 ──────────────────────
setup_native_oci() {
    echo ">> 네이티브 OCI CLI를 이용해 설정합니다."
    echo ""

    mkdir -p "$HOME/.oci"
    chmod 700 "$HOME/.oci"

    oci setup config

    echo ""
    echo ">> 설정이 완료되었습니다."
}

# ── OCI 설정 검증 ────────────────────────────────
validate_oci_config() {
    echo ""
    echo ">> OCI 연결을 검증합니다..."

    local output
    if command -v oci &>/dev/null; then
        output=$(oci iam region list 2>&1) && result=0 || result=$?
    else
        output=$(docker run --rm \
            -v "$HOME/.oci:/oracle/.oci" \
            ghcr.io/oracle/oci-cli:latest \
            iam region list 2>&1) && result=0 || result=$?
    fi

    if [[ $result -eq 0 ]]; then
        echo "✅ OCI 연결 성공!"
        return 0
    else
        echo "❌ OCI 연결 실패:"
        echo "$output"
        return 1
    fi
}

# ── .env 파일 생성 도우미 ────────────────────────
create_env_file() {
    local env_file="${SCRIPT_DIR}/.env"

    if [[ -f "$env_file" ]]; then
        read -r -p ".env 파일이 이미 있습니다. 덮어쓰겠습니까? (y/N): " overwrite
        if [[ "${overwrite,,}" != "y" ]]; then
            echo ">> .env 파일을 유지합니다."
            return
        fi
    fi

    echo ""
    echo ">> .env 파일을 생성합니다."
    echo "   (모르는 값은 Enter로 넘기고 나중에 직접 수정하세요)"
    echo ""

    read -r -p "TENANCY_ID (ocid1.tenancy.oc1..): " tenancy_id
    read -r -p "USER_ID (ocid1.user.oc1..): " user_id
    read -r -p "FINGERPRINT (xx:xx:xx:...): " fingerprint
    read -r -p "REGION (예: ap-chuncheon-1): " region
    read -r -p "IMAGE_ID (ocid1.image.oc1..): " image_id
    read -r -p "SUBNET_ID (ocid1.subnet.oc1..): " subnet_id
    read -r -p "AVAILABILITY_DOMAIN (예: xxxx:AP-CHUNCHEON-1-AD-1): " availability_domain
    read -r -p "SSH 공개키 경로 (기본값: $HOME/.ssh/id_rsa.pub): " ssh_key_path
    ssh_key_path="${ssh_key_path:-$HOME/.ssh/id_rsa.pub}"

    read -r -p "인스턴스 이름 (기본값: oracle-arm-free): " instance_name
    instance_name="${instance_name:-oracle-arm-free}"

    read -r -p "재시도 간격 초 (기본값: 1800): " retry_interval
    retry_interval="${retry_interval:-1800}"

    read -r -p "Discord Webhook URL (없으면 Enter): " discord_webhook
    read -r -p "Discord User ID (없으면 Enter): " discord_user_id

    cat > "$env_file" <<EOF
# Oracle Cloud Configuration
TENANCY_ID="${tenancy_id}"
USER_ID="${user_id}"
FINGERPRINT="${fingerprint}"
PRIVATE_KEY_PATH="\$HOME/.oci/oci_api_key.pem"
REGION="${region}"

IMAGE_ID="${image_id}"
SUBNET_ID="${subnet_id}"
AVAILABILITY_DOMAIN="${availability_domain}"

PATH_TO_PUBLIC_SSH_KEY="${ssh_key_path}"

INSTANCE_NAME="${instance_name}"
OCPUS=4
MEMORY_GB=24
BOOT_VOLUME_GB=150

RETRY_INTERVAL=${retry_interval}

DISCORD_WEBHOOK_URL="${discord_webhook}"
DISCORD_USER_ID="${discord_user_id}"
EOF

    echo ""
    echo "✅ .env 파일이 생성되었습니다: $env_file"
}

# ── SSH 키 생성 도우미 ───────────────────────────
ensure_ssh_key() {
    if [[ ! -f "$HOME/.ssh/id_rsa.pub" ]]; then
        echo ""
        echo ">> SSH 키가 없습니다. 새로 생성합니다..."
        mkdir -p "$HOME/.ssh"
        chmod 700 "$HOME/.ssh"
        ssh-keygen -t rsa -b 4096 -f "$HOME/.ssh/id_rsa" -N ""
        echo "✅ SSH 키 생성 완료: $HOME/.ssh/id_rsa.pub"
    else
        echo "✅ SSH 키 확인됨: $HOME/.ssh/id_rsa.pub"
    fi
}

# ── 메인 ────────────────────────────────────────
echo "어떤 방식으로 설정하시겠습니까?"
echo "  1) Docker로 OCI CLI 사용 (OCI CLI 미설치 시)"
echo "  2) 네이티브 OCI CLI 사용 (이미 설치된 경우)"
echo "  3) OCI 연결만 검증"
echo "  4) .env 파일만 생성/수정"
echo "  5) SSH 키 확인/생성"
echo ""
read -r -p "선택 (1-5): " choice

case "$choice" in
    1) setup_docker_oci ;;
    2) setup_native_oci ;;
    3) validate_oci_config ;;
    4) create_env_file ;;
    5) ensure_ssh_key ;;
    *) echo "[ERROR] 잘못된 선택입니다."; exit 1 ;;
esac

echo ""
echo "============================================"
echo " 다음 단계"
echo "============================================"
echo " 1. .env 파일을 설정했다면:"
echo "    chmod +x create-instance.sh"
echo "    ./create-instance.sh"
echo ""
echo " 2. 백그라운드로 실행하려면:"
echo "    nohup ./create-instance.sh > instance.log 2>&1 &"
echo "    tail -f instance.log"
echo "============================================"
