terraform {
  required_version = "~> 1.9"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 4.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Vault provider is intentionally empty.
# HCP Terraform dynamic provider credentials inject VAULT_ADDR, VAULT_TOKEN,
# and VAULT_NAMESPACE at run time via the Vault Config variable set
# (TFC_VAULT_PROVIDER_AUTH=true, TFC_VAULT_ADDR, TFC_VAULT_NAMESPACE,
# TFC_VAULT_RUN_ROLE). Hardcoding address/token here breaks that flow.
provider "vault" {}

# AWS provider is similarly minimal. Credentials come from HCP Terraform
# (dynamic credentials or workspace env vars). Region is the one knob we
# expose so the demo can be retargeted without touching code.
provider "aws" {
  region = var.aws_region
}
