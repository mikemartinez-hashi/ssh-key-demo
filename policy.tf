# ---------------------------------------------------------------------------
# ACCESS CONTROL
# Policy that grants certificate issuance rights.
# In production this policy would be attached to a human identity via SSO
# (OIDC, SAML, LDAP). For the demo, the root token implicitly has all rights.
# This shows what a real technician's policy would look like.
# ---------------------------------------------------------------------------

resource "vault_policy" "ssh_cert_issuer" {
  name = var.demo_policy_name

  policy = <<-EOT
    # Allow reading the CA public key (needed to push to devices at provisioning)
    path "${var.ssh_mount_path}/config/ca" {
      capabilities = ["read"]
    }

    # Allow signing certificates via the technician role (short TTL)
    path "${var.ssh_mount_path}/sign/${var.signing_role_name}" {
      capabilities = ["create", "update"]
    }

    # Allow signing certificates via the long-term role (dark fleet)
    path "${var.ssh_mount_path}/sign/${var.signing_role_name}-longterm" {
      capabilities = ["create", "update"]
    }

    # Allow reading audit logs (for the lineage/audit portion of the demo)
    path "sys/audit" {
      capabilities = ["read", "list"]
    }
  EOT
}

# Enable the file audit device so log entries are visible during the demo.
# In production this would ship to a SIEM. For the demo, logs go to stdout.
resource "vault_audit" "demo_log" {
  type = "file"

  options = {
    file_path = "stdout"
  }
}
