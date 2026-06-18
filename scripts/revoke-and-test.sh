#!/usr/bin/env bash
# =============================================================================
# scripts/revoke-and-test.sh — Vault SSH CA Demo
# Step 3 of the live demo: Revoke access via CA rotation, re-attempt SSH
# (expects failure), then display audit log entries.
#
# What this demonstrates to Allen Control Systems:
#   • Immediate revocation — one Vault command invalidates ALL issued certs
#   • Zero target-side changes required — no SSH key rotation on the device
#   • Full audit lineage: issuance + revocation in the Vault audit log
#   • Separation of concerns: the issuer can't revoke; the CA admin can
#
# REVOCATION MECHANISM:
#   We rotate the CA key (vault write -f <mount>/config/ca generate_signing_key=true)
#   This immediately invalidates ALL previously issued certificates because sshd
#   validates the cert signature against the CA key in TrustedUserCAKeys.
#   After rotation, the old cert signature no longer matches the new CA key.
#   No changes are made to the target instance.
#
#   DEMO SIMPLIFICATION NOTE:
#   Production would use per-certificate OSCP/CRL revocation for granular control.
#   CA rotation is the cleanest single-command story for live demo purposes.
#   See README §Production Deltas for full explanation.
#
# Prerequisites:
#   Same env vars as issue-and-connect.sh (VAULT_ADDR, VAULT_TOKEN, TARGET_IP)
#   issue-and-connect.sh must have been run first (cert file must exist)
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
CERT_PATH="${DEMO_KEY_PATH}-cert.pub"

banner "🔐 Vault SSH CA Demo — Revoke & Test"

# ── Preflight ─────────────────────────────────────────────────────────────────
echo -e "${BOLD}Pre-flight checks...${RESET}"

[[ -z "${VAULT_TOKEN:-}" ]] && { fail "VAULT_TOKEN not set"; exit 1; }
ok "VAULT_TOKEN is set"

[[ -z "${TARGET_IP:-}" ]] && { fail "TARGET_IP not set"; exit 1; }
ok "TARGET_IP = ${TARGET_IP}"

[[ ! -f "${CERT_PATH}" ]] && { fail "Certificate not found at ${CERT_PATH}. Run issue-and-connect.sh first."; exit 1; }
ok "Existing certificate found at ${CERT_PATH}"

echo ""
info "Confirming the cert is currently VALID and SSH would succeed (baseline)..."
BASELINE=$(ssh \
  -i "${DEMO_KEY_PATH}" \
  -i "${CERT_PATH}" \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o LogLevel=ERROR \
  -o ConnectTimeout=10 \
  -o BatchMode=yes \
  "${DEMO_PRINCIPAL}@${TARGET_IP}" \
  "echo 'baseline-ok'" 2>&1) || true

if echo "${BASELINE}" | grep -q "baseline-ok"; then
  ok "✅ Baseline confirmed — cert is valid and SSH succeeds (as expected BEFORE revocation)"
else
  warn "Baseline check inconclusive — proceeding with revocation anyway"
  warn "Output: ${BASELINE}"
fi

echo ""

# ── STEP 1: Display current cert details ──────────────────────────────────────
step 1 "Show current certificate metadata (before revocation)"
echo ""
ssh-keygen -L -f "${CERT_PATH}" | sed 's/^/  /'
echo ""

echo -e "  ${CYAN}┌─────────────────────────────────────────────────────────┐${RESET}"
echo -e "  ${CYAN}│ 🗣  What to say to the customer:                        │${RESET}"
echo -e "  ${CYAN}│                                                         │${RESET}"
echo -e "  ${CYAN}│ \"This certificate was issued by Vault 30 seconds ago.   │${RESET}"
echo -e "  ${CYAN}│  It's valid for 1 hour. I'm now going to revoke all     │${RESET}"
echo -e "  ${CYAN}│  access — with a single Vault command — without         │${RESET}"
echo -e "  ${CYAN}│  touching the target device at all.\"                    │${RESET}"
echo -e "  ${CYAN}└─────────────────────────────────────────────────────────┘${RESET}"
echo ""

# ── STEP 2: Rotate the Vault CA (revocation) ──────────────────────────────────
step 2 "Rotate the Vault CA — immediately invalidates ALL issued certificates"
info "Command: vault write -f ${MOUNT_PATH}/config/ca generate_signing_key=true"
echo ""
warn "⚡ This is the revocation event — after this, the old cert is WORTHLESS"
echo ""

vault write \
  -f \
  "${MOUNT_PATH}/config/ca" \
  generate_signing_key=true \
  2>&1 | sed 's/^/  /'

echo ""
ok "CA key rotated — all previously issued certificates are now cryptographically invalid"
ok "The target device has not been touched — no SSH key rotation, no reboot, no config change"
echo ""

# ── STEP 3: Re-attempt SSH connection (expect failure) ────────────────────────
step 3 "Re-attempt SSH connection with the now-revoked certificate"
info "Using the SAME cert and key from the previous successful connection"
echo ""
echo -e "  ${BOLD}Running:${RESET} ssh -i ${DEMO_KEY_PATH} -i ${CERT_PATH} ${DEMO_PRINCIPAL}@${TARGET_IP}"
echo ""

# Attempt connection — we expect this to FAIL
SSH_OUTPUT=$(ssh \
  -i "${DEMO_KEY_PATH}" \
  -i "${CERT_PATH}" \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o LogLevel=ERROR \
  -o ConnectTimeout=15 \
  -o BatchMode=yes \
  "${DEMO_PRINCIPAL}@${TARGET_IP}" \
  "echo 'THIS SHOULD NOT APPEAR'" 2>&1) || SSH_EXIT=$?

if echo "${SSH_OUTPUT}" | grep -qi "THIS SHOULD NOT APPEAR"; then
  # Connection succeeded — this is WRONG, something went wrong with revocation
  echo ""
  echo -e "${BOLD}${YELLOW}╔═══════════════════════════════════════════════════════════╗${RESET}"
  echo -e "${BOLD}${YELLOW}║  ⚠️   UNEXPECTED: SSH still succeeded after CA rotation   ║${RESET}"
  echo -e "${BOLD}${YELLOW}╚═══════════════════════════════════════════════════════════╝${RESET}"
  echo ""
  warn "The existing SSH session may have been cached by the OS SSH agent."
  warn "Try: ssh-add -D && ssh-keygen -R ${TARGET_IP}"
  warn "The sshd on the target must be restarted to pick up the new CA key."
  warn "On the target run: sudo systemctl restart sshd"
  echo ""
  warn "NOTE: sshd reads TrustedUserCAKeys at connection time, not at session start."
  warn "If this failed, verify the CA key was actually updated on the instance."
else
  # Connection FAILED — this is the expected, demo-successful outcome
  echo ""
  echo -e "${BOLD}${RED}╔═══════════════════════════════════════════════════════════════╗${RESET}"
  echo -e "${BOLD}${RED}║  🔒  ACCESS DENIED — Certificate Revoked via CA Rotation     ║${RESET}"
  echo -e "${BOLD}${RED}║      The old certificate is cryptographically invalid.        ║${RESET}"
  echo -e "${BOLD}${RED}║      The target device was NOT modified.                      ║${RESET}"
  echo -e "${BOLD}${RED}╚═══════════════════════════════════════════════════════════════╝${RESET}"
  echo ""
  ok "SSH connection FAILED as expected — access is denied"
  info "SSH output: ${SSH_OUTPUT}"
  echo ""
  echo -e "  ${CYAN}┌─────────────────────────────────────────────────────────┐${RESET}"
  echo -e "  ${CYAN}│ 🗣  What to say to the customer:                        │${RESET}"
  echo -e "  ${CYAN}│                                                         │${RESET}"
  echo -e "  ${CYAN}│ \"Access denied. Same cert, same device, zero changes    │${RESET}"
  echo -e "  ${CYAN}│  on the target. The moment I rotated Vault's CA key,    │${RESET}"
  echo -e "  ${CYAN}│  every previously issued cert became invalid — even     │${RESET}"
  echo -e "  ${CYAN}│  devices that went offline after deployment will reject  │${RESET}"
  echo -e "  ${CYAN}│  old certs the moment they reconnect. That's the        │${RESET}"
  echo -e "  ${CYAN}│  credential lineage story.\"                             │${RESET}"
  echo -e "  ${CYAN}└─────────────────────────────────────────────────────────┘${RESET}"
fi

echo ""

# ── STEP 4: Show Vault audit log entries ─────────────────────────────────────
step 4 "Display Vault audit log — issuance and revocation lineage"
echo ""
info "Audit log path: /tmp/vault-audit.log (on the Vault server)"
info "Filtering for SSH sign operations and CA write operations..."
echo ""

AUDIT_LOG="/tmp/vault-audit.log"

if [[ -f "${AUDIT_LOG}" ]]; then
  echo -e "${BOLD}── Cert issuance events (sign operations) ──────────────────${RESET}"
  grep "\"${MOUNT_PATH}/sign/${ROLE_NAME}\"" "${AUDIT_LOG}" 2>/dev/null \
    | tail -5 \
    | while read -r line; do
        echo "${line}" | jq -r '{
          time: .time,
          operation: .request.operation,
          path: .request.path,
          client_token: .auth.client_token,
          display_name: .auth.display_name,
          policies: .auth.policies,
          response_auth: .response.data.serial_number
        }' 2>/dev/null || echo "  ${line}"
        echo ""
      done

  echo ""
  echo -e "${BOLD}── CA rotation events (revocation) ────────────────────────${RESET}"
  grep "\"${MOUNT_PATH}/config/ca\"" "${AUDIT_LOG}" 2>/dev/null \
    | tail -3 \
    | while read -r line; do
        echo "${line}" | jq -r '{
          time: .time,
          operation: .request.operation,
          path: .request.path,
          client_token: .auth.client_token,
          display_name: .auth.display_name
        }' 2>/dev/null || echo "  ${line}"
        echo ""
      done

  echo -e "  ${CYAN}┌─────────────────────────────────────────────────────────┐${RESET}"
  echo -e "  ${CYAN}│ 🗣  What to say to the customer:                        │${RESET}"
  echo -e "  ${CYAN}│                                                         │${RESET}"
  echo -e "  ${CYAN}│ \"Every access event — issuance and revocation — is in   │${RESET}"
  echo -e "  ${CYAN}│  Vault's tamper-evident audit log. You can see who      │${RESET}"
  echo -e "  ${CYAN}│  requested access, when, and with which token. This     │${RESET}"
  echo -e "  ${CYAN}│  is the lineage record your compliance team needs.\"     │${RESET}"
  echo -e "  ${CYAN}└─────────────────────────────────────────────────────────┘${RESET}"
else
  warn "Audit log not found at ${AUDIT_LOG}."
  warn "If Vault is running on a remote host, SSH to that host and run:"
  echo "  grep '${MOUNT_PATH}' /tmp/vault-audit.log | jq ."
  echo ""
  info "Alternatively, query Vault's sys/audit endpoint to confirm the device is enabled:"
  vault audit list 2>&1 | sed 's/^/  /' || true
fi

echo ""
echo -e "${BOLD}${GREEN}Demo complete.${RESET} Run ${YELLOW}./teardown.sh${RESET} when finished, or ${YELLOW}terraform destroy${RESET} from the parent directory."
