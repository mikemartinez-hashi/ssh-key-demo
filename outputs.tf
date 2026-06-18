# -----------------------------------------------------------------------------
# outputs.tf — Vault SSH CA Demo
# Key values needed to run the demo scripts and narrate the flow to customers.
# -----------------------------------------------------------------------------

# ── Vault SSH CA ──────────────────────────────────────────────────────────────

output "vault_ca_public_key" {
  description = "The Vault-generated CA public key. This is what gets pushed to TrustedUserCAKeys on the target. Display this to the customer to show the CA is Vault-managed."
  value       = vault_ssh_secret_backend_ca.demo_ca.public_key
}

output "vault_mount_path" {
  description = "The Vault path where the SSH secrets engine is mounted."
  value       = vault_mount.ssh_client_signer.path
}

output "vault_role_name" {
  description = "The signing role name. Used in vault write commands during the demo."
  value       = vault_ssh_secret_backend_role.technician.name
}

output "vault_sign_endpoint" {
  description = "Full Vault API path for signing SSH public keys. Used in issue-and-connect.sh."
  value       = "${vault_mount.ssh_client_signer.path}/sign/${vault_ssh_secret_backend_role.technician.name}"
}

# ── Demo Operator Token ───────────────────────────────────────────────────────

output "demo_vault_token" {
  description = "Scoped Vault token for the demo operator. Set as VAULT_TOKEN before running demo scripts. Sensitive — do not display in customer-facing screen shares without warning."
  value       = vault_token.demo_operator.client_token
  sensitive   = true
}

# ── Target Instance ───────────────────────────────────────────────────────────

output "target_instance_id" {
  description = "AWS EC2 instance ID of the demo target."
  value       = aws_instance.demo_target.id
}

output "target_public_ip" {
  description = "Public IP address of the demo target instance."
  value       = aws_instance.demo_target.public_ip
}

output "target_ami" {
  description = "AMI used for the demo target (Amazon Linux 2023)."
  value       = aws_instance.demo_target.ami
}

output "backup_key_path" {
  description = "Local path to the emergency backup private key (NOT used in the demo flow — cert auth only). Keep this secure."
  value       = pathexpand("~/.ssh/${var.demo_key_name}.pem")
}

# ── Convenience Commands ──────────────────────────────────────────────────────

output "export_env_command" {
  description = "Run this after terraform apply to set the environment variables needed by the demo scripts."
  value       = <<-EOT
    # Copy and run these exports before running demo scripts:
    export VAULT_ADDR="${var.vault_addr}"
    export VAULT_TOKEN="$(terraform output -raw demo_vault_token)"
    export TARGET_IP="$(terraform output -raw target_public_ip)"
    export DEMO_PRINCIPAL="${var.demo_principal}"
    export MOUNT_PATH="${var.mount_path}"
    export ROLE_NAME="${var.role_name}"
  EOT
}

output "demo_ssh_cert_sign_command" {
  description = "Example vault write command to sign an SSH certificate (run after setting env vars)."
  value       = "vault write -field=signed_key ${var.mount_path}/sign/${var.role_name} public_key=@~/.ssh/demo_key.pub > ~/.ssh/demo_key-cert.pub"
}

output "demo_ssh_connect_command" {
  description = "Example SSH command using the Vault-issued certificate."
  value       = "ssh -i ~/.ssh/demo_key -i ~/.ssh/demo_key-cert.pub -o StrictHostKeyChecking=no ${var.demo_principal}@$(terraform output -raw target_public_ip)"
}

# ── Audit Device ──────────────────────────────────────────────────────────────

output "audit_log_path" {
  description = "Path to the Vault audit log file on the Vault server. Tail this during the demo to show real-time issuance and revocation events."
  value       = "/tmp/vault-audit.log"
}

output "audit_device_path" {
  description = "Vault audit device path (useful for verification: vault audit list)."
  value       = vault_audit.demo_file.path
}
