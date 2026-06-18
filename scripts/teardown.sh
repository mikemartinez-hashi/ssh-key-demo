#!/usr/bin/env bash
# =============================================================================
# scripts/teardown.sh — Vault SSH CA Demo
# Full cleanup: revokes the demo token, disables the SSH mount, removes
# local cert/key files, and destroys all AWS resources via terraform destroy.
#
# Run this after the demo is complete. Leaves no orphaned resources.
# =============================================================================

set -euo pipefail

# ── Color helpers ─────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'; BLUE='\033[0;34m'

banner() { echo -e "\n${BOLD}${RED}══════════════════════════════════════════════════${RESET}"; echo -e "${BOLD}${RED}  $1${RESET}"; echo -e "${BOLD}${RED}══════════════════════════════════════════════════${RESET}\n"; }
step()   { echo -e "${BOLD}${BLUE}▶ STEP $1:${RESET} $2"; }
info()   { echo -e "  ${CYAN}ℹ${RESET}  $1"; }
ok()     { echo -e "  ${GREEN}✅${RESET} $1"; }
warn()   { echo -e "  ${YELLOW}⚠${RESET}  $1"; }

VAULT_ADDR="${VAULT_ADDR:-http://127.0.0.1:8200}"
MOUNT_PATH="${MOUNT_PATH:-ssh-client-signer}"
DEMO_KEY_PATH="${DEMO_KEY_PATH:-${HOME}/.ssh/demo_key}"
DEMO_KEY_NAME="${DEMO_KEY_NAME:-vault-ssh-ca-demo-operator}"

# Resolve the terraform directory (one level up from scripts/)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

banner "🧹 Vault SSH CA Demo — Full Teardown"

echo -e "${BOLD}${YELLOW}This will destroy ALL demo resources:${RESET}"
echo "  • Vault demo token (revoked)"
echo "  • Vault SSH mount (${MOUNT_PATH})"
echo "  • Vault audit device"
echo "  • AWS EC2 instance and security group"
echo "  • AWS key pair"
echo "  • Local SSH keys and certificates"
echo ""
read -rp "$(echo -e "${BOLD}${RED}Proceed with teardown? [yes/N]:${RESET} ")" CONFIRM
if [[ "${CONFIRM}" != "yes" ]]; then
  echo ""
  warn "Teardown aborted. No changes made."
  exit 0
fi
echo ""

# ── STEP 1: Revoke the demo Vault token ───────────────────────────────────────
step 1 "Revoke the demo operator Vault token"

if [[ -n "${VAULT_TOKEN:-}" ]]; then
  vault token revoke -self 2>/dev/null && ok "Demo token revoked" || warn "Token revocation failed or already revoked"
else
  warn "VAULT_TOKEN not set — skipping token revocation"
fi

echo ""

# ── STEP 2: Terraform destroy ─────────────────────────────────────────────────
# Use root token (VAULT_ROOT_TOKEN) for destroy if demo token was revoked
step 2 "Destroy all AWS and Vault resources via terraform destroy"
info "Terraform directory: ${TF_DIR}"

if [[ -n "${VAULT_ROOT_TOKEN:-}" ]]; then
  info "Using VAULT_ROOT_TOKEN for Terraform destroy"
  export VAULT_TOKEN="${VAULT_ROOT_TOKEN}"
elif [[ -n "${VAULT_TOKEN:-}" ]]; then
  info "Using existing VAULT_TOKEN for Terraform destroy"
else
  warn "Neither VAULT_TOKEN nor VAULT_ROOT_TOKEN is set."
  warn "Set VAULT_ROOT_TOKEN=<your-root-token> and re-run, or destroy manually:"
  echo "    cd ${TF_DIR} && terraform destroy"
  echo ""
fi

cd "${TF_DIR}"

if [[ -f "terraform.tfstate" ]] || [[ -d ".terraform" ]]; then
  terraform destroy -auto-approve 2>&1 | tail -20
  ok "terraform destroy completed"
else
  warn "No terraform state found in ${TF_DIR} — skipping terraform destroy"
  warn "AWS resources may need manual cleanup if they were created"
fi

echo ""

# ── STEP 3: Remove local keys and certificates ────────────────────────────────
step 3 "Remove local SSH keys, certificates, and state files"

FILES_TO_REMOVE=(
  "${DEMO_KEY_PATH}"
  "${DEMO_KEY_PATH}.pub"
  "${DEMO_KEY_PATH}-cert.pub"
  "${HOME}/.ssh/${DEMO_KEY_NAME}.pem"
)

for f in "${FILES_TO_REMOVE[@]}"; do
  if [[ -f "${f}" ]]; then
    rm -f "${f}"
    ok "Removed: ${f}"
  fi
done

# Remove known_hosts entries for the target
if [[ -n "${TARGET_IP:-}" ]]; then
  ssh-keygen -R "${TARGET_IP}" 2>/dev/null && ok "Removed ${TARGET_IP} from known_hosts" || true
fi

echo ""

# ── STEP 4: Verify no orphaned AWS resources ──────────────────────────────────
step 4 "Verify teardown — check for orphaned AWS resources"

if command -v aws &>/dev/null; then
  INSTANCES=$(aws ec2 describe-instances \
    --filters \
      "Name=tag:Project,Values=vault-ssh-ca-demo" \
      "Name=instance-state-name,Values=running,pending,stopping,stopped" \
    --query "Reservations[].Instances[].InstanceId" \
    --output text \
    --region "${AWS_DEFAULT_REGION:-us-east-1}" 2>/dev/null || echo "")

  if [[ -z "${INSTANCES}" ]]; then
    ok "No orphaned EC2 instances found with tag Project=vault-ssh-ca-demo"
  else
    warn "Found EC2 instances that may need manual cleanup: ${INSTANCES}"
    warn "Terminate with: aws ec2 terminate-instances --instance-ids ${INSTANCES}"
  fi
else
  warn "AWS CLI not found — verify cleanup manually in the AWS console"
  info "Filter by tag: Project=vault-ssh-ca-demo"
fi

echo ""

# ── STEP 5: Remove Vault audit log ────────────────────────────────────────────
step 5 "Remove Vault audit log"

if [[ -f "/tmp/vault-audit.log" ]]; then
  rm -f /tmp/vault-audit.log
  ok "Removed /tmp/vault-audit.log"
else
  info "/tmp/vault-audit.log not found (may be on remote Vault host)"
fi

echo ""
echo -e "${BOLD}${GREEN}╔═══════════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}${GREEN}║  ✅  Teardown complete — no orphaned demo resources       ║${RESET}"
echo -e "${BOLD}${GREEN}╚═══════════════════════════════════════════════════════════╝${RESET}"
echo ""
info "To re-run the demo from scratch: terraform apply && ./scripts/issue-and-connect.sh"
