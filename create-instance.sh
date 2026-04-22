#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
LOG_DIR="${SCRIPT_DIR}/logs"
PID_FILE="${SCRIPT_DIR}/.pid"

# ── Argument parsing ──────────────────────────────────────────────────────────
LANG_CODE="en"
RUN_BACKGROUND=false

for arg in "$@"; do
    case "$arg" in
        --lang=ko) LANG_CODE="ko" ;;
        --lang=en) LANG_CODE="en" ;;
        --background) RUN_BACKGROUND=true ;;
        *)
            echo "[ERROR] Unknown argument: $arg"
            echo "Usage: $0 [--lang=en|ko] [--background]"
            exit 1
            ;;
    esac
done

# ── i18n ──────────────────────────────────────────────────────────────────────
msg() {
    local key="$1"
    shift
    local en ko

    case "$key" in
        already_running)
            en="Already running. (PID: $1)"; ko="이미 실행 중입니다. (PID: $1)" ;;
        already_running_log)
            en="       Log:  $1";            ko="       로그:  $1" ;;
        already_running_stop)
            en="       Stop: kill $1";       ko="       중지:  kill $1" ;;
        bg_starting)
            en="Starting in background.";    ko="백그라운드로 시작합니다." ;;
        bg_log)
            en="       Log:  $1";            ko="       로그: $1" ;;
        bg_stop)
            en="       Stop: kill \$(cat $1)"; ko="       중지: kill \$(cat $1)" ;;
        bg_pid)
            en="PID: $1";                    ko="PID: $1" ;;
        err_no_env)
            en="'.env' file not found. Copy .env.example and fill in your values:
        cp .env.example .env"
            ko="'.env' 파일이 없습니다. .env.example을 복사하여 값을 채워주세요:
        cp .env.example .env" ;;
        err_missing_var)
            en="Required variable '$1' is not set in .env"
            ko="필수 환경변수 '$1'이 .env에 설정되지 않았습니다." ;;
        err_no_ssh_key)
            en="SSH public key not found: $1"
            ko="SSH 공개키 파일을 찾을 수 없습니다: $1" ;;
        err_no_oci_config)
            en="OCI config not found: $1
        Run: oci setup config"
            ko="OCI 설정 파일이 없습니다: $1
        실행: oci setup config" ;;
        err_no_cli)
            en="Neither OCI CLI nor Docker is available.
        Install OCI CLI: https://docs.oracle.com/en-us/iaas/Content/API/SDKDocs/cliinstall.htm
        Install Docker:  https://docs.docker.com/engine/install/"
            ko="OCI CLI 또는 Docker가 필요합니다.
        OCI CLI 설치: https://docs.oracle.com/en-us/iaas/Content/API/SDKDocs/cliinstall.htm
        Docker 설치:  https://docs.docker.com/engine/install/" ;;
        err_unknown_arg)
            en="Unknown argument: $1
Usage: $0 [--lang=en|ko] [--background]"
            ko="알 수 없는 인수: $1
사용법: $0 [--lang=en|ko] [--background]" ;;
        header_title)
            en=" Oracle Cloud Instance Auto Generator"
            ko=" Oracle Cloud 인스턴스 자동 생성" ;;
        header_name)
            en=" Instance name: "; ko=" 인스턴스 이름:" ;;
        header_shape)
            en=" Shape:         "; ko=" Shape:         " ;;
        header_ocpu)
            en=" OCPU:          "; ko=" OCPU:          " ;;
        header_mem)
            en=" Memory:        "; ko=" 메모리:        " ;;
        header_vol)
            en=" Boot volume:   "; ko=" 부트 볼륨:     " ;;
        header_ip)
            en=" Public IP:     "; ko=" 퍼블릭 IP:     " ;;
        header_ad)
            en=" Avail. domain: "; ko=" 가용성 도메인: " ;;
        header_interval)
            en=" Retry interval:"; ko=" 재시도 간격:   " ;;
        header_cli)
            en=" OCI CLI:       "; ko=" OCI CLI:       " ;;
        header_discord)
            en=" Discord:       "; ko=" Discord 알림:  " ;;
        cli_docker)
            en="Docker ($1)"; ko="Docker ($1)" ;;
        cli_native)
            en="native"; ko="네이티브" ;;
        discord_enabled)
            en="enabled"; ko="활성화" ;;
        discord_disabled)
            en="disabled"; ko="비활성화" ;;
        notify_started)
            en="Instance auto-creation started"
            ko="인스턴스 자동 생성 시작" ;;
        attempt)
            en="-- Attempt #$1 --"
            ko="-- 시도 #$1 --" ;;
        success)
            en="Instance created successfully! ID: $1"
            ko="인스턴스 생성 성공! ID: $1" ;;
        out_of_capacity)
            en="Out of capacity — retrying in ${1}s (attempt #$2)"
            ko="용량 부족 → ${1}초 후 재시도 (시도 #$2)" ;;
        limit_exceeded)
            en="Limit exceeded — instance already exists or free tier quota reached"
            ko="한도 초과 — 이미 인스턴스가 존재하거나 무료 한도를 초과했습니다" ;;
        auth_failed)
            en="Authentication failed — check your OCI config"
            ko="인증 실패 — OCI 설정을 확인하세요" ;;
        unknown_error)
            en="Unknown error — retrying in ${1}s (attempt #$2)"
            ko="알 수 없는 오류 → ${1}초 후 재시도 (시도 #$2)" ;;
        waiting)
            en="Waiting ${1}s..."; ko="${1}초 대기 중..." ;;
    esac

    if [[ "$LANG_CODE" == "ko" ]]; then
        echo "$ko"
    else
        echo "$en"
    fi
}

# ── Background execution ──────────────────────────────────────────────────────
if $RUN_BACKGROUND && [[ "${_BACKGROUND_CHILD:-0}" != "1" ]]; then
    if [[ -f "$PID_FILE" ]]; then
        OLD_PID=$(cat "$PID_FILE")
        if kill -0 "$OLD_PID" 2>/dev/null; then
            echo "[INFO] $(msg already_running "$OLD_PID")"
            echo "$(msg already_running_log "${LOG_DIR}/$(date '+%Y-%m-%d').log")"
            echo "$(msg already_running_stop "$OLD_PID")"
            exit 0
        fi
    fi

    mkdir -p "$LOG_DIR"
    LOG_FILE="${LOG_DIR}/$(date '+%Y-%m-%d').log"
    echo "[INFO] $(msg bg_starting)"
    echo "$(msg bg_log "$LOG_FILE")"
    echo "$(msg bg_stop "$PID_FILE")"
    _BACKGROUND_CHILD=1 nohup "$0" "$@" >> "$LOG_FILE" 2>&1 &
    echo $! > "$PID_FILE"
    echo "[INFO] $(msg bg_pid "$(cat "$PID_FILE")")"
    exit 0
fi

# ── Load .env ─────────────────────────────────────────────────────────────────
if [[ ! -f "$ENV_FILE" ]]; then
    echo "[ERROR] $(msg err_no_env)"
    exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

# ── Validate required variables ───────────────────────────────────────────────
required_vars=(TENANCY_ID IMAGE_ID SUBNET_ID AVAILABILITY_DOMAIN PATH_TO_PUBLIC_SSH_KEY)
for var in "${required_vars[@]}"; do
    if [[ -z "${!var:-}" ]]; then
        echo "[ERROR] $(msg err_missing_var "$var")"
        exit 1
    fi
done

# ── Resolve defaults ──────────────────────────────────────────────────────────
INSTANCE_NAME="${INSTANCE_NAME:-multipurpose-instance}"
SHAPE="${SHAPE:-VM.Standard.A1.Flex}"
OCPUS="${OCPUS:-4}"
MEMORY_GB="${MEMORY_GB:-24}"
BOOT_VOLUME_GB="${BOOT_VOLUME_GB:-200}"
ASSIGN_PUBLIC_IP="${ASSIGN_PUBLIC_IP:-true}"
RETRY_INTERVAL="${RETRY_INTERVAL:-600}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR:-$HOME/.oci}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR/#\$HOME/$HOME}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR/#~/$HOME}"
OCI_DOCKER_IMAGE="${OCI_DOCKER_IMAGE:-ghcr.io/oracle/oci-cli:latest}"
DISCORD_WEBHOOK_URL="${DISCORD_WEBHOOK_URL:-}"
DISCORD_USER_ID="${DISCORD_USER_ID:-}"

# ── Resolve SSH key path ──────────────────────────────────────────────────────
PATH_TO_PUBLIC_SSH_KEY="${PATH_TO_PUBLIC_SSH_KEY/#\$HOME/$HOME}"
PATH_TO_PUBLIC_SSH_KEY="${PATH_TO_PUBLIC_SSH_KEY/#~/$HOME}"

if [[ ! -f "$PATH_TO_PUBLIC_SSH_KEY" ]]; then
    echo "[ERROR] $(msg err_no_ssh_key "$PATH_TO_PUBLIC_SSH_KEY")"
    exit 1
fi

# ── Verify OCI config ─────────────────────────────────────────────────────────
if [[ ! -f "${OCI_CONFIG_DIR}/config" ]]; then
    echo "[ERROR] $(msg err_no_oci_config "${OCI_CONFIG_DIR}/config")"
    exit 1
fi

# ── Determine OCI CLI execution method ────────────────────────────────────────
use_docker=false

if command -v oci &>/dev/null; then
    : # use native oci
elif command -v docker &>/dev/null; then
    use_docker=true
else
    echo "[ERROR] $(msg err_no_cli)"
    exit 1
fi

# ── Discord notification ──────────────────────────────────────────────────────
# Usage: notify "message" "emoji" ["detail"]
notify() {
    local message="$1"
    local emoji="${2:-}"
    local detail="${3:-}"
    local full_message="${emoji:+${emoji} }${message}"

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $full_message"
    [[ -n "$detail" ]] && echo "$detail"

    if [[ -n "$DISCORD_WEBHOOK_URL" ]]; then
        local mention=""
        [[ -n "$DISCORD_USER_ID" ]] && mention="<@${DISCORD_USER_ID}> "

        local content="${mention}${full_message}"
        if [[ -n "$detail" ]]; then
            local escaped_detail
            escaped_detail=$(echo "$detail" | head -c 1800 | python3 -c "
import sys, json
print(json.dumps(sys.stdin.read())[1:-1])
" 2>/dev/null || echo "$detail" | head -c 500 | sed 's/\\/\\\\/g; s/"/\\"/g; s/$/\\n/g' | tr -d '\n')
            content="${content}\n\`\`\`\n${escaped_detail}\n\`\`\`"
        fi

        curl -s -o /dev/null -X POST "$DISCORD_WEBHOOK_URL" \
            -H "Content-Type: application/json" \
            -d "{\"content\": \"${content}\"}" || true
    fi
}

# ── OCI CLI wrapper ───────────────────────────────────────────────────────────
run_oci() {
    if $use_docker; then
        docker run --rm \
            -v "${OCI_CONFIG_DIR}:/oracle/.oci" \
            -v "$PATH_TO_PUBLIC_SSH_KEY:/tmp/ssh_key.pub:ro" \
            "$OCI_DOCKER_IMAGE" \
            "$@"
    else
        oci "$@"
    fi
}

# ── Instance launch ───────────────────────────────────────────────────────────
try_create_instance() {
    local ssh_key_path
    ssh_key_path="$( $use_docker && echo '/tmp/ssh_key.pub' || echo "$PATH_TO_PUBLIC_SSH_KEY" )"

    run_oci compute instance launch \
        --no-retry \
        --availability-domain "$AVAILABILITY_DOMAIN" \
        --compartment-id "$TENANCY_ID" \
        --shape "$SHAPE" \
        --shape-config "{\"ocpus\": ${OCPUS}, \"memoryInGBs\": ${MEMORY_GB}}" \
        --display-name "$INSTANCE_NAME" \
        --image-id "$IMAGE_ID" \
        --subnet-id "$SUBNET_ID" \
        --assign-public-ip "$ASSIGN_PUBLIC_IP" \
        --boot-volume-size-in-gbs "$BOOT_VOLUME_GB" \
        --ssh-authorized-keys-file "$ssh_key_path" \
        2>&1
}

# ── Main ──────────────────────────────────────────────────────────────────────
echo "============================================"
echo "$(msg header_title)"
echo "============================================"
echo "$(msg header_name) $INSTANCE_NAME"
echo "$(msg header_shape) $SHAPE"
echo "$(msg header_ocpu) $OCPUS"
echo "$(msg header_mem) ${MEMORY_GB}GB"
echo "$(msg header_vol) ${BOOT_VOLUME_GB}GB"
echo "$(msg header_ip) $ASSIGN_PUBLIC_IP"
echo "$(msg header_ad) $AVAILABILITY_DOMAIN"
echo "$(msg header_interval) ${RETRY_INTERVAL}s ($(( RETRY_INTERVAL / 60 ))m)"
echo "$(msg header_cli) $( $use_docker && msg cli_docker "$OCI_DOCKER_IMAGE" || msg cli_native )"
echo "$(msg header_discord) $( [[ -n "$DISCORD_WEBHOOK_URL" ]] && msg discord_enabled || msg discord_disabled )"
echo "============================================"
echo ""

if $RUN_BACKGROUND; then
    echo $$ > "$PID_FILE"
    trap 'rm -f "$PID_FILE"' EXIT
fi

notify "$(msg notify_started)" "🚀"

attempt=1
while true; do
    echo ""
    echo "$(msg attempt "$attempt")"

    output=$(try_create_instance) && exit_code=0 || exit_code=$?

    if [[ $exit_code -eq 0 ]] && echo "$output" | grep -q '"lifecycle-state"'; then
        instance_id=$(echo "$output" | grep '"id"' | head -1 | sed 's/.*"id": "\(.*\)".*/\1/')
        notify "$(msg success "$instance_id")" "🎉"
        echo ""
        echo "$output"
        exit 0
    else
        if echo "$output" | grep -qi "Out of capacity\|Out of host capacity"; then
            notify "$(msg out_of_capacity "$RETRY_INTERVAL" "$attempt")" "⏳" "$output"
        elif echo "$output" | grep -qi "LimitExceeded"; then
            notify "$(msg limit_exceeded)" "⚠️" "$output"
            exit 1
        elif echo "$output" | grep -qi "NotAuthenticated\|AuthenticationFailed\|Unauthorized"; then
            notify "$(msg auth_failed)" "❌" "$output"
            exit 1
        else
            notify "$(msg unknown_error "$RETRY_INTERVAL" "$attempt")" "⚠️" "$output"
        fi
    fi

    (( attempt++ ))
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $(msg waiting "$RETRY_INTERVAL")"
    sleep "$RETRY_INTERVAL"

    # Rotate log file on date change
    if $RUN_BACKGROUND; then
        NEW_LOG="${LOG_DIR}/$(date '+%Y-%m-%d').log"
        if [[ "${CURRENT_LOG:-}" != "$NEW_LOG" ]]; then
            CURRENT_LOG="$NEW_LOG"
            exec >> "$NEW_LOG" 2>&1
        fi
    fi
done
