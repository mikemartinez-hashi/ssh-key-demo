# -----------------------------------------------------------------------------
# main.tf — Vault SSH CA Demo
# Provider configuration and foundational Vault setup (audit device).
# -----------------------------------------------------------------------------

terraform {
  required_version = ">= 1.5.0"

  # ── HCP Terraform Backend ──────────────────────────────────────────────────
  # State is stored in HCP Terraform. AWS credentials and Vault tokens are
  # sourced from HCP TF workspace variables (environment variable type).
  #
  # Execution mode: LOCAL — Terraform runs on your machine, NOT on HCP TF
  # infrastructure. This is required because the demo uses local-exec
  # provisioners and writes the operator key to ~/.ssh/.
  #
  # Set the workspace to "Local" execution mode in HCP TF:
  #   Workspace → Settings → General → Execution Mode → Local
  #
  # Required env vars before running:
  #   export TF_CLOUD_ORGANIZATION="your-hcp-tf-org-name"
  #   terraform login                     # one-time login to HCP TF
  #
  # Optional: override workspace name
  #   export TF_WORKSPACE="vault-ssh-ca-demo"
  #
  # The organization and workspace values below are defaults. You can override
  # them by setting TF_CLOUD_ORGANIZATION and TF_WORKSPACE env vars instead.
  cloud {
    # Override with: export TF_CLOUD_ORGANIZATION="<your-org>"
    # or set the organization name directly here as a string.
    # organization = "your-org-name-here"   # ← uncomment and fill in if preferred

    workspaces {
      # Override with: export TF_WORKSPACE="<workspace-name>"
      # or set a specific workspace name here.
      name = "vault-ssh-ca-demo"
    }
  }

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 4.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

# ── Vault Provider ─────────────────────────────────────────────────────────────
# Credentials sourced from HCP TF workspace environment variables:
#   VAULT_ADDR   → set as env var in HCP TF workspace (Environment Variables)
#   VAULT_TOKEN  → set as env var in HCP TF workspace (mark Sensitive)
#
# These are automatically injected into the local Terraform process when
# using local execution mode with a cloud backend.
# The var.vault_addr / var.vault_token variables act as fallback overrides.

provider "vault" {
  address   = var.vault_addr
  token     = var.vault_token
  namespace = var.vault_namespace != "" ? var.vault_namespace : null
}

# ── AWS Provider ───────────────────────────────────────────────────────────────
# AWS credentials sourced from HCP TF workspace environment variables:
#   AWS_ACCESS_KEY_ID     → set as env var in HCP TF workspace
#   AWS_SECRET_ACCESS_KEY → set as env var in HCP TF workspace (mark Sensitive)
#   AWS_SESSION_TOKEN     → set if using temporary credentials / assumed role
#
# No credentials are stored locally or in code. The HCP TF workspace
# injects them as environment variables during local execution.

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = var.tags
  }
}

# ── Vault Audit Device ─────────────────────────────────────────────────────────
# Enables a file-based audit log so the demo can show real issuance and
# revocation log entries. Required for the revoke-and-test.sh demo step.
#
# NOTE: In dev-server mode the audit log is written inside the Vault process
# directory. For the demo, we write to /tmp/vault-audit.log which is
# accessible without elevated permissions. In production use a persistent,
# append-only path (e.g., /var/log/vault/audit.log) on a secured host.

resource "vault_audit" "demo_file" {
  type = "file"
  path = "demo-file"

  options = {
    file_path = "/tmp/vault-audit.log"
  }
}
