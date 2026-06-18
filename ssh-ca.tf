# -----------------------------------------------------------------------------
# ssh-ca.tf — Vault SSH Secrets Engine (CA Mode)
# Mounts the SSH engine, generates the CA key pair inside Vault, and creates
# a signing role scoped to the demo principal.
# -----------------------------------------------------------------------------

# ── SSH Secrets Engine Mount ───────────────────────────────────────────────────

resource "vault_mount" "ssh_client_signer" {
  path        = var.mount_path
  type        = "ssh"
  description = "SSH Certificate Authority for Allen Control Systems demo — technician access to field devices"
}

# ── CA Key Pair Generation ─────────────────────────────────────────────────────
# Vault generates and stores the CA key pair internally.
# The private key never leaves Vault — only the public key is exported
# (to the target instance's TrustedUserCAKeys). This is the key differentiator
# vs. static key pairs: the private key is protected by Vault's seal mechanism.
#
# DEMO SIMPLIFICATION: In dev-server mode the seal is in-memory (no HSM, no
# auto-unseal). For production, protect the CA key with an HSM or cloud KMS
# auto-unseal (AWS KMS, Azure Key Vault, GCP Cloud KMS). See README §Production Deltas.

resource "vault_ssh_secret_backend_ca" "demo_ca" {
  backend              = vault_mount.ssh_client_signer.path
  generate_signing_key = true  # Vault generates the key pair internally
}

# ── Technician Signing Role ────────────────────────────────────────────────────
# This is the role the demo operator will use to issue short-lived SSH certs.
# Key parameters for the customer demo narrative:
#   - key_type = "ca"          → Certificate-based auth, not static keys
#   - allowed_users            → Certificate can only log in as demo-tech
#   - default_ttl              → Short-lived; expiry is enforcement, not revocation
#   - allow_user_certificates  → User (not host) cert mode

resource "vault_ssh_secret_backend_role" "technician" {
  backend  = vault_mount.ssh_client_signer.path
  name     = var.role_name
  key_type = "ca"

  # Principal(s) the cert is valid for — must match a user on the target host
  default_user  = var.demo_principal
  allowed_users = var.demo_principal

  # Certificate lifetime — tunable via variables for different demo scenarios
  # Must be strings in provider v4.x (e.g. "1h", "24h") or integer-as-string
  ttl     = tostring(var.cert_ttl)
  max_ttl = tostring(var.cert_max_ttl)

  # Restrict to user certificates only (not host certificates)
  allow_user_certificates = true
  allow_host_certificates = false

  # Only allow bare IPs/hostnames reachable from the demo env
  # Leaving allowed_domains empty — we are issuing user certs, not host certs
  allow_subdomains    = false
  allow_bare_domains  = false

  # Extensions included in every issued certificate
  # permit-pty is required for interactive SSH sessions
  # In provider v4.x the attribute is default_extensions (a map of string → string)
  default_extensions = {
    "permit-pty"              = ""
    "permit-agent-forwarding" = ""
  }
}
