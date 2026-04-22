#!/usr/bin/env bash
set -euo pipefail

# Queries availability domains, Ubuntu ARM images, and subnets
# from your OCI account and prints the values needed for .env.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"

# Load .env if present
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$ENV_FILE"
fi

TENANCY_ID="${TENANCY_ID:-}"
REGION="${REGION:-}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR:-$HOME/.oci}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR/#\$HOME/$HOME}"
OCI_CONFIG_DIR="${OCI_CONFIG_DIR/#~/$HOME}"
OCI_DOCKER_IMAGE="${OCI_DOCKER_IMAGE:-ghcr.io/oracle/oci-cli:latest}"
SHAPE="${SHAPE:-VM.Standard.A1.Flex}"
OS_NAME="${OS_NAME:-Canonical Ubuntu}"
OS_VERSION="${OS_VERSION:-24.04}"

if [[ -z "$TENANCY_ID" ]]; then
    read -r -p "TENANCY_ID (ocid1.tenancy.oc1..): " TENANCY_ID
fi

if [[ -z "$REGION" ]]; then
    read -r -p "Region (e.g. ap-chuncheon-1): " REGION
fi

# ── OCI CLI wrapper ───────────────────────────────────────────────────────────
run_oci() {
    if command -v oci &>/dev/null; then
        oci "$@"
    else
        docker run --rm \
            -v "${OCI_CONFIG_DIR}:/oracle/.oci" \
            "$OCI_DOCKER_IMAGE" \
            "$@"
    fi
}

echo ""
echo "============================================"
echo " OCI Resource ID Lookup"
echo "============================================"

echo ""
echo "[1/3] Availability domains..."
run_oci iam availability-domain list \
    --compartment-id "$TENANCY_ID" \
    --query 'data[*].name' \
    --raw-output

echo ""
echo "[2/3] Ubuntu ARM images (shape: ${SHAPE}, OS: ${OS_NAME} ${OS_VERSION})..."
run_oci compute image list \
    --compartment-id "$TENANCY_ID" \
    --shape "$SHAPE" \
    --operating-system "$OS_NAME" \
    --operating-system-version "$OS_VERSION" \
    --query 'data[].{"name":"display-name","id":"id"}' \
    --output table

echo ""
echo "[3/3] Subnets..."
run_oci network subnet list \
    --compartment-id "$TENANCY_ID" \
    --query 'data[].{"name":"display-name","id":"id","ad":"availability-domain"}' \
    --output table

echo ""
echo "============================================"
echo " Copy the values above into your .env file:"
echo "   IMAGE_ID=\"ocid1.image.oc1...\""
echo "   SUBNET_ID=\"ocid1.subnet.oc1...\""
echo "   AVAILABILITY_DOMAIN=\"xxxx:...\""
echo "============================================"
