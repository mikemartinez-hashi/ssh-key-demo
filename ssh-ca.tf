# ---------------------------------------------------------------------------
# STEP 3 + 4: AUTHENTICATE and SIGN
# Signing roles define what kind of certificate Vault will issue.
# Two roles show the TTL difference between connected vs. dark-fleet devices.
# ---------------------------------------------------------------------------

# Role for connected technicians: short TTL, routine access
resource "vault_ssh_secret_backend_role" "technician" {
  name    = var.signing_role_name
  backend = vault_mount.ssh.path

  key_type = "ca"  # CA mode: Vault signs the technician's public key

  # Who the cert is valid for on the target device.
  # Must match a user account on the device (sshd enforces this).
  allowed_users = var.allowed_principal
  default_user  = var.allowed_principal

  # Short TTL for routine connected-fleet technician access.
  # After expiry the cert is rejected; technician requests a new one from Vault.
  ttl     = var.technician_cert_ttl
  max_ttl = var.technician_cert_ttl

  # Allow the cert to extend the SSH agent (required for some tooling)
  allow_user_certificates = true

  # Optional constraints that can be baked into every cert:
  # - Restrict source IPs (technician laptop ranges)
  # - Restrict allowed commands (read-only diagnostic commands only)
  # Uncomment and configure these for a production deployment:
  #
  # allowed_extensions = "permit-pty"
  # default_extensions = {
  #   permit-pty = ""
  # }
}

# Role for long-lived offline device access: TTL matches operational reality
# This is the dark-fleet scenario Justin described: device ships, goes offline,
# technician needs SSH access years later with no network path back to Vault.
resource "vault_ssh_secret_backend_role" "device_longterm" {
  name    = "${var.signing_role_name}-longterm"
  backend = vault_mount.ssh.path

  key_type      = "ca"
  allowed_users = var.allowed_principal
  default_user  = var.allowed_principal

  # Long TTL: set to match the device's expected operational lifetime.
  # Default here is 10 years. Adjust via var.device_cert_ttl.
  # Note: cert validity depends on device clock accuracy over this window.
  ttl     = var.device_cert_ttl
  max_ttl = var.device_cert_ttl

  allow_user_certificates = true
}
