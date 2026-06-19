#!/usr/bin/env bash
# =============================================================================
# STEP 2: PROVISION — Set up the demo target to trust the Vault CA
#
# In the real scenario this happens at the device manufacture bench.
# Here we simulate it locally using Docker so the demo runs self-contained
# with no cloud spend.
#
# What this script does:
#   1. Pulls the CA public key from Vault (via terraform output)
#   2. Starts a local Docker container running sshd
#   3. Creates the demo-tech user on the container
#   4. Writes the CA public key into the container as TrustedUserCAKeys
#   5. Restarts sshd inside the container
#
# Prerequisites: Docker, terraform apply already run
# =============================================================================

set -euo pipefail

export VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
export VAULT_TOKEN="${VAULT_TOKEN:-root}"
export VAULT_NAMESPACE="${VAULT_NAMESPACE:-}"
CONTAINER_NAME="allen-control-demo-device"
DEMO_USER="demo-tech"
SSH_PORT="2222"

echo ""
echo "============================================================"
echo " STEP 2: PROVISION — Bootstrapping device trust"
echo "============================================================"
echo ""

# Pull CA public key from Vault
echo "[1/5] Fetching CA public key from Vault..."
CA_PUBLIC_KEY=$(vault read -field=public_key ssh-client-signer/config/ca)

if [ -z "$CA_PUBLIC_KEY" ]; then
  echo "ERROR: Could not retrieve CA public key. Has terraform apply been run?"
  exit 1
fi

echo "      CA public key retrieved."
echo ""
echo "      This key gets pushed to every device at manufacture."
echo "      The device trusts any cert signed by the corresponding"
echo "      private key, which lives sealed inside Vault."
echo ""

# Start a demo container (simulates the target device)
echo "[2/5] Starting demo target device (Docker container)..."
docker rm -f "$CONTAINER_NAME" 2>/dev/null || true

docker run -d \
  --name "$CONTAINER_NAME" \
  -p "${SSH_PORT}:22" \
  ubuntu:22.04 \
  bash -c "
    apt-get update -qq &&
    apt-get install -y -qq openssh-server sudo &&
    useradd -m -s /bin/bash ${DEMO_USER} &&
    mkdir -p /etc/ssh/trusted_ca &&
    mkdir -p /run/sshd &&
    /usr/sbin/sshd -D
  " > /dev/null

echo "      Container started: ${CONTAINER_NAME} (SSH on port ${SSH_PORT})"
echo ""

# Wait for sshd to be ready
echo "[3/5] Waiting for sshd to start..."
sleep 5

# Write CA public key into the container
echo "[4/5] Writing CA public key to device sshd config..."
docker exec "$CONTAINER_NAME" bash -c "
  echo '${CA_PUBLIC_KEY}' > /etc/ssh/vault_ca.pub
  echo 'TrustedUserCAKeys /etc/ssh/vault_ca.pub' >> /etc/ssh/sshd_config
  echo 'PubkeyAuthentication yes' >> /etc/ssh/sshd_config
"

# Restart sshd to pick up the new config
echo "[5/5] Reloading sshd config..."
docker exec "$CONTAINER_NAME" bash -c "
  pkill sshd 2>/dev/null || true
  sleep 1
  /usr/sbin/sshd -D &
" &

sleep 3

echo ""
echo "============================================================"
echo " STEP 2 COMPLETE: Device trust bootstrapped"
echo "============================================================"
echo ""
echo " The container '${CONTAINER_NAME}' is now running sshd."
echo " It trusts any SSH certificate signed by Vault's CA."
echo " It has NO live connection to Vault — trust is baked in."
echo ""
echo " Next: run ./scripts/issue-and-connect.sh to issue a cert"
echo "       and connect (Steps 3, 4, 5)"
echo ""
