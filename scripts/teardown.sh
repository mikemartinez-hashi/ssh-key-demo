#!/usr/bin/env bash
# =============================================================================
# TEARDOWN — Remove all demo resources
# Removes the Docker container, local cert files, and Vault resources.
# terraform destroy handles the Vault provider resources.
# =============================================================================

set -euo pipefail

CONTAINER_NAME="allen-control-demo-device"
CERT_DIR="/tmp/vault-ssh-demo"

echo ""
echo "============================================================"
echo " Tearing down SSH CA demo environment"
echo "============================================================"
echo ""

echo "[1/3] Stopping and removing Docker container..."
docker rm -f "$CONTAINER_NAME" 2>/dev/null && echo "  Container removed." || echo "  Container already gone."
echo ""

echo "[2/3] Removing local cert and key files..."
rm -rf "$CERT_DIR"
echo "  Local credentials removed."
echo ""

echo "[3/3] Destroying Vault resources via Terraform..."
cd "$(dirname "$0")/.."
terraform destroy -auto-approve
echo ""

echo "============================================================"
echo " Teardown complete. No orphaned resources remain."
echo "============================================================"
echo ""
