variable "ssh_mount_path" {
  description = "Mount path for the SSH secrets engine."
  type        = string
  default     = "ssh-client-signer"
}

variable "signing_role_name" {
  description = "Name of the SSH CA signing role."
  type        = string
  default     = "technician-role"
}

variable "allowed_principal" {
  description = "SSH principal (username) that the signed certificate will be valid for on target devices."
  type        = string
  default     = "demo-tech"
}

variable "technician_cert_ttl" {
  description = "TTL for short-lived technician certificates (connected fleet). Example: '1h', '30m'."
  type        = string
  default     = "1h"
}

variable "device_cert_ttl" {
  description = "TTL for long-lived device certificates (offline/dark fleet). Example: '87600h' = 10 years."
  type        = string
  default     = "87600h"
}

variable "demo_policy_name" {
  description = "Name of the Vault policy granting certificate issuance rights."
  type        = string
  default     = "ssh-cert-issuer"
}

variable "enable_audit_device" {
  description = <<-EOT
    Whether to enable a file audit device on Vault. HCP Vault rejects audit-device
    creation via the API (audit is managed centrally), so this must stay false for
    HCP Vault runs. Set true only when pointing at a self-managed Vault you control.
  EOT
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# AWS — EC2 target instance
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region to deploy the demo EC2 target instance."
  type        = string
  default     = "us-east-1"
}

variable "aws_instance_type" {
  description = "EC2 instance type for the demo target."
  type        = string
  default     = "t3.micro"
}

variable "ssh_allowed_cidr" {
  description = "CIDR blocks allowed to reach the demo instance on port 22. Restrict to your IP in production."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
