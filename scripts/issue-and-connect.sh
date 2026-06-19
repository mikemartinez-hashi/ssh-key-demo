#!/usr/bin/env bash
# =============================================================================
# STEPS 3, 4, 5: AUTHENTICATE → SIGN → CONNECT
#
# This is the runtime flow a technician follows every time they need
# access to a device. The device never contacts Vault at any point.
#
# What this script does:
#   3. Authenticates to Vault (simulated here with root token)
#   4. Requests a signed certificate from Vault for the technician's public key
#   5. Uses that signed cert to SSH into the demo target
#
# Usage:
#   ./scripts/issue-and-connect.sh              # short TTL (technician role)
#   ./scripts/issue-and-connect.sh --longterm   # long TTL (dark fleet role)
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

# Determine which role to use
ROLE="technician-role"
ROLE_LABEL="TECHNICIAN (short TTL)"
if [[ "${1:-}" == "--longterm" ]]; then
  ROLE="technician-role-longterm"
  ROLE_LABEL="DARK FLEET DEVICE (long TTL)"
fi

mkdir -p "$CERT_DIR"
chmod 700 "$CERT_DIR"

echo ""
echo "============================================================"
echo " STEPS 3, 4, 5: Authenticate → Sign → Connect"
echo " Role: ${ROLE_LABEL}"
echo "============================================================"
echo ""

# -----------------------------------------------------------------------
# STEP 3: AUTHENTICATE
# In production this is the technician hitting Vault via SSO (OIDC/LDAP).
# Here we use the root token to simulate an authenticated session.
# -----------------------------------------------------------------------
echo "[Step 3] AUTHENTICATE — technician hits Vault via SSO"
echo ""
echo "  In production: technician logs in via OIDC/SAML/LDAP."
echo "  Vault checks policy: is this person allowed to request"
echo "  a cert for this role, this principal, this device class?"
echo ""
echo "  For this demo: using root token (simulates authenticated session)"
echo ""

# Generate a fresh keypair for this technician session
# (In practice the technician uses their existing SSH keypair)
rm -f "$KEY_FILE" "$KEY_FILE.pub" "$CERT_FILE"
ssh-keygen -t ed25519 -f "$KEY_FILE" -N "" -C "demo-technician" -q

echo "  Technician's public key (will be sent to Vault for signing):"
echo "  $(cat ${KEY_FILE}.pub | cut -c1-60)..."
echo ""

# -----------------------------------------------------------------------
# STEP 4: SIGN
# Vault signs the technician's public key and returns a certificate.
# The certificate has a TTL, principal binding, and any constraints.
# Vault's private CA key does this — the technician's private key
# never leaves their machine.
# -----------------------------------------------------------------------
echo "[Step 4] SIGN — Vault signs the technician's public key"
echo ""

SIGN_RESPONSE=$(vault write \
  -format=json \
  "ssh-client-signer/sign/${ROLE}" \
  public_key=@"${KEY_FILE}.pub" \
  valid_principals="${DEMO_USER}")

# Extract and save the signed certificate
echo "$SIGN_RESPONSE" | jq -r '.data.signed_key' > "$CERT_FILE"
chmod 600 "$CERT_FILE"

# Pull cert metadata for display
SERIAL=$(echo "$SIGN_RESPONSE" | jq -r '.data.serial_number // "n/a"')
TTL=$(echo "$SIGN_RESPONSE" | jq -r '.lease_duration // "n/a"')

echo "  Signed certificate issued."
echo "  Serial:    ${SERIAL}"
echo "  TTL:       ${TTL} seconds"
echo ""
echo "  Certificate preview (first 80 chars):"
echo "  $(head -1 ${CERT_FILE} | cut -c1-80)..."
echo ""

# Show cert details (what's baked into the cert)
echo "  Certificate details (ssh-keygen -L):"
ssh-keygen -L -f "$CERT_FILE" 2>/dev/null | grep -E "Type:|Public key:|Signing CA:|Valid:|Principals:|Extensions:" | sed 's/^/    /'
echo ""

# Vault audit log will have captured this issuance event.
# On the real demo: show Vault UI audit log or vault audit list here.
echo "  [AUDIT] Vault has logged this cert issuance."
echo "  Every issuance is recorded: who requested it, when,"
echo "  which role, which principal. Full lineage."
echo ""

# -----------------------------------------------------------------------
# STEP 5: CONNECT
# The technician presents the signed cert to the device.
# The device verifies the signature against the CA public key it
# already trusts from provisioning. No Vault contact required.
# -----------------------------------------------------------------------
echo "[Step 5] CONNECT — SSH to device using the signed certificate"
echo ""
echo "  The device verifies the cert signature against the CA"
echo "  public key pushed at provisioning. Fully offline verification."
echo "  No callback to Vault. No network required."
echo ""

ssh \
  -i "$KEY_FILE" \
  -i "$CERT_FILE" \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -p "$SSH_PORT" \
  "${DEMO_USER}@127.0.0.1" \
  "echo ''; echo '  === CONNECTED TO DEVICE ==='; echo '  User:     '$(whoami); echo '  Hostname: '$(hostname); echo '  Time:     '$(date); echo '  '; echo '  Access granted via Vault-signed certificate.'; echo '  Device verified the cert locally. Vault was not contacted.'; echo '  ==========================';"

echo ""
echo "============================================================"
echo " Demo complete: Steps 3, 4, 5 passed"
echo " Cert issued by Vault. Device verified offline. Connected."
echo "============================================================"
echo ""
echo " Next: run ./scripts/revoke-and-test.sh to see revocation"
echo ""

# Save role name for revoke script
echo "$ROLE" > "${CERT_DIR}/.last_role"
