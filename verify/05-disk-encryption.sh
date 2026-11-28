#!/usr/bin/env bash
# Module 05 — disk encryption. Advisory after the fact: LUKS cannot be applied to a
# live root filesystem, so this only reports the decision that was made at install.
. "$(dirname "$0")/_lib.sh"
echo "== 05-disk-encryption"

if lsblk -o FSTYPE -n | grep -qE 'crypto_LUKS|dm-crypt'; then
  ok "root is on LUKS"
  cryptsetup status "$(lsblk -o NAME,FSTYPE -n -l | awk '/crypto_LUKS/{print $1; exit}')" 2>/dev/null \
    | sed -n 's/^  type: */         type: /p'
else
  advisory "root ($(findmnt -no SOURCE,FSTYPE /)) is NOT encrypted"
  info "cannot be fixed in place: Ubuntu cannot encrypt a live root. It is an"
  info "installer-time decision. Compare: runbooks/05-disk-encryption.md"
fi

[ -e /sys/class/tpm/tpm0 ] && ok "TPM2 present (/dev/tpm0) — TPM unlock is possible" \
  || advisory "no TPM2 device — passphrase unlock only"

mokutil --sb-state 2>/dev/null | grep -q enabled \
  && ok "Secure Boot enabled" \
  || advisory "Secure Boot disabled — note it in machine.md; linux-surface can run with it on (MOK enrollment)"

finish
