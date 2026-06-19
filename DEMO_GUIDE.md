# Vault SSH CA — Live Demo Guide

A step-by-step walkthrough for presenting the Vault SSH CA workflow to a customer.
Assumes Terraform has already been applied and the EC2 target is up.

---

## Pre-flight checklist (5 minutes before)

Open these in advance so you're not fumbling on stage:

- **Terminal 1** — exported env vars ready:
  ```bash
  export VAULT_ADDR="https://<your-cluster>.vault.hashicorp.cloud:8200"
  export VAULT_NAMESPACE="admin"
  export VAULT_TOKEN="<your token>"
  cd /path/to/ssh-key-demo
  vault status   # confirm you're connected
  ```
- **Terminal 2** — empty, ready for a side-by-side "look ma, no key" SSH attempt.
- **Browser tab 1** — HCP Vault portal, on the **Secrets Engines** view, with `ssh-client-signer/` already expanded.
- **Browser tab 2** — AWS console, EC2 → Instances, filtered to the demo target. Have the **Details** pane open so you can show "Key pair name: —" (empty).
- **Browser tab 3** — HCP Vault → **Monitoring** → Audit logs (or your streaming destination).

Smoke test the path before the customer joins:

```bash
./scripts/connect-ec2.sh
exit
```

If that connects cleanly, you're ready.

---

## The story arc (what you're proving)

You're proving four things, in order:

1. **The EC2 instance has no static credentials.** No key pair, no password.
2. **Vault is the only thing that can grant access.** It issues a short-lived signed certificate.
3. **The instance verifies the cert offline.** No callback to Vault. Works in air-gapped/dark-fleet scenarios.
4. **Revocation is instant, centralized, and auditable.** No device touch required.

---

## STEP 1 — Show the target has no keys (90 seconds)

**Switch to the AWS console tab.**

> "Before I touch Vault, I want you to see the target. This is a real EC2
> instance, running right now in our AWS account."

Point to the instance details panel and call out:

- **Instance state:** running
- **Key pair name:** *(empty)* ← spend a beat here
- **AMI:** the hardened Ubuntu 24.04 base image

> "Notice the key pair field. It's empty. When I launched this instance I
> attached no SSH key. That's intentional — and it's the whole point of this
> demo. There is no static credential anywhere on this box that grants SSH
> access. If you tried to SSH in right now with a normal keypair, you'd get
> rejected."

**Do this — the dramatic moment** (tested, works cleanly). In Terminal 2:

```bash
ssh ubuntu@<ec2-public-ip>
```

You'll get:
```
Permission denied (publickey).
```

> "Right. The default Ubuntu user, no keys configured, gets nothing. There
> is no way into this box with a static credential. So how does anyone
> ever get in?"

Cue the transition to Vault.

---

## STEP 2 — Show Vault is the trust anchor (2 minutes)

**Switch to the HCP Vault portal.**

Navigate: **Secrets Engines → ssh-client-signer**

> "This is the SSH Certificate Authority we set up in Vault. Think of it as a
> mini certificate authority — but for SSH, not TLS. Vault holds a private
> signing key that never leaves this cluster. I can show you the public key
> any time, but the private key is sealed inside Vault's storage backend.
> Even I can't extract it."

Click into **Configuration → CA**. Show the public key.

> "This public key — and only this public key — was baked onto the EC2
> instance at launch. The instance trusts any certificate that Vault's
> private key signs. That's the entire trust relationship."

Click into **Roles**. Show the two roles:

- `technician-role` — TTL 1 hour
- `technician-role-longterm` — TTL 87600 hours (10 years)

> "We've defined two signing roles. One issues short-lived certs for
> connected technicians — one hour and they expire. The other is for the
> dark-fleet scenario: devices that ship into the field and may not have
> network connectivity for years. Vault can issue certs that match the
> operational reality of the device."

Click into **Access → Policies → ssh-cert-issuer**.

> "And this policy controls who can ask for a cert. In production this is
> bound to your SSO — OIDC, SAML, whatever. A technician logs in with
> their corporate identity, Vault checks the policy, and only then will it
> sign anything."

---

## STEP 3 — Authenticate and request a signed certificate (2 minutes)

**Switch to Terminal 1.**

> "Now I'm going to play the role of a technician who needs to SSH into
> this device. Watch what happens."

Run:

```bash
./scripts/connect-ec2.sh
```

As output streams, narrate each phase:

**[Step 3] AUTHENTICATE**
> "I'm authenticated to Vault. In production this happens through your IdP
> — Okta, Entra ID, Ping, whatever you use. For the demo I'm using a
> token, but conceptually it's the same: Vault knows who I am, and it
> knows what policy I have."

**[Step 4] SIGN**
> "I just generated a fresh SSH keypair on my laptop. I sent only the
> public key to Vault. Vault signed it and handed me back a certificate.
> Look at the details: it's bound to the `demo-tech` principal, it expires
> in one hour, and it's signed by the CA the device already trusts."

Pause on the `ssh-keygen -L` output and read out the **Valid:**, **Principals:**, and **Signing CA:** lines.

> "My private key never left my laptop. Vault never saw it. The cert is
> useless without it. And the cert itself expires in one hour — even if
> someone stole it, they'd have a one-hour window."

**[Step 5] CONNECT**
> "Now I SSH to the instance. The instance has never talked to Vault. It
> doesn't need to. It checks the certificate signature against the CA
> public key it already has, sees that Vault signed it, sees that I match
> the allowed principal, and lets me in."

When the prompt lands inside the EC2 instance:

```
=== CONNECTED TO EC2 INSTANCE ===
User:     demo-tech
Hostname: ip-10-0-x-x
Time:     ...
```

> "I'm in. No static key, no password, no shared secret. Just a
> Vault-signed cert that's good for one hour. When this session ends and
> the cert expires, there's nothing left on the device or my laptop that
> would let anyone back in. That's the entire model."

Exit out:

```bash
exit
```

---

## STEP 4 — Show the audit trail (90 seconds)

**Switch to the HCP Vault Monitoring / Audit tab.**

> "Every cert Vault issues is logged. Who asked for it, when, which role,
> which principal. Full forensic lineage."

Find the most recent `ssh-client-signer/sign/technician-role` entry. Point out:

- The timestamp (matches what you just did)
- The auth method / identity that requested it
- The role used
- The principal it was issued for

> "If you're doing compliance — SOC 2, ISO 27001, whatever — this is your
> evidence trail. Every privileged session is tied to a Vault-signed cert,
> and every cert issuance is logged here. You can stream this to Splunk,
> Datadog, your SIEM, wherever your audit logs already live."

---

## STEP 5 — The dark-fleet variant (90 seconds)

**Back to Terminal 1.**

> "Quick variant: the dark fleet scenario. Suppose this isn't a server in
> AWS — it's a piece of industrial equipment that ships to a customer site
> and goes offline. Technicians need SSH access years later with no
> network path back to Vault."

```bash
./scripts/connect-ec2.sh --longterm
```

When the signing step shows the TTL:

> "Same flow, but look at the cert TTL: 87,600 hours. Ten years. The
> device verifies this cert exactly the same way as the one-hour cert —
> it doesn't care about the TTL, it just checks the signature and the
> expiry. So you can match the cert lifetime to the operational reality
> of the device. Connected fleet: short TTL, regular re-issuance. Dark
> fleet: long TTL, but every issuance still goes through Vault and
> still gets logged."

Exit the session.

---

## STEP 6 — Revocation (2 minutes)

> "Last thing. Let's talk about the incident scenario. A technician
> leaves the company. Or their laptop gets stolen. Or you just need to
> cut access fast."

**Run the revocation script:**

```bash
./scripts/revoke-and-test.sh
```

This script targets the real EC2 instance end-to-end. It will (1) prove a cert can be issued, (2) delete the signing role in Vault, (3) prove no new cert can be issued, and (4) prove the previously-issued cert still SSHs into the EC2 box until its TTL expires.

Narrate the phases:

**Parts 1–2:** Vault refuses to sign new certs for that role.

> "I deleted the signing role in Vault. From this moment forward, nobody
> can get a new cert for this role. No matter what credentials they have,
> what they know about the system — they can't get Vault to sign anything
> for this role. New sessions are dead."

**Part 4 — the honest trade-off (live on the EC2 instance):**

The script SSHs back into the same EC2 instance using the cert that was already in `/tmp` *before* the role was revoked. It connects successfully and prints the hostname/time from inside the box.

> "Here's the part most vendors won't tell you. The cert I issued before
> the revocation? It still works. I just SSH'd into the instance using
> it — you saw the hostname. The instance doesn't know the role was
> deleted. It's offline by design. It only knows what's baked into its
> sshd config."

> "That's the trade-off. For a connected fleet with short TTLs, this
> window is minutes. For a dark fleet with long TTLs, you compensate
> with network controls — Boundary in front of it, ACLs, segmentation.
> This is a design conversation, not a Vault limitation. And the
> alternative — a system that claims instant revocation but lies about
> it — is worse."

**Post-demo reset:** the script deletes the signing role from Vault, so before your next run trigger a fresh `terraform apply` in HCP Terraform to recreate `technician-role`. Takes about 15 seconds.

---

## Closing summary (30 seconds)

Bring it back to the four claims:

> "So what you just saw:
>
> 1. The EC2 instance has no static keys. The only path in is a
>    Vault-signed cert.
> 2. Vault is the trust anchor. Every cert issuance goes through
>    policy and gets logged.
> 3. The instance verifies certs locally. It works offline, which
>    matters for your field devices.
> 4. Revocation is centralized and immediate at Vault. The TTL is the
>    knob you tune for how fast that propagates to already-issued
>    certs."

> "All of that is one secrets engine in Vault. Same Vault you'd use for
> database creds, PKI, KV — one platform, one audit pipeline, one
> policy model."

---

## Common questions to expect

| Question | Answer |
|---|---|
| "What if Vault is down when a technician needs access?" | Short-TTL certs cached on the technician's laptop still work until expiry. Long-TTL certs for dark-fleet work indefinitely offline. Vault availability matters for issuance, not verification. |
| "Can we restrict by source IP or commands?" | Yes. The signing role supports `allowed_extensions`, `source_addresses`, and `default_extensions` to bake constraints into every cert. |
| "How is this different from just rotating SSH keys?" | Key rotation needs to touch every device. Cert rotation needs to touch only Vault. The device side never changes after provisioning. |
| "What about host key verification — the other direction?" | Vault SSH CA also supports signing host keys, so clients verify they're talking to the right device. Same model, opposite direction. Easy follow-up demo if they care. |
| "Can we use this with Boundary?" | Yes. Boundary handles the human-to-network path (session brokering, recording), Vault handles the credential lifecycle. They're designed to work together. |
| "What happens to the cert if the user's laptop is compromised?" | Same as any credential compromise — but the blast radius is bounded by the TTL. With a one-hour TTL, the attacker has at most one hour. Compare that to an SSH key, which is good forever until you manually rotate. |

---

## Recovery moves if something goes wrong

| Failure | Move |
|---|---|
| `vault status` errors out | Check `VAULT_ADDR`, `VAULT_TOKEN`, `VAULT_NAMESPACE` in Terminal 1. Most common miss: `VAULT_NAMESPACE=admin`. |
| `connect-ec2.sh` hangs at the SSH step | EC2 cloud-init may not have finished. Wait 30s and retry. If still failing, SSH cloud-init status: check the security group allows your IP. |
| `terraform output ec2_target_public_ip` returns empty | Local working directory not linked to HCP TF workspace. Grab the IP from the HCP TF run output instead and hardcode in the script for the demo. |
| Revocation script fails part 1 | The earlier `connect-ec2.sh` run may not have saved keys to `/tmp/vault-ssh-demo`. Re-run `connect-ec2.sh` first. |
