#!/usr/bin/env bash
# =============================================================================
# scripts/issue-and-connect.sh — Vault SSH CA Demo
# Step 2 of the live demo: Issue a Vault-signed SSH certificate and use it
# to connect to the target instance.
#
# What this demonstrates to Allen Control Systems:
#   • Vault as an SSH CA — no static keys distributed to devices
#   • Short-lived certificates with a full audit trail
#   • Operator authenticates to Vault (not to the device) to gain access
#
# Prerequisites (set these before running):
#   export VAULT_ADDR="http://127.0.0.1:8200"
#   export VAULT_TOKEN="$(cd .. && terraform output -raw demo_vault_token)"
#   export TARGET_IP="$(cd .. && terraform output -raw target_public_ip)"
#
# Optional overrides:
#   export DEMO_PRINCIPAL="demo-tech"   # Default: demo-tech
#   export MOUNT_PATH="ssh-client-signer"
#   export ROLE_NAME="technician-role"
#   export DEMO_KEY_PATH="~/.ssh/demo_key"
# =============================================================================

set -euo pipefail

# ── Color helpers ─────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'
BLUE='\033[0;34m'; MAGENTA='\033[0;35m'

banner() { echo -e "\n${BOLD}${CYAN}══════════════════════════════════════════════════${RESET}"; echo -e "${BOLD}${CYAN}  $1${RESET}"; echo -e "${BOLD}${CYAN}══════════════════════════════════════════════════${RESET}\n"; }
step()   { echo -e "${BOLD}${BLUE}▶ STEP $1:${RESET} $2"; }
info()   { echo -e "  ${CYAN}ℹ${RESET}  $1"; }
ok()     { echo -e "  ${GREEN}✅${RESET} $1"; }
warn()   { echo -e "  ${YELLOW}⚠${RESET}  $1"; }
fail()   { echo -e "  ${RED}❌${RESET} $1"; }

# ── Defaults ──────────────────────────────────────────────────────────────────
VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
DEMO_PRINCIPAL="${DEMO_PRINCIPAL:-demo-tech}"
MOUNT_PATH="${MOUNT_PATH:-ssh-client-signer}"
ROLE_NAME="${ROLE_NAME:-technician-role}"
DEMO_KEY_PATH="${DEMO_KEY_PATH:-${HOME}/.ssh/demo_key}"

# ── Preflight checks ──────────────────────────────────────────────────────────
banner "🔐 Vault SSH CA Demo — Issue & Connect"

echo -e "${BOLD}Pre-flight checks...${RESET}"

if [[ -z "${VAULT_TOKEN:-}" ]]; then
  fail "VAULT_TOKEN is not set."
  echo "     Run: export VAULT_TOKEN=\"\$(cd .. && terraform output -raw demo_vault_token)\""
  exit 1
fi
ok "VAULT_TOKEN is set"

if [[ -z "${TARGET_IP:-}" ]]; then
  fail "TARGET_IP is not set."
  echo "     Run: export TARGET_IP=\"\$(cd .. && terraform output -raw target_public_ip)\""
  exit 1
fi
ok "TARGET_IP = ${TARGET_IP}"

if ! command -v vault &>/dev/null; then
  fail "vault CLI not found in PATH. Install from: https://developer.hashicorp.com/vault/downloads"
  exit 1
fi
ok "vault CLI found: $(vault version | head -1)"

if ! command -v ssh &>/dev/null; then
  fail "ssh not found in PATH."
  exit 1
fi
ok "ssh found"

echo ""

# ── STEP 1: Generate demo SSH key pair ────────────────────────────────────────
step 1 "Generate demo operator SSH key pair"
info "Key path: ${DEMO_KEY_PATH}"

if [[ -f "${DEMO_KEY_PATH}" ]]; then
  warn "Key already exists at ${DEMO_KEY_PATH}, reusing it."
  warn "Delete it first if you want a fresh key for this demo run."
else
  ssh-keygen \
    -t rsa \
    -b 4096 \
    -f "${DEMO_KEY_PATH}" \
    -N "" \
    -C "vault-ssh-ca-demo-operator-$(date +%Y%m%d)" \
    -q
  ok "New RSA 4096-bit key pair generated"
fi

chmod 600 "${DEMO_KEY_PATH}"
chmod 644 "${DEMO_KEY_PATH}.pub"

echo ""
info "Operator public key:"
echo -e "  ${MAGENTA}$(cat ${DEMO_KEY_PATH}.pub)${RESET}"
echo ""

# ── STEP 2: Request a signed certificate from Vault ───────────────────────────
step 2 "Request signed SSH certificate from Vault"
info "Vault address: ${VAULT_ADDR}"
info "Signing endpoint: ${MOUNT_PATH}/sign/${ROLE_NAME}"
info "Valid principal: ${DEMO_PRINCIPAL}"

CERT_PATH="${DEMO_KEY_PATH}-cert.pub"

echo ""
echo -e "  ${BOLD}Running:${RESET} vault write -field=signed_key \\"
echo    "    ${MOUNT_PATH}/sign/${ROLE_NAME} \\"
echo    "    public_key=@${DEMO_KEY_PATH}.pub"
echo ""

SIGNED_KEY=$(vault write \
  -field=signed_key \
  "${MOUNT_PATH}/sign/${ROLE_NAME}" \
  public_key=@"${DEMO_KEY_PATH}.pub" \
  2>&1)

if [[ $? -ne 0 ]]; then
  fail "Certificate signing failed:"
  echo "  ${SIGNED_KEY}"
  exit 1
fi

echo "${SIGNED_KEY}" > "${CERT_PATH}"
chmod 644 "${CERT_PATH}"
ok "Certificate signed and saved to ${CERT_PATH}"

echo ""
info "Certificate details:"
ssh-keygen -L -f "${CERT_PATH}" | sed 's/^/  /'
echo ""

# ── STEP 3: SSH to target using the signed certificate ────────────────────────
step 3 "Authenticate to target using Vault-issued certificate"
info "Target: ${DEMO_PRINCIPAL}@${TARGET_IP}"
info "Key: ${DEMO_KEY_PATH}"
info "Cert: ${CERT_PATH}"

echo ""
echo -e "  ${BOLD}Running:${RESET} ssh -i ${DEMO_KEY_PATH} \\"
echo    "           -i ${CERT_PATH} \\"
echo    "           ${DEMO_PRINCIPAL}@${TARGET_IP}"
echo ""

# Run the SSH session — executes whoami, date, hostname for the demo screen
SSH_OUTPUT=$(ssh \
  -i "${DEMO_KEY_PATH}" \
  -i "${CERT_PATH}" \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o LogLevel=ERROR \
  -o ConnectTimeout=15 \
  "${DEMO_PRINCIPAL}@${TARGET_IP}" \
  "echo '--- Remote session commands ---' && whoami && date && hostname && uptime && echo '--- End of session ---'" \
  2>&1)

SSH_EXIT=$?

if [[ $SSH_EXIT -eq 0 ]]; then
  echo ""
  echo -e "${BOLD}${GREEN}╔═══════════════════════════════════════════════════════════════╗${RESET}"
  echo -e "${BOLD}${GREEN}║  🎉  SUCCESS — Connected via Vault-issued SSH certificate!    ║${RESET}"
  echo -e "${BOLD}${GREEN}╚═══════════════════════════════════════════════════════════════╝${RESET}"
  echo ""
  echo -e "${BOLD}Remote output:${RESET}"
  echo "${SSH_OUTPUT}" | sed "s/^/  ${GREEN}│${RESET} /"
  echo ""
  ok "SSH session completed successfully using a Vault-issued certificate"
  echo ""
  echo -e "  ${CYAN}┌─────────────────────────────────────────────────────────┐${RESET}"
  echo -e "  ${CYAN}│ 🗣  What to say to the customer:                        │${RESET}"
  echo -e "  ${CYAN}│                                                         │${RESET}"
  echo -e "  ${CYAN}│ \"We just connected to this field device without any     │${RESET}"
  echo -e "  ${CYAN}│  static SSH keys. Vault signed a short-lived cert       │${RESET}"
  echo -e "  ${CYAN}│  valid for 1 hour. The device never stored a key —      │${RESET}"
  echo -e "  ${CYAN}│  it only trusts Vault's CA. Every access attempt is     │${RESET}"
  echo -e "  ${CYAN}│  logged. Watch what happens when I revoke access.\"      │${RESET}"
  echo -e "  ${CYAN}└─────────────────────────────────────────────────────────┘${RESET}"
  echo ""
  echo -e "  ${BOLD}Next step:${RESET} Run ${YELLOW}./revoke-and-test.sh${RESET} to demonstrate revocation."
else
  echo ""
  echo -e "${BOLD}${RED}╔═══════════════════════════════════════════════════════════╗${RESET}"
  echo -e "${BOLD}${RED}║  ❌  SSH connection failed (exit code: ${SSH_EXIT})              ║${RESET}"
  echo -e "${BOLD}${RED}╚═══════════════════════════════════════════════════════════╝${RESET}"
  echo ""
  fail "Output: ${SSH_OUTPUT}"
  echo ""
  warn "Troubleshooting:"
  echo "  1. Ensure the instance has finished cloud-init: check /var/log/cloud-init-vault-ssh-ca.log"
  echo "  2. Verify TARGET_IP (${TARGET_IP}) is reachable on port 22 from your IP"
  echo "  3. Confirm VAULT_TOKEN is valid: vault token lookup"
  echo "  4. Check cert principal matches user: ssh-keygen -L -f ${CERT_PATH}"
  exit 1
fi
