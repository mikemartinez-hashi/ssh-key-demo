# ---------------------------------------------------------------------------
# STEP 3 + 4: AUTHENTICATE and SIGN
# Signing roles define what kind of certificate Vault will issue.
# Two roles show the TTL difference between connected vs. dark-fleet devices.
# ---------------------------------------------------------------------------

# Role for connected technicians: short TTL, routine access
resource "vault_ssh_secret_backend_role" "technician" {
  name    = var.signing_role_name
  backend = vault_mount.ssh.path

  key_type = "ca" # CA mode: Vault signs the technician's public key

  # Who the cert is valid for on the target device.
  # Must match a user account on the device (sshd enforces this).
  allowed_users          = var.allowed_principal
  allowed_users_template = false
  default_user           = var.allowed_principal
  default_user_template  = false

  # Force the principal at the role level. With this combination, every cert
  # signed by this role embeds 'demo-tech' as the principal regardless of
  # what the caller passes (or omits) in valid_principals. ssh-keygen -L
  # will show 'Principals: demo-tech' on every cert.
  allow_empty_principals = false

  ttl     = var.technician_cert_ttl
  max_ttl = var.technician_cert_ttl

  # Allow the cert to extend the SSH agent (required for some tooling)
  allow_user_certificates = true

  # Bake permit-pty into every cert so interactive sessions work without
  # the caller having to ask for it. Shows up under 'Extensions' in
  # ssh-keygen -L instead of '(none)'.
  default_extensions = {
    permit-pty = ""
  }
}

# Role for long-lived offline device access: TTL matches operational reality
# Dark-fleet scenario: device ships, goes offline, technician needs SSH access
# years later with no network path back to Vault.
resource "vault_ssh_secret_backend_role" "device_longterm" {
  name    = "${var.signing_role_name}-longterm"
  backend = vault_mount.ssh.path

  key_type = "ca"

  allowed_users          = var.allowed_principal
  allowed_users_template = false
  default_user           = var.allowed_principal
  default_user_template  = false
  allow_empty_principals = false

  # Long TTL: set to match the device's expected operational lifetime.
  # Default here is 10 years. Adjust via var.device_cert_ttl.
  # Note: cert validity depends on device clock accuracy over this window.
  ttl     = var.device_cert_ttl
  max_ttl = var.device_cert_ttl

  allow_user_certificates = true

  default_extensions = {
    permit-pty = ""
  }
}
