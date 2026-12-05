#!/bin/sh
# 40-iptsd-freeze-fix — keep iptsd out of the hibernation freeze.
#
# Two things have to be true for the kernel to freeze user space:
#
#   1. the daemon must not be running at freeze time, and
#   2. it must not be restarted *during* the transition.
#
# (2) is the subtle one. /usr/lib/udev/rules.d/50-iptsd.rules starts
# iptsd@dev-hidrawN.service on every hidraw "add", and the IPTS device
# re-enumerates on resume — roughly one second before systemd's hibernate step
# runs. A daemon that comes back at that moment is already spinning inside
# hidraw_ioctl -> ipts_control_start -> MEI and cannot be stopped again, so
# freeze_processes() times out after 20 s and no image is written:
#
#   Freezing user space processes failed after 20.006 seconds:
#   task:iptsd state:R ... rpm_suspend ... ipts_cmd_send ... hidraw_ioctl
#
# /run/iptsd-hold plus 60-iptsd-hold.rules close (2): while the flag exists that
# rule clears SYSTEMD_WANTS, so udev cannot start the unit. Stopping the running
# instances closes (1).
#
# systemd-sleep calls hooks as: <script> pre|post <operation>, where <operation>
# is the *overall* operation, so both phases of suspend-then-hibernate arrive as
# "suspend-then-hibernate" (see systemd sleep.c: arguments[2] = arg_operation).

STATE=/run/iptsd-sleep-units
HOLD=/run/iptsd-hold
LOG=/run/iptsd-sleep.log

log() {
	echo "$(date -Is) [$1] $2" >> "$LOG"
}

iptsd_active_units() {
	systemctl list-units --type=service --state=active --all --no-legend 'iptsd@*.service' 2>/dev/null |
		awk '{print $1}'
}

stop_iptsd() {
	: > "$HOLD"
	units=$(iptsd_active_units)
	if [ -z "$units" ]; then
		log "$1" "no active iptsd units, hold in place"
		return 0
	fi
	printf '%s\n' "$units" > "$STATE"
	for u in $units; do
		log "$1" "stopping $u"
		timeout 10 systemctl stop "$u" || log "$1" "stop $u failed"
	done
	log "$1" "still active: $(iptsd_active_units | tr '\n' ' ')"
}

restore_later() {
	# Delayed on purpose: in suspend-then-hibernate the hibernate attempt starts
	# about a second after this hook runs, so the hold has to outlive it.
	#
	# systemd-run, not a plain background child: systemd tears down the sleep
	# unit's cgroup when the unit finishes, killing those children. That is how
	# /run/iptsd-hold survived its own release the first time and left the
	# touchscreen dead until the flag was removed by hand.
	if ! systemd-run --quiet --collect --unit="iptsd-hold-release-$$" --on-active=20s \
		/usr/local/sbin/iptsd-hold-release; then
		log "$1" "systemd-run failed; falling back to an inline release"
		setsid /bin/sh -c 'sleep 20; rm -f /run/iptsd-hold; udevadm trigger --subsystem-match=hidraw --action=add' \
			>/dev/null 2>&1 </dev/null &
	fi
	log "$1" "release scheduled in 20s"
}

case "$1:$2" in
	pre:hibernate|pre:suspend-then-hibernate) stop_iptsd "$1" ;;
	post:hibernate|post:suspend-then-hibernate) restore_later "$1" ;;
	*) log "$1" "ignored operation '$2'" ;;
esac

exit 0
