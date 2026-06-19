# Vault SSH CA Demo — Allen Control Systems

SSH Certificate Authority workflow demo using Vault and Terraform.
Maps directly to the five-step workflow on slide 3 of the deck.

---

## Prerequisites

- Terraform `~> 1.9`
- Vault CLI installed and on your PATH
- `jq` (for JSON parsing in the scripts)
- A running Vault dev server (instructions below)
- **Docker** — for the local container demo path (optional if using EC2)
- **AWS credentials** — for the EC2 demo path (optional if using Docker)

---

## Quick Start

### 1. Start Vault dev server

```bash
vault server -dev -dev-root-token-id=root
```

Leave this running in a separate terminal. The dev server starts unsealed
with a root token of `root`. This is appropriate for demos only.

In a second terminal, set environment variables:

```bash
export VAULT_ADDR="http://127.0.0.1:8200"
export VAULT_TOKEN="root"
```

Verify Vault is running:

```bash
vault status
```

Expected output:
```
Key             Value
---             -----
Seal Type       shamir
Initialized     true
Sealed          false
...
```

---

### 2. Deploy the Vault configuration via Terraform

```bash
terraform init
terraform apply -auto-approve
```

Expected output (abbreviated):
```
vault_mount.ssh: Creating...
vault_mount.ssh: Creation complete
vault_ssh_secret_backend_ca.this: Creating...
vault_ssh_secret_backend_ca.this: Creation complete
vault_ssh_secret_backend_role.technician: Creating...
vault_ssh_secret_backend_role.device_longterm: Creating...
vault_policy.ssh_cert_issuer: Creating...
vault_audit.demo_log: Creating...

Apply complete! Resources: 6 added.

Outputs:

ca_public_key = "ecdsa-sha2-nistp256 AAAA..."
provisioning_instructions = <<EOT
  === STEP 2: PROVISION (one-time, per device) ===
  Add the following to /etc/ssh/sshd_config on each target device:
    TrustedUserCAKeys /etc/ssh/vault_ca.pub
  ...
EOT
```

**What to say at this point:**

> "Everything you just saw Terraform create is what would normally be done once
> by your platform team when Vault is first deployed. The CA keypair was
> generated inside Vault — I never saw the private key, and neither did
> Terraform. It's sealed in Vault's encrypted backend."

---

### 3. Step 2: Provision — bootstrap device trust

```bash
chmod +x scripts/*.sh
./scripts/setup-target.sh
```

This script:
- Pulls the CA public key from Vault
- Starts a Docker container simulating a target device
- Writes the CA public key into the container's sshd config as `TrustedUserCAKeys`
- Restarts sshd

Expected output (abbreviated):
```
[1/5] Fetching CA public key from Vault...
      CA public key retrieved.

[2/5] Starting demo target device (Docker container)...
      Container started: allen-control-demo-device (SSH on port 2222)

[4/5] Writing CA public key to device sshd config...
[5/5] Reloading sshd config...

STEP 2 COMPLETE: Device trust bootstrapped
The container is now running sshd.
It trusts any SSH certificate signed by Vault's CA.
It has NO live connection to Vault — trust is baked in.
```

**What to say at this point:**

> "This is the one-time provisioning step. In your world this happens at the
> manufacture bench or during a service install — any time the device is in
> your hands. After this the device is ready to ship. It never needs to contact
> Vault again to validate access."

---

### 4. Steps 3, 4, 5: Issue a cert and connect

```bash
./scripts/issue-and-connect.sh
```

Expected output (abbreviated):
```
[Step 3] AUTHENTICATE — technician hits Vault via SSO
  Technician's public key (will be sent to Vault for signing):
  ssh-ed25519 AAAA...

[Step 4] SIGN — Vault signs the technician's public key
  Signed certificate issued.
  Serial:    16:bb:...
  TTL:       3600 seconds

  Certificate details (ssh-keygen -L):
          Type: ecdsa-sha2-nistp256-cert-v01@openssh.com user certificate
          Public key: ED25519-CERT ...
          Signing CA: ECDSA ...
          Valid: from 2026-06-19T... to 2026-06-19T...
          Principals: demo-tech

  [AUDIT] Vault has logged this cert issuance.

[Step 5] CONNECT — SSH to device using the signed certificate

  === CONNECTED TO DEVICE ===
  User:     demo-tech
  Hostname: <container-id>
  Time:     Fri Jun 19 ...
  Access granted via Vault-signed certificate.
  Device verified the cert locally. Vault was not contacted.
  ==========================
```

**What to say at this point:**

> "The technician authenticated to Vault through your SSO. Vault signed their
> public key and returned a certificate. Then they SSH'd to the device — which
> is offline, no network, no callback to Vault — and the device verified the
> signature against the CA key it already trusts from provisioning. That's the
> entire runtime flow. The device has no live dependency on Vault at all."

To demonstrate the long-lived dark fleet variant:

```bash
./scripts/issue-and-connect.sh --longterm
```

The certificate TTL will show as 87,600 hours (10 years) instead of 1 hour,
demonstrating the configurable TTL for offline devices that ship and never
reconnect.

---

### 5. Revocation demo

```bash
./scripts/revoke-and-test.sh
```

Expected output (abbreviated):
```
[1/4] Confirming cert issuance works before revocation...
  Cert issuance: OK (access currently active)

[2/4] INCIDENT: Revoking access — deleting signing role from Vault
  Role deleted. Vault will now refuse to sign certs for this role.

[3/4] Attempting cert issuance after revocation...
  Result: DENIED
  Vault output: Error writing data to ssh-client-signer/sign/technician-role:
  Error making API request... no handler for route 'ssh-client-signer/sign/technician-role'

[4/4] HONEST TRADE-OFF: Testing already-issued cert on offline device
  Result: STILL CONNECTED (cert TTL has not expired)

  This is the trade-off we showed on slide 5.
  Vault's side: revocation is done. No new certs will be issued.
  Device's side: it still trusts the existing cert until TTL expires.
```

**What to say at this point:**

> "New cert issuance is blocked immediately, with no device touch. Any
> technician trying to get credentials for this role gets a denial from Vault.
> The already-issued cert on the device still works until its TTL expires —
> that's the honest trade-off we talked about on the slide. For your dark
> fleet, short TTLs where operationally acceptable, combined with Boundary for
> the human access path, is how you close that window."

---

---

## HCP Terraform + HCP Vault deployment

This configuration is built to run cleanly in HCP Terraform against HCP Vault
using **dynamic provider credentials** — no static Vault tokens, no AWS access
keys checked into the workspace.

### Required variable set (Vault)

A variable set (e.g. `Vault Config`) scoped to the workspace must provide the
following **environment** variables. HCP Terraform translates these into
`VAULT_ADDR`, `VAULT_TOKEN`, and `VAULT_NAMESPACE` at run time:

| Env variable | Value | Notes |
|---|---|---|
| `TFC_VAULT_PROVIDER_AUTH` | `true` | Enables dynamic credentials |
| `TFC_VAULT_ADDR` | HCP Vault cluster URL | Sensitive |
| `TFC_VAULT_NAMESPACE` | `admin` | Or your tenant namespace |
| `TFC_VAULT_RUN_ROLE` | `tfc-admin-role` | Vault role bound to TFC workload identity |

The bound Vault role (`TFC_VAULT_RUN_ROLE`) must have a policy that grants:

```hcl
path "sys/mounts/ssh-client-signer"        { capabilities = ["create","read","update","delete"] }
path "sys/mounts/ssh-client-signer/tune"   { capabilities = ["update"] }
path "ssh-client-signer/config/ca"         { capabilities = ["create","read","update","delete"] }
path "ssh-client-signer/roles/*"           { capabilities = ["create","read","update","delete"] }
path "sys/policies/acl/ssh-cert-issuer"    { capabilities = ["create","read","update","delete"] }
```

If the workspace apply fails with 403s, check this policy first.

### AWS credentials

Either a parallel dynamic-credentials var set (`TFC_AWS_*`) or workspace-scoped
`AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` env vars. The `provider "aws"`
block only sets `region`.

### Audit device

`var.enable_audit_device` defaults to `false`. **Keep it false for HCP Vault**
— HCP Vault rejects audit-device creation via the API. Audit logs are surfaced
through the HCP portal and audit-streaming destinations.

### Local script execution against HCP Vault

`scripts/connect-ec2.sh`, `setup-target.sh`, and `revoke-and-test.sh` run from
your laptop, not from HCP Terraform. To hit HCP Vault, export:

```bash
export VAULT_ADDR="https://<your-cluster>.vault.hashicorp.cloud:8200"
export VAULT_NAMESPACE="admin"
export VAULT_TOKEN="<short-lived token from HCP portal or auth method>"
```

Without `VAULT_NAMESPACE`, `vault write ssh-client-signer/sign/...` returns 404.

---

## EC2 demo path (real cloud target)

This is the live version of the demo: a real AWS instance with no static SSH key,
access gated entirely by Vault-signed certificates.

### Prerequisites

AWS credentials must be available to Terraform (environment variables, AWS profile,
or instance role). The instance uses the internal `hc-base-ubuntu-2404` AMI
(owner `888995627335`) — you must be in an account with access to that AMI.

### What gets created

| Resource | Purpose |
|---|---|
| `aws_instance.demo_target` | Ubuntu 24.04 instance, no key pair attached |
| `aws_security_group.ssh_ca_demo` | Allows SSH (port 22) inbound, all outbound |
| `user_data.sh.tpl` | Bakes in the Vault CA public key at launch |

The `user_data` script runs at boot and:
1. Creates the `demo-tech` user (matches `var.allowed_principal`)
2. Writes the Vault CA public key to `/etc/ssh/vault_ca.pub`
3. Drops `/etc/ssh/sshd_config.d/00-vault-ca.conf` — `TrustedUserCAKeys`, `PubkeyAuthentication yes`, `PasswordAuthentication no`
4. Reloads sshd

After boot the instance **never contacts Vault again**. That's the point.

### Running the EC2 demo

```bash
# 1. Apply Terraform (Vault + EC2)
terraform init
terraform apply -auto-approve

# 2. Confirm the instance is reachable (wait ~60s for cloud-init)
terraform output ec2_target_public_ip

# 3. Issue a Vault-signed cert and SSH in
chmod +x scripts/*.sh
./scripts/connect-ec2.sh

# 4. Long-TTL variant (dark fleet scenario)
./scripts/connect-ec2.sh --longterm
```

Expected output (abbreviated):

```
[Step 3] AUTHENTICATE — technician hits Vault via SSO
  Technician's public key: ssh-ed25519 AAAA...

[Step 4] SIGN — Vault signs the technician's public key
  Signed certificate issued.
  Serial:    16:bb:...
  TTL:       3600 seconds

[Step 5] CONNECT — SSH to EC2 instance using the signed certificate
  The EC2 instance was configured to trust the Vault CA at launch.
  It has no static key pair. It has never contacted Vault since boot.

  === CONNECTED TO EC2 INSTANCE ===
  User:     demo-tech
  Hostname: ip-10-0-x-x
  Time:     Thu Jun 19 ...
  Access granted via Vault-signed certificate.
  No static SSH key. No password. Only Vault.
  =================================
```

**What to say at this point:**

> "This is a real AWS instance — not a container, not a simulation. I attached
> no key pair when it launched. The only way in is a certificate signed by Vault.
> Watch: I delete the signing role from Vault and that's it — no new sessions,
> no device touch required, no key rotation, no SSH config changes on the box."

### Restricting SSH access by IP

By default `ssh_allowed_cidr` is `["0.0.0.0/0"]`. For field demos, lock it down:

```bash
terraform apply -var='ssh_allowed_cidr=["<your-ip>/32"]'
```

---

### 6. Teardown

```bash
./scripts/teardown.sh
```

Removes the Docker container, local credential files, and all Vault resources
via `terraform destroy`. Leaves no orphaned resources.

---

## Variables

| Variable | Default | Purpose |
|---|---|---|
| `ssh_mount_path` | `ssh-client-signer` | SSH engine mount path |
| `signing_role_name` | `technician-role` | Signing role name |
| `allowed_principal` | `demo-tech` | SSH principal on target device |
| `technician_cert_ttl` | `1h` | TTL for connected technician certs |
| `device_cert_ttl` | `87600h` | TTL for offline device certs (10yr) |
| `demo_policy_name` | `ssh-cert-issuer` | Vault policy name |
| `enable_audit_device` | `false` | Enable file audit device. Leave false for HCP Vault. |
| `aws_region` | `us-east-1` | AWS region for the EC2 target |
| `aws_instance_type` | `t3.micro` | EC2 instance type |
| `ssh_allowed_cidr` | `["0.0.0.0/0"]` | CIDRs allowed inbound on port 22 |

Override via `-var` or a `.tfvars` file. Never commit credential values.

---

## Production delta

This demo simplifies several things that would be different in a real deployment:

| Demo | Production |
|---|---|
| Vault dev server (single node, in-memory) | Vault Enterprise HA cluster, auto-unseal via KMS or HSM |
| Root token for auth | SSO integration (OIDC/SAML/LDAP), short-lived tokens |
| Docker container as target device | Actual device fleet with sshd baseline config |
| Role deletion for revocation | CA rotation or CRL, depending on incident severity |
| Logs to stdout | Audit device shipping to SIEM |
| Single signing role | Roles per device class, team, and compliance tier |

---

## File structure

```
ssh-ca-demo/
  versions.tf              # Provider constraints (Vault + AWS)
  main.tf                  # SSH secrets engine mount + CA config (Step 1)
  ssh-ca.tf                # Signing roles: technician + long-term (Steps 3-4)
  policy.tf                # Vault policy + audit device
  ec2.tf                   # EC2 target instance (real cloud demo)
  variables.tf             # All configurable inputs
  outputs.tf               # CA public key, EC2 IP, provisioning instructions
  scripts/
    user_data.sh.tpl       # EC2 bootstrap: creates demo-tech user, bakes in CA trust
    setup-target.sh        # Step 2: provision device trust (Docker path)
    issue-and-connect.sh   # Steps 3-4-5: auth, sign, connect (Docker path)
    connect-ec2.sh         # Steps 3-4-5: auth, sign, connect (EC2 path)
    revoke-and-test.sh     # Incident response and revocation
    teardown.sh            # Full cleanup
  README.md
```
