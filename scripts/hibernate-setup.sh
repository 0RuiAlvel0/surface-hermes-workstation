#!/usr/bin/env bash
# hibernate-setup.sh — wire the lid to real hibernation on this box.
#
# What it produces
#   lid close   -> s2idle for HIBERNATE_DELAY, then the image is written to swap
#                  and the machine powers off; opening the lid restores the
#                  session from disk. Measured end to end 2026-12-05.
#   hibernate   -> the same, on demand: sudo systemctl hibernate.
#
# Three things make that possible, and all three are required — each one hides
# the next failure:
#   1. HibernateMode=shutdown, because the firmware's ACPI S4 entry returns
#      without writing an image.
#   2. iptsd held off for the *whole* transition: it re-enumerates on resume and
#      udev restarts the daemon a second before the hibernate step, at which
#      point it is already wedged and unfreezable (BUG-011).
#   3. The hold released out-of-band, because children of the sleep unit die
#      with its cgroup and would otherwise leave the touchscreen mute.
#   See docs/BUGS.md BUG-011/012 and runbook 95.
#
# Why swap has to grow
#   The image must fit in one swap area. This machine has 15.5 GiB of RAM and a
#   4 GiB swap file, so the default target is RAM rounded up + 4 GiB = 20 GiB.
#
# Usage
#   sudo scripts/hibernate-setup.sh            # apply (idempotent)
#   sudo scripts/hibernate-setup.sh --check    # verify, changes nothing
#   sudo scripts/hibernate-setup.sh --rollback # remove the config, keep swap
#   HIBERNATE_DELAY=1h SWAP_GIB=24 sudo -E scripts/hibernate-setup.sh
#   LID_MODE=suspend-then-hibernate sudo -E scripts/hibernate-setup.sh   # hybrid (BUG-012)
#
# After applying: reboot (resume= only takes effect at boot), then see the
# "test it" section printed at the end.

set -euo pipefail

SWAPFILE=${SWAPFILE:-/swap.img}
GRUB_DEFAULT=/etc/default/grub
GRUB_BACKUP=/etc/default/grub.pre-hibernate
RESUME_CONF=/etc/initramfs-tools/conf.d/resume
SLEEP_CONF=/etc/systemd/sleep.conf.d/10-hibernate.conf
LOGIND_CONF=/etc/systemd/logind.conf.d/10-lid-suspend-then-hibernate.conf
SLEEP_HOOK=/usr/lib/systemd/system-sleep/40-iptsd-freeze-fix
HOLD_RULE=/etc/udev/rules.d/60-iptsd-hold.rules
HOLD_RELEASE=/usr/local/sbin/iptsd-hold-release
HOLD_UNIT=/etc/systemd/system/iptsd-hold-expire.service
HOLD_TIMER=/etc/systemd/system/iptsd-hold-expire.timer
SELF=$(readlink -f "$0")
REPO=$(dirname "$SELF")/..
HOOK_SRC=$REPO/scripts/hibernate-iptsd-freeze-fix.sh
RELEASE_SRC=$REPO/scripts/iptsd-hold-release.sh
# shutdown = write the image, then a normal power-off that the initramfs resume
# hook picks up on the next boot. platform = ask the firmware to enter ACPI S4.
# Default is shutdown: on this Surface Book 1 the S4 entry aborts every time
# (PM: "Waking up from system sleep state S4" with no image written), while
# shutdown mode hibernates and resumes correctly.
MODE=${HIBERNATE_MODE:-shutdown}
# What a closed lid does. The hybrid works here, but only with the iptsd hold
# this script installs — see BUG-011/012 and runbook 95.
LID_MODE=${LID_MODE:-suspend-then-hibernate}
DELAY=${HIBERNATE_DELAY:-30min}
SWAP_GIB=${SWAP_GIB:-0}          # 0 = auto

die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
step() { printf '\n=== %s\n' "$*"; }
ok()   { printf 'ok    %s\n' "$*"; }
warn() { printf 'warn  %s\n' "$*"; }

need_root() { [ "$(id -u)" -eq 0 ] || die "run this with sudo"; }

# ---------------------------------------------------------------- detection
root_dev() { findmnt -no SOURCE /; }
root_fstype() { findmnt -no FSTYPE /; }
root_uuid() { blkid -s UUID -o value "$(root_dev)"; }

mem_gib() {   # RAM rounded up to whole GiB
	awk '/^MemTotal:/ {printf "%d", ($2 + 1048575) / 1048576}' /proc/meminfo
}

swap_offset() {   # physical offset of the swap file's first extent, in 4 KiB units
	filefrag -v "$1" 2>/dev/null | awk '/^ *0:/ {print $4; exit}' | sed 's/\.\..*//'
}

swap_extents() {
	filefrag -v "$1" 2>/dev/null | awk '/^ *[0-9]+:/ {n++} END {print n+0}'
}

swap_used_bytes() {
	swapon --show=USED --noheadings --bytes 2>/dev/null | awk '{s+=$1} END {print s+0}'
}

gib() { awk -v b="${1:-0}" 'BEGIN {printf "%.0f", b/1073741824}'; }

kernel_cmdline_has() { grep -qwE "$1" /proc/cmdline; }

preflight() {
	step "preflight"
	[ "$(root_fstype)" = ext4 ] || die "root is $(root_fstype); this script assumes ext4 (filefrag offset math)"
	case "$(root_dev)" in
		/dev/mapper/*|/dev/md*) die "root is a stacked device ($(root_dev)); resume_offset would not apply" ;;
	esac
	grep -q '^CONFIG_HIBERNATION=y' "/boot/config-$(uname -r)" \
		|| die "kernel has no CONFIG_HIBERNATION"
	[ -s /sys/power/disk ] || die "/sys/power/disk is empty — kernel offers no hibernation"
	grep -qw platform /sys/power/disk || warn "firmware profile does not list 'platform' S4; see HibernateMode=shutdown"
	command -v update-initramfs >/dev/null || die "initramfs-tools not found"
	command -v update-grub >/dev/null || die "grub tooling not found"
	ok "root $(root_dev) ext4 UUID=$(root_uuid)"
	ok "RAM $(mem_gib) GiB, swap now $(swapon --show=SIZE --noheadings --bytes 2>/dev/null | awk '{printf "%.0f GiB", $1/1073741824}')"
	ok "hibernation: $(grep -qw platform /sys/power/disk && echo 'S4 available')"
}

# ---------------------------------------------------------------- apply
apply() {
	need_root
	preflight

	local root_uuid mem target used
	root_uuid=$(root_uuid)
	mem=$(mem_gib)
	target=$SWAP_GIB
	[ "$target" -eq 0 ] && target=$(( mem + 4 ))
	[ "$target" -ge "$mem" ] || die "SWAP_GIB=$target is smaller than RAM ($mem GiB); the image must fit"

	step "swap: rebuild $SWAPFILE at ${target} GiB"
	used=$(swap_used_bytes)
	if [ "$used" -gt 0 ]; then
		warn "swap holds $(( used / 1048576 )) MiB; swapoff will page it back into RAM"
	fi
	swapoff -a
	rm -f "$SWAPFILE"
	fallocate -l "${target}G" "$SWAPFILE"
	chmod 600 "$SWAPFILE"
	mkswap "$SWAPFILE" >/dev/null
	swapon "$SWAPFILE"
	ok "swapon: $(swapon --show=NAME,SIZE --noheadings --bytes | awk '{printf "%s %.0f GiB", $1, $2/1073741824}')"

	local offset extents
	offset=$(swap_offset "$SWAPFILE")
	extents=$(swap_extents "$SWAPFILE")
	[[ "$offset" =~ ^[0-9]+$ ]] || die "could not read the swap file's physical offset"
	ok "resume_offset=$offset (first of $extents extent(s))"
	[ "$extents" -eq 1 ] || warn "swap file is fragmented; hibernate still works, but do not recreate $SWAPFILE or the offset changes"

	step "kernel cmdline: resume=$root_uuid resume_offset=$offset"
	[ -e "$GRUB_BACKUP" ] || cp -a "$GRUB_DEFAULT" "$GRUB_BACKUP"
	python3 - "$GRUB_DEFAULT" "resume=UUID=$root_uuid resume_offset=$offset" <<'PY'
import re, sys
path, kv = sys.argv[1], sys.argv[2]
text = open(path).read()
def rewrite(m):
    toks = [t for t in m.group(1).split()
            if not t.startswith("resume=") and not t.startswith("resume_offset=")]
    toks.extend(kv.split())
    return 'GRUB_CMDLINE_LINUX_DEFAULT="%s"' % " ".join(toks)
new, n = re.subn(r'GRUB_CMDLINE_LINUX_DEFAULT="([^"]*)"', rewrite, text)
if not n:
    sys.exit("GRUB_CMDLINE_LINUX_DEFAULT not found in " + path)
open(path, "w").write(new)
PY
	grep -E '^GRUB_CMDLINE_LINUX_DEFAULT' "$GRUB_DEFAULT" | sed 's/^/      /'

	step "initramfs: resume device = the filesystem holding $SWAPFILE"
	mkdir -p "$(dirname "$RESUME_CONF")"
	printf 'RESUME=UUID=%s\n' "$root_uuid" > "$RESUME_CONF"
	ok "$RESUME_CONF"

	step "systemd: s2idle -> hibernate after $DELAY"
	mkdir -p "$(dirname "$SLEEP_CONF")"
	cat > "$SLEEP_CONF" <<EOF
[Sleep]
HibernateDelaySec=$DELAY
HibernateMode=$MODE
AllowHibernation=yes
AllowSuspendThenHibernate=yes
EOF
	ok "$SLEEP_CONF"

	step "logind: lid close = $LID_MODE"
	mkdir -p "$(dirname "$LOGIND_CONF")"
	cat > "$LOGIND_CONF" <<EOF
[Login]
HandleLidSwitch=$LID_MODE
HandleLidSwitchDocked=ignore
EOF
	ok "$LOGIND_CONF"

	step "iptsd: hold it off for the whole transition"
	[ -r "$HOOK_SRC" ] || die "missing $HOOK_SRC — run this from the repo checkout"
	[ -r "$RELEASE_SRC" ] || die "missing $RELEASE_SRC — run this from the repo checkout"
	install -m 755 "$HOOK_SRC" "$SLEEP_HOOK"
	install -m 755 "$RELEASE_SRC" "$HOLD_RELEASE"
	install -m 644 "$REPO/systemd/60-iptsd-hold.rules" "$HOLD_RULE"
	install -m 644 "$REPO/systemd/iptsd-hold-expire.service" "$HOLD_UNIT"
	install -m 644 "$REPO/systemd/iptsd-hold-expire.timer" "$HOLD_TIMER"
	udevadm control --reload
	systemctl daemon-reload
	systemctl enable --now iptsd-hold-expire.timer >/dev/null 2>&1 || warn "could not enable iptsd-hold-expire.timer"
	ok "$SLEEP_HOOK"
	ok "$HOLD_RULE"
	ok "$HOLD_RELEASE"
	ok "$HOLD_TIMER (enabled)"

	step "rebuild initramfs and grub"
	update-initramfs -u -k all >/dev/null
	ok "initramfs rebuilt"
	update-grub >/dev/null
	ok "grub.cfg regenerated"

	cat <<EOF

=== applied — reboot required
  hibernate         on demand: sudo systemctl hibernate -> $SWAPFILE, power off
  lid               $LID_MODE
  resume            ${target} GiB swap, offset $offset

  Lid close now runs suspend-then-hibernate: s2idle for HIBERNATE_DELAY, then
  off. A SECOND hibernate in the same boot is still unsupported — the kernel
  takes its resume branch and writes nothing (BUG-012). Test the first cycle
  after a reboot.

  Next:
    1. reboot (the resume= parameter is only read at boot)
    2. sudo scripts/hibernate-setup.sh --check
    3. sudo sh -c 'echo test_resume > /sys/power/disk; echo disk > /sys/power/state'
         writes the image and restores it immediately, no power-off: proves the
         image + resume_offset are right before you trust a real power-off
    4. sudo systemctl hibernate        # real S4: machine powers off, power on to resume
    5. lid close, wait past $DELAY, confirm the machine is off, open the lid
EOF
}

# ---------------------------------------------------------------- check
check() {
	step "check (read-only)"
	local fails=0 root_uuid
	root_uuid=$(root_uuid)

	if kernel_cmdline_has "resume=UUID=$root_uuid"; then
		ok "cmdline: resume=UUID=$root_uuid"
	else
		warn "cmdline: no resume=UUID=$root_uuid (rebooted since applying?)"; fails=$((fails+1))
	fi

	local want got
	want=$(grep -oE 'resume_offset=[0-9]+' /proc/cmdline | cut -d= -f2 || true)
	if [ -n "$want" ]; then
		ok "cmdline: resume_offset=$want"
		if [ "$(id -u)" -eq 0 ]; then
			got=$(swap_offset "$SWAPFILE")
			if [ "$want" = "$got" ]; then
				ok "offset still matches $SWAPFILE ($got)"
			else
				warn "offset mismatch: cmdline $want, file $got — resume will fall back to a cold boot"; fails=$((fails+1))
			fi
		else
			warn "offset not cross-checked against $SWAPFILE (needs sudo)"
		fi
	else
		warn "cmdline: no resume_offset= (swap partition instead of file?)"; fails=$((fails+1))
	fi

	local mem swapb
	mem=$(( $(mem_gib) * 1073741824 ))
	swapb=$(swapon --show=SIZE --noheadings --bytes 2>/dev/null | awk '{s+=$1} END {print s+0}')
	if [ "$swapb" -ge "$mem" ]; then
		ok "swap $(gib "$swapb") GiB >= RAM $(( mem / 1073741824 )) GiB"
	else
		warn "swap $(gib "$swapb") GiB < RAM $(( mem / 1073741824 )) GiB — hibernate may refuse under load"; fails=$((fails+1))
	fi

	if grep -qw platform /sys/power/disk; then
		ok "/sys/power/disk offers platform (S4)"
	else
		warn "/sys/power/disk: $(cat /sys/power/disk)"; fails=$((fails+1))
	fi

	if grep -qE '^HibernateMode=(platform|shutdown)$' "$SLEEP_CONF" 2>/dev/null \
	   && grep -qE '^HibernateDelaySec=' "$SLEEP_CONF" 2>/dev/null; then
		ok "$SLEEP_CONF (mode $(sed -n 's/^HibernateMode=//p' "$SLEEP_CONF"), delay $(sed -n 's/^HibernateDelaySec=//p' "$SLEEP_CONF"))"
	else
		warn "missing or different $SLEEP_CONF"; fails=$((fails+1))
	fi

	if grep -qE '^HandleLidSwitch=' "$LOGIND_CONF" 2>/dev/null; then
		ok "$LOGIND_CONF (lid: $(sed -n 's/^HandleLidSwitch=//p' "$LOGIND_CONF"))"
	else
		warn "missing $LOGIND_CONF"; fails=$((fails+1))
	fi

	for f in "$SLEEP_HOOK" "$HOLD_RELEASE"; do
		if [ -x "$f" ]; then ok "$f"; else
			warn "missing $f — iptsd will block the freeze (BUG-011)"; fails=$((fails+1))
		fi
	done
	if [ -r "$HOLD_RULE" ]; then
		ok "$HOLD_RULE"
	else
		warn "missing $HOLD_RULE — udev will restart iptsd mid-transition"; fails=$((fails+1))
	fi
	if systemctl is-enabled --quiet iptsd-hold-expire.timer 2>/dev/null; then
		ok "$HOLD_TIMER (enabled)"
	else
		warn "$HOLD_TIMER not enabled — a leaked hold would leave the touchscreen mute"; fails=$((fails+1))
	fi

	[ "$fails" -eq 0 ] || { printf '\n%d check(s) failed\n' "$fails"; return 1; }
	printf '\nall checks passed\n'
}

# ---------------------------------------------------------------- rollback
rollback() {
	need_root
	step "rollback"
	systemctl disable --now iptsd-hold-expire.timer >/dev/null 2>&1 || true
	rm -f "$SLEEP_CONF" "$LOGIND_CONF" "$SLEEP_HOOK" "$HOLD_RULE" \
		"$HOLD_RELEASE" "$HOLD_UNIT" "$HOLD_TIMER" /run/iptsd-hold
	systemctl daemon-reload
	udevadm control --reload
	ok "drop-ins, sleep hook, hold rule and expire timer removed"
	if [ -e "$GRUB_BACKUP" ]; then
		cp -a "$GRUB_BACKUP" "$GRUB_DEFAULT"
		ok "grub cmdline restored from $GRUB_BACKUP"
	else
		warn "no $GRUB_BACKUP; edit GRUB_CMDLINE_LINUX_DEFAULT by hand"
	fi
	printf 'RESUME=none\n' > "$RESUME_CONF"
	update-initramfs -u -k all >/dev/null && ok "initramfs rebuilt"
	update-grub >/dev/null && ok "grub.cfg regenerated"
	warn "swap left at $(gib "$(swapon --show=SIZE --noheadings --bytes | awk '{s+=$1} END{print s+0}')") GiB; shrink it only if you want the space back"
	warn "reboot to apply"
}

case "${1:-}" in
	--check)    check ;;
	--rollback) rollback ;;
	"")         apply ;;
	*)          die "unknown argument: $1 (use --check, --rollback, or nothing)" ;;
esac
