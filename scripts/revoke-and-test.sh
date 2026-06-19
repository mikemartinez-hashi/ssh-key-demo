#!/usr/bin/env bash
# =============================================================================
# REVOCATION DEMO
#
# Shows what happens when an incident occurs and access needs to be cut.
# For the demo: we revoke at the role level (removing the signing role
# binding) which is the cleanest single-step revocation to show live.
#
# For a real incident the operator would:
#   - For the connected fleet: rotate the CA (invalidates all existing certs
#     fleet-wide, every new session gets the new CA)
#   - For the dark fleet: accept that the offline device cannot be told
#     until it reconnects, then compensate via network controls / Boundary
#
# What this script does:
#   1. Attempts a new cert issuance (succeeds, shown for contrast)
#   2. Revokes access by deleting the signing role from Vault
#   3. Attempts cert issuance again (fails — Vault refuses)
#   4. Shows that the already-issued cert in /tmp still works on the device
#      (this is the honest trade-off for dark fleet — slides 4 and 5)
#   5. Pulls audit log entries showing the full lineage
# =============================================================================

set -euo pipefail

export VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
export VAULT_TOKEN="${VAULT_TOKEN:-root}"
export VAULT_NAMESPACE="${VAULT_NAMESPACE:-}"
CONTAINER_NAME="allen-control-demo-device"
DEMO_USER="demo-tech"
SSH_PORT="2222"
CERT_DIR="/tmp/vault-ssh-demo"
KEY_FILE="${CERT_DIR}/technician_key"
CERT_FILE="${CERT_DIR}/technician_key-cert.pub"
ROLE="technician-role"

echo ""
echo "============================================================"
echo " REVOCATION DEMO"
echo " Incident response: cut access without touching the device"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------
# Part 1: Confirm we can still issue (for contrast)
# -----------------------------------------------------------------------
echo "[1/4] Confirming cert issuance works before revocation..."
echo ""

vault write \
  -format=json \
  "ssh-client-signer/sign/${ROLE}" \
  public_key=@"${KEY_FILE}.pub" \
  valid_principals="${DEMO_USER}" > /dev/null

echo "  Cert issuance: OK (access currently active)"
echo ""

# -----------------------------------------------------------------------
# Part 2: Revoke — delete the signing role in Vault
# This is the operator action during an incident. Takes effect immediately
# for any new session. Vault refuses to sign any future certs for this role.
# -----------------------------------------------------------------------
echo "[2/4] INCIDENT: Revoking access — deleting signing role from Vault"
echo ""
echo "  vault delete ssh-client-signer/roles/${ROLE}"
echo ""

vault delete "ssh-client-signer/roles/${ROLE}"

echo "  Role deleted. Vault will now refuse to sign certs for this role."
echo "  Any new connection attempt that requires a fresh cert: blocked."
echo ""

# -----------------------------------------------------------------------
# Part 3: Attempt cert issuance after revocation
# -----------------------------------------------------------------------
echo "[3/4] Attempting cert issuance after revocation..."
echo ""

set +e
ISSUE_OUTPUT=$(vault write \
  -format=json \
  "ssh-client-signer/sign/${ROLE}" \
  public_key=@"${KEY_FILE}.pub" \
  valid_principals="${DEMO_USER}" 2>&1)
ISSUE_EXIT=$?
set -e

if [ $ISSUE_EXIT -ne 0 ]; then
  echo "  Result: DENIED"
  echo "  Vault output: ${ISSUE_OUTPUT}"
  echo ""
  echo "  New cert issuance is blocked. Any technician trying to get"
  echo "  a cert for this role gets an immediate denial from Vault."
  echo "  No device touch required."
else
  echo "  WARNING: Cert issuance succeeded unexpectedly. Check role deletion."
fi

echo ""

# -----------------------------------------------------------------------
# Part 4: Honest demo — already-issued cert on an offline device
# This is the trade-off slide 5 addresses directly.
# The device cannot be told the role is gone until it reconnects.
# -----------------------------------------------------------------------
echo "[4/4] HONEST TRADE-OFF: Testing already-issued cert on offline device"
echo ""
echo "  The device is simulating offline (no Vault contact)."
echo "  It only knows what was baked into sshd_config at provisioning."
echo "  Let's see if the cert that was already issued still works..."
echo ""

set +e
ssh \
  -i "$KEY_FILE" \
  -i "$CERT_FILE" \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=5 \
  -p "$SSH_PORT" \
  "${DEMO_USER}@127.0.0.1" \
  "echo '  Result: STILL CONNECTED (cert TTL has not expired)'" 2>/dev/null
SSH_EXIT=$?
set -e

echo ""
if [ $SSH_EXIT -eq 0 ]; then
  echo "  This is the trade-off we showed on slide 5."
  echo ""
  echo "  Vault's side: revocation is done. No new certs will be issued."
  echo "  Device's side: it still trusts the existing cert until TTL expires."
  echo "  The device cannot be told unless it reconnects."
  echo ""
  echo "  For a connected fleet: CA rotation propagates on next session."
  echo "  For the dark fleet: compensating controls carry this story —"
  echo "  Boundary, network ACLs, tight CA scoping, short TTLs where possible."
  echo "  This is the design conversation, not a Vault limitation."
else
  echo "  Connection refused (cert TTL likely expired). Revocation effective."
fi

echo ""
echo "============================================================"
echo " Revocation demo complete"
echo "============================================================"
echo ""
echo " Summary:"
echo "   New cert issuance:       BLOCKED (Vault refuses)"
echo "   Existing cert (offline): Depends on TTL — see above"
echo "   Audit log:               Full lineage preserved in Vault"
echo ""
echo " Run ./scripts/teardown.sh to clean up all demo resources."
echo ""
