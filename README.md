# 🔐 Vault SSH CA Demo — Allen Control Systems

**Option 2: Vault as SSH Certificate Authority**

A complete, live-demo-ready Terraform configuration proving HashiCorp Vault as a centralized SSH Certificate Authority. Demonstrates short-lived certificate issuance, centralized revocation with zero target-side changes, and full audit lineage — all requirements for field-device SSH access in defense/robotics environments.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    Demo Operator (you)                       │
│                                                             │
│  vault write ssh-client-signer/sign/technician-role         │
│           ↓ Vault signs the cert with CA private key        │
│  ssh -i demo_key -i demo_key-cert.pub demo-tech@<target>   │
└─────────────────────────────────────────────────────────────┘
         │                              │
         ▼                              ▼
┌─────────────────┐          ┌──────────────────────────────┐
│   Vault Dev     │          │   AWS EC2 (demo target)       │
│   Server        │          │                              │
│                 │◀─ CA pubkey in TrustedUserCAKeys        │
│  SSH Secrets    │          │  demo-tech user account       │
│  Engine (CA)    │          │  sshd validates cert sig      │
│                 │          │  against Vault CA pub key     │
│  Audit Log      │          │  Port 22: operator IP only    │
└─────────────────┘          └──────────────────────────────┘
```

**Key design points:**
- The CA private key **never leaves Vault** — only the public key is distributed
- Certificates are short-lived (1 hour default) — expiry is a second enforcement layer
- Revocation = CA key rotation — one command, zero target changes, immediate effect
- Every issuance and revocation is in Vault's tamper-evident audit log

---

## File Structure

```
ssh-ca-demo/
  main.tf                   ← Provider config + audit device
  ssh-ca.tf                 ← SSH engine mount, CA config, signing role
  policy.tf                 ← Vault policies + demo operator token
  target.tf                 ← EC2 instance, security group, cloud-init
  variables.tf              ← All configurable values
  outputs.tf                ← CA key, IPs, convenience commands
  templates/
    cloud-init.sh.tpl       ← EC2 bootstrap: creates demo-tech, configures sshd
  scripts/
    issue-and-connect.sh    ← Demo step 2: issue cert, SSH connect
    revoke-and-test.sh      ← Demo step 3: revoke CA, verify denial, show audit
    teardown.sh             ← Post-demo cleanup
  .gitignore                ← Excludes all secrets and state
  README.md                 ← This file
```

---

## Pre-Flight Checklist

Run through this **before the customer arrives**. Each step takes 1–2 minutes.

---

### 0. One-time HCP Terraform setup

> Skip this if you've already done it for this project.

**a. Log in to HCP TF from the CLI**
```bash
terraform login
# Opens browser → log in to app.terraform.io → paste the generated token
```

**b. Create the workspace in your HCP TF org**

Either via the HCP TF UI or CLI:
```bash
# UI path: app.terraform.io → New Workspace → CLI-Driven Workflow
# Workspace name: vault-ssh-ca-demo
```

**c. Set execution mode to Local**

> This is required. The demo uses `local-exec` provisioners and writes your operator key to `~/.ssh/` — these only work in local execution mode.

```
HCP TF UI: vault-ssh-ca-demo workspace → Settings → General → Execution Mode → Local → Save
```

**d. Add workspace variables (Environment Variable type)**

In the workspace → Variables → Add variable → **Environment variable**:

| Variable | Value | Sensitive? | Notes |
|---|---|---|---|
| `AWS_ACCESS_KEY_ID` | `AKIA...` | No | Your AWS access key |
| `AWS_SECRET_ACCESS_KEY` | `...` | **Yes** | Your AWS secret key |
| `AWS_SESSION_TOKEN` | `...` | **Yes** | Only if using temporary creds |
| `VAULT_ADDR` | `http://127.0.0.1:8200` | No | Update if using HCP Vault Dedicated |
| `VAULT_TOKEN` | `root` | **Yes** | Your Vault token |

Add these as **Terraform variables** (not env vars):

| Variable | Value | Notes |
|---|---|---|
| `operator_ip` | your IP (see below) | Required — scopes SSH security group |

> To find your IP: `curl -s https://checkip.amazonaws.com`

---

### 1. Start Vault dev server (terminal 1 — leave running)

```bash
vault server -dev -dev-root-token-id="root"
```

Expected output:
```
==> Vault server configuration:
     Api Address: http://127.0.0.1:8200
...
Root Token: root
```

> **⚠️ Dev-mode note for customer:** "We're using Vault dev-server for the demo environment. In production this would be an HCP Vault Dedicated cluster or self-managed Vault Enterprise. The SSH CA workflow is identical — only the cluster provisioning changes."

### 2. Set local env vars and init (terminal 2 — your working terminal)

```bash
# Point the TF CLI at your HCP TF org
export TF_CLOUD_ORGANIZATION="your-hcp-tf-org-name"   # ← replace with your org

# Workspace name (matches what you created in HCP TF)
export TF_WORKSPACE="vault-ssh-ca-demo"

# These come from HCP TF workspace variables — set them locally too for
# the demo scripts (which run outside of Terraform)
export VAULT_ADDR="http://127.0.0.1:8200"
export VAULT_TOKEN="root"
```

### 3. Terraform init + apply

```bash
cd /path/to/ssh-ca-demo
terraform init      # pulls providers, connects to HCP TF backend
terraform apply
```

Expected duration: **3–5 minutes** (EC2 bootstrap + SSH readiness check).

Expected final output block:
```
Apply complete! Resources: 12 added, 0 changed, 0 destroyed.

Outputs:

vault_ca_public_key = "ssh-rsa AAAA..."
vault_sign_endpoint = "ssh-client-signer/sign/technician-role"
target_public_ip    = "54.x.x.x"
audit_log_path      = "/tmp/vault-audit.log"
```

State is stored in HCP TF. View it at:
`https://app.terraform.io/app/<your-org>/workspaces/vault-ssh-ca-demo`

### 4. Export demo environment variables

```bash
# Paste the output of this command:
terraform output -raw export_env_command
```

Then run the exported commands:
```bash
export VAULT_ADDR="http://127.0.0.1:8200"
export VAULT_TOKEN="$(terraform output -raw demo_vault_token)"
export TARGET_IP="$(terraform output -raw target_public_ip)"
export DEMO_PRINCIPAL="demo-tech"
export MOUNT_PATH="ssh-client-signer"
export ROLE_NAME="technician-role"
```

### 5. Verify Vault and audit device

```bash
vault status
vault audit list
# Expected: demo-file/ at /tmp/vault-audit.log
```

---

## Live Demo Script (5 Steps)

> **Presenter tip:** Run each command yourself. Paste commands into a large-font terminal (font size 24+). Have this README on a second screen.

---

### Step 1 — Show the CA is Vault-managed

**What to say:**
> "Before we look at a single SSH command, let me show you where the CA lives. This is Vault's SSH secrets engine. The CA private key was generated inside Vault and has never left it."

**Commands:**
```bash
# Show the SSH mount is active
vault secrets list | grep ssh

# Show the CA public key (the private key is sealed inside Vault)
vault read ssh-client-signer/config/ca

# Show the signing role configuration
vault read ssh-client-signer/roles/technician-role
```

**Expected output highlights:**
```
key_type    ca
default_ttl 3600        ← 1-hour certs
allowed_users demo-tech  ← principal enforcement
```

---

### Step 2 — Issue a certificate and connect

**What to say:**
> "Now I'll play the role of a field technician. I authenticate to Vault — not to the device — and Vault signs a certificate. Watch how the device accepts it."

**Command:**
```bash
./scripts/issue-and-connect.sh
```

**Expected output:**
```
══════════════════════════════════════════════════
  🔐 Vault SSH CA Demo — Issue & Connect
══════════════════════════════════════════════════

▶ STEP 1: Generate demo operator SSH key pair
  ✅ New RSA 4096-bit key pair generated

▶ STEP 2: Request signed SSH certificate from Vault
  ✅ Certificate signed and saved to ~/.ssh/demo_key-cert.pub

  Certificate details:
        Type: ssh-rsa-cert-v01@openssh.com user certificate
        Public key: RSA-CERT SHA256:...
        Signing CA: RSA SHA256:...        ← This is Vault's CA
        Key ID: "vault-technician-role-..."
        Serial: 123456789
        Valid: from 2026-06-17T... to 2026-06-17T...  ← 1 hour window
        Principals: demo-tech
        Extensions: permit-pty permit-agent-forwarding

▶ STEP 3: Authenticate to target using Vault-issued certificate
  ✅ SSH session completed successfully

  Remote output:
  │ demo-tech              ← whoami: correct user, no static key used
  │ Tue Jun 17 19:30:00 UTC 2026
  │ ip-10-0-1-42           ← hostname of the target device
```

**Customer talking point:**
> "Notice: no password, no static key sent to the device. The device validated the certificate signature against Vault's CA public key — the same key that's now in `/etc/ssh/vault_ca.pub` on the target. The private half of that CA key is locked inside Vault."

---

### Step 3 — Revoke access via CA rotation

**What to say:**
> "Now imagine this technician should no longer have access — they've left the project, or the device is being decommissioned. One command in Vault revokes access to everything that CA signed. No changes to the device."

**Command:**
```bash
./scripts/revoke-and-test.sh
```

**Expected output (key sections):**

```
▶ STEP 1: Show current certificate metadata (before revocation)
  Type: ssh-rsa-cert-v01@openssh.com user certificate
  Valid: from ... to ...+1h      ← Still within validity window

▶ STEP 2: Rotate the Vault CA
  ⚡ This is the revocation event
  ✅ CA key rotated — all previously issued certificates are now cryptographically invalid

▶ STEP 3: Re-attempt SSH connection with the now-revoked certificate
  ╔═══════════════════════════════════════════════════════════════╗
  ║  🔒  ACCESS DENIED — Certificate Revoked via CA Rotation     ║
  ║      The old certificate is cryptographically invalid.        ║
  ║      The target device was NOT modified.                      ║
  ╚═══════════════════════════════════════════════════════════════╝

▶ STEP 4: Display Vault audit log — issuance and revocation lineage
  ── Cert issuance events ──────────────────
  {
    "time": "2026-06-17T19:30:01Z",
    "operation": "update",
    "path": "ssh-client-signer/sign/technician-role",
    "display_name": "token",
    "policies": ["ssh-cert-issuer", "ssh-cert-auditor", "ssh-ca-rotator"]
  }

  ── CA rotation events (revocation) ───────
  {
    "time": "2026-06-17T19:35:42Z",
    "operation": "update",
    "path": "ssh-client-signer/config/ca",
    "display_name": "token"
  }
```

**Customer talking point:**
> "Both events are in the audit log — issuance at 19:30, revocation at 19:35. This is the lineage record. If a device goes offline after field deployment and comes back online later, it will reject the old cert the moment the connection is attempted — because sshd will check the cert signature against the CA key, and the keys no longer match."

---

### Step 4 — Show the audit log in detail (optional deep-dive)

**What to say:**
> "For your compliance team — here's how you'd query the lineage of any specific access event."

**Commands:**
```bash
# Show all sign operations (every cert issuance)
jq 'select(.request.path == "ssh-client-signer/sign/technician-role")
    | {time, operation: .request.operation, client_token: .auth.client_token}' \
  /tmp/vault-audit.log

# Show the CA rotation event
jq 'select(.request.path == "ssh-client-signer/config/ca" and .request.operation == "update")
    | {time, operation: .request.operation}' \
  /tmp/vault-audit.log
```

---

### Step 5 — Teardown (run after the demo)

**Command:**
```bash
cd scripts && ./teardown.sh
```

Or manually:
```bash
terraform destroy
```

Both paths remove all AWS resources, Vault mounts, and local key files.

---

## Variables Reference

| Variable | Default | Description |
|---|---|---|
| `vault_addr` | `http://127.0.0.1:8200` | Vault server URL |
| `vault_token` | (env var) | Vault token — never hardcode |
| `vault_namespace` | `""` | For HCP Vault Dedicated / Enterprise |
| `mount_path` | `ssh-client-signer` | SSH engine mount path |
| `role_name` | `technician-role` | SSH signing role name |
| `demo_principal` | `demo-tech` | Linux username on target |
| `cert_ttl` | `3600` | Cert lifetime in seconds (1 hour) |
| `cert_max_ttl` | `86400` | Max cert lifetime (24 hours) |
| `aws_region` | `us-east-1` | AWS region |
| `instance_type` | `t3.micro` | EC2 instance size |
| `operator_ip` | **(required)** | Your IP — used for SSH security group |
| `demo_key_name` | `vault-ssh-ca-demo-operator` | AWS key pair name |

---

## Production Deltas

> These are simplifications made for demo clarity. Flag these honestly if the customer asks.

| Demo Setup | Production Equivalent |
|---|---|
| Vault dev server (`vault server -dev`) | HCP Vault Dedicated or Vault Enterprise with HA, auto-unseal, and persistent storage |
| In-memory CA key protection | CA key protected by HSM (AWS CloudHSM, Thales) or cloud KMS auto-unseal |
| CA rotation as revocation | Per-certificate CRL/OCSP revocation (granular, per-cert, no CA rotation needed) |
| EC2 in default VPC | Private subnet, no public IP, VPN or bastion for SSH |
| File audit device at `/tmp` | Persistent, encrypted audit log shipped to SIEM (Splunk, Datadog, Sumo Logic) |
| Single AWS region | Multi-region Vault replication for HA field connectivity |
| `0.0.0.0/0` egress on target | Egress restricted to required endpoints only |
| Self-signed SSH CA | CA cert signed by an enterprise PKI root for full chain validation |

### FedRAMP Boundary Note (for Allen Control Systems)

The FedRAMP High authorization boundary decision (HCP Vault Dedicated vs. self-managed Vault Enterprise) is a **separate confirmation step** with the customer's compliance team. This demo configuration is provider-agnostic at the SSH CA layer — only `main.tf` (provider block) and `target.tf` (compute resource) would differ. All `ssh-ca.tf` and `policy.tf` resources are identical.

---

## Troubleshooting

### SSH connection fails with "Permission denied (publickey)"
1. Verify the cert principal matches: `ssh-keygen -L -f ~/.ssh/demo_key-cert.pub`
2. Confirm `demo-tech` user exists on target: check cloud-init log via EC2 console
3. Verify sshd restarted with new CA: `sudo systemctl status sshd` on target
4. Check `TrustedUserCAKeys` line in `/etc/ssh/sshd_config` on target

### revoke-and-test.sh: SSH still succeeds after rotation
- sshd validates the CA key at connection time — if an existing session is open, it won't be affected until the next connection attempt
- Close any existing SSH sessions and retry

### Vault audit log is empty
- Confirm audit device is enabled: `vault audit list`
- If Vault is on a remote host, the log is on that host — SSH to it to view

### terraform apply fails on vault_ssh_secret_backend_ca
- Confirm Vault is running: `vault status`
- Confirm VAULT_TOKEN is the root token for dev server: `export VAULT_TOKEN="root"`
- Confirm VAULT_ADDR matches: `echo $VAULT_ADDR`

---

## Acceptance Criteria Checklist

- [ ] `terraform apply` succeeds with no manual intervention (beyond providing `operator_ip`)
- [ ] `./scripts/issue-and-connect.sh` results in a successful SSH session using a Vault-issued certificate, not a static key
- [ ] `./scripts/revoke-and-test.sh` results in a failed SSH connection after revocation, with no changes to the target instance
- [ ] Audit log entries for both issuance and revocation are retrievable and human-readable
- [ ] README walks through the exact live-demo script in order with expected output
- [ ] `terraform destroy` + `teardown.sh` leaves no orphaned cloud resources, Vault mounts, or local cert files

---

*Built by Antigravity · HashiCorp Vault SSH CA Demo · Allen Control Systems*
