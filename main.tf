# ---------------------------------------------------------------------------
# STEP 1: CONFIGURE
# Enable the SSH secrets engine and generate the CA keypair.
# The private CA key is generated inside Vault and never exposed.
# ---------------------------------------------------------------------------

resource "vault_mount" "ssh" {
  path        = var.ssh_mount_path
  type        = "ssh"
  description = "SSH CA for Allen Control Systems device fleet demo"
}

resource "vault_ssh_secret_backend_ca" "this" {
  backend              = vault_mount.ssh.path
  generate_signing_key = true  # Vault generates the CA keypair internally

  # generate_signing_key = true means:
  # - Private CA key is generated and sealed inside Vault's encrypted backend
  # - Public CA key is available via output (pushed to devices at provisioning)
  # - Private key never leaves Vault
}
