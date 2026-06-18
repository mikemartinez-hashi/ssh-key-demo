# -----------------------------------------------------------------------------
# policy.tf — Vault Policies and Demo Token
# Grants the demo operator a scoped Vault token that can only issue SSH certs
# via the technician-role. Demonstrates least-privilege access.
# -----------------------------------------------------------------------------

# ── SSH Cert Issuer Policy ─────────────────────────────────────────────────────
# Grants the ability to sign SSH certificates using the technician-role.
# This is the minimum permission required for a field technician persona.

resource "vault_policy" "ssh_cert_issuer" {
  name = "ssh-cert-issuer"

  policy = <<-EOT
    # Allow signing SSH certificates with the technician role
    path "${var.mount_path}/sign/${var.role_name}" {
      capabilities = ["create", "update"]
    }

    # Allow reading the public CA key (needed to verify cert chain in demos)
    path "${var.mount_path}/config/ca" {
      capabilities = ["read"]
    }

    # Allow self-lookup of token (useful for troubleshooting during demos)
    path "auth/token/lookup-self" {
      capabilities = ["read"]
    }

    # Allow token self-renewal (extends the demo session without re-login)
    path "auth/token/renew-self" {
      capabilities = ["update"]
    }

    # Allow token self-revocation (used by revoke-and-test.sh)
    path "auth/token/revoke-self" {
      capabilities = ["update"]
    }
  EOT
}

# ── SSH Cert Auditor Policy ────────────────────────────────────────────────────
# Read-only access to audit configuration and sys/policies.
# Used in the revoke-and-test.sh step to confirm audit device is active.

resource "vault_policy" "ssh_cert_auditor" {
  name = "ssh-cert-auditor"

  policy = <<-EOT
    # Read audit device configuration (confirm audit is enabled)
    path "sys/audit" {
      capabilities = ["read"]
    }

    # List available audit devices
    path "sys/audit/*" {
      capabilities = ["read"]
    }

    # Read policies (for demo narration of the policy chain)
    path "sys/policies/acl/*" {
      capabilities = ["read", "list"]
    }

    # Read token capabilities (to show what the issued token can do)
    path "sys/capabilities-self" {
      capabilities = ["update"]
    }
  EOT
}

# ── CA Rotator Policy ─────────────────────────────────────────────────────────
# Grants the ability to rotate the CA key — this is the revocation mechanism
# used in the live demo. Rotating the CA immediately invalidates ALL previously
# issued certificates without touching the target device.
#
# DEMO NOTE: This policy is intentionally separate so it can be narrated
# independently: "This operator can issue certs, but only the CA admin can revoke."
# For the demo, both policies are attached to the same token for simplicity.

resource "vault_policy" "ssh_ca_rotator" {
  name = "ssh-ca-rotator"

  policy = <<-EOT
    # Allow CA key rotation (the demo revocation mechanism)
    path "${var.mount_path}/config/ca" {
      capabilities = ["create", "update", "delete"]
    }

    # Allow disabling/tuning the SSH mount (for teardown)
    path "sys/mounts/${var.mount_path}" {
      capabilities = ["read", "update", "delete"]
    }

    path "sys/mounts/${var.mount_path}/tune" {
      capabilities = ["read", "update"]
    }
  EOT
}

# ── Demo Operator Token Role ───────────────────────────────────────────────────
# Creates a reusable token role so the demo operator can generate a fresh,
# scoped token for each run without using root tokens.

resource "vault_token_auth_backend_role" "demo_operator" {
  role_name              = "demo-operator"
  allowed_policies       = [
    vault_policy.ssh_cert_issuer.name,
    vault_policy.ssh_cert_auditor.name,
    vault_policy.ssh_ca_rotator.name,
  ]
  orphan                 = true
  renewable              = true
  token_period           = 28800  # 8-hour demo session
  token_explicit_max_ttl = 86400  # Hard ceiling: 24 hours
}

# ── Demo Operator Token ────────────────────────────────────────────────────────
# A single scoped token for the demo. Passed to the scripts via VAULT_TOKEN.
# This token is output (sensitive) so it can be exported without appearing
# in plain-text Terraform state display.
#
# NOTE: The token value is stored in terraform.tfstate — keep tfstate gitignored
# and treat it as a secret (use remote state with encryption for real deployments).

resource "vault_token" "demo_operator" {
  role_name = vault_token_auth_backend_role.demo_operator.role_name
  policies  = [
    vault_policy.ssh_cert_issuer.name,
    vault_policy.ssh_cert_auditor.name,
    vault_policy.ssh_ca_rotator.name,
  ]

  renewable = true
  ttl       = "8h"

  metadata = {
    purpose   = "vault-ssh-ca-demo"
    customer  = "allen-control-systems"
    issued_by = "terraform"
  }
}
