# ---------------------------------------------------------------------------
# EC2 TARGET INSTANCE
# A real AWS target to demonstrate Vault SSH CA certificate access end-to-end.
#
# Design intent:
#   - No static key pair is attached to the instance.
#     The entire access model is: Vault signs a cert → sshd verifies it.
#     No passwords, no long-lived keys, no shared secrets.
#   - The Vault CA public key is baked into the instance at launch via
#     user_data, exactly as it would be at the manufacture bench in a real
#     device fleet scenario.
#   - After boot the instance has zero live dependency on Vault.
#     Cert verification is entirely local to sshd.
# ---------------------------------------------------------------------------

data "aws_ami" "hc_base_ubuntu_2404" {
  filter {
    name   = "name"
    values = ["hc-base-ubuntu-2404-amd64-*"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
  most_recent = true
  owners      = ["888995627335"] # ami-prod account
}

resource "aws_security_group" "ssh_ca_demo" {
  name        = "vault-ssh-ca-demo"
  description = "Vault SSH CA demo - inbound SSH only, no static key required"

  ingress {
    description = "SSH via Vault-signed certificate"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.ssh_allowed_cidr
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "vault-ssh-ca-demo-sg"
    Demo = "ssh-ca"
  }
}

resource "aws_instance" "demo_target" {
  ami           = data.aws_ami.hc_base_ubuntu_2404.id
  instance_type = var.aws_instance_type

  vpc_security_group_ids = [aws_security_group.ssh_ca_demo.id]

  # Intentionally no key_name — access is exclusively via Vault-signed certs.
  # This is the demo's core point: no static credentials anywhere on the device.

  user_data = templatefile("${path.module}/scripts/user_data.sh.tpl", {
    ca_public_key = vault_ssh_secret_backend_ca.this.public_key
    demo_user     = var.allowed_principal
  })

  tags = {
    Name = "vault-ssh-ca-demo-target"
    Demo = "ssh-ca"
  }

  depends_on = [vault_ssh_secret_backend_ca.this]
}
