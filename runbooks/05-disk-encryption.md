# 05 — Disk encryption (decide before you install the OS)

**Goal:** decide, once, whether this laptop's disk is readable by whoever picks it up.
**Time:** 30 min, at install time. **Destructive if applied to a running system.**

## The honest summary

On this machine the root filesystem is **plain ext4, no LUKS**. That is the one thing in
this whole setup I would not reproduce. A login password protects a *running* system; it
does nothing for a powered-off laptop. Anyone can pull the NVMe, mount it, and read every
file in a minute.

**It cannot be fixed after the fact.** `cryptsetup reencrypt` needs an unmounted
filesystem; a live root cannot be encrypted in place. The only real paths are a reinstall
or an offline shrink-and-convert, which on a working machine is slower and riskier than
reinstalling. So this module is a *decision*, and it belongs before module 10.

## Do — at install time

1. Boot the Ubuntu 24.04 installer. On the **Installation type** screen choose
   **"Erase disk and install Ubuntu"**, then **Advanced features… → LVM with encryption**
   (or tick **"Encrypt the new Ubuntu installation for security"** on the manual partitioner).
2. Pick a passphrase that survives being typed on a laptop keyboard at 7 a.m. with cold
   hands. There is no recovery if you forget it — only the recovery key you write down next.
3. **Write the recovery key down and store it off the machine.** Where the installer offers
   one, it prints a long key; photograph it *and* write it. A printed key in a drawer is the
   difference between "annoying" and "all data gone".
4. Complete the install, then continue at module 10.

### Optional: TPM2 auto-unlock (and its real limit)

After the first boot, you can let the TPM release the key so you are not typing a
passphrase every resume:

```bash
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 /dev/nvme0n1p3
sudo systemd-cryptenroll --recovery-key /dev/nvme0n1p3   # if not already enrolled
```

Stated plainly, because guides usually are not: **TPM-only unlock protects the disk, not
the machine.** It stops someone pulling the drive. It does not stop someone who boots your
laptop with a modified bootloader, because they get the same key release you do. PCR 7
binds to the Secure Boot state and boot chain — with Secure Boot **off** (as it is on this
machine, and as the linux-surface installer flow often leaves it), PCR 7 binding is much
weaker than it sounds.

If that matters for your threat model, add a PIN (`--tpm2-with-pin=yes`) so unlocking needs
something you know plus the chip. If it does not, TPM-only is still strictly better than
no encryption at all.

## Verify

```bash
./verify/05-disk-encryption.sh
```

Expect `ok root is on LUKS` and, if enrolled, `ok TPM2 present`.
On an already-installed unencrypted machine it prints an **advisory**, not a failure —
the check is reporting a decision you made at install time, not a step you skipped.

## Rollback

Turning encryption *off* is also a reinstall. Treat this as one-way.

## Notes

- Secure Boot: linux-surface works with it enabled via MOK enrolment (`mokutil --import`),
  but the straightforward path is Secure Boot off. Record the choice in `machine.md`;
  it changes what TPM PCR 7 binding is worth.
- Encrypted `/home` alone is not a substitute: swap, `/var`, and crash dumps leak.
- Full-disk encryption does not protect a *running, unlocked* machine — which is why
  module 80's on-demand camera bridge exists, and why the rclone config in module 70 is
  encrypted at rest rather than trusted to file permissions.

---

[← 00 · Preflight](00-preflight.md) · [All modules](../docs/README.md) · [10 · Base OS →](10-base-os.md)
<!-- module-nav -->
