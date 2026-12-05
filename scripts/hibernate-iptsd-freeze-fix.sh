#!/bin/sh
# 40-iptsd-freeze-fix — keep iptsd out of the hibernation freeze.
#
# On this machine iptsd can end up spinning inside a kernel path (MEI /
# rpm_suspend) after a resume. It never reaches a safe point, so
# freeze_processes() gives up after 20 s:
#   "Freezing user space processes failed after 20.006 seconds ... task:iptsd"
# and the hibernation image is never written. Stopping the daemon before the
# sleep operation removes that failure mode; udev brings it back afterwards,
# which is what started it in the first place (iptsd@dev-hidrawN.service,
# BindsTo=dev-hidrawN.device, wired up by /usr/lib/udev/rules.d/50-iptsd.rules).
#
# systemd-sleep calls hooks as: <script> pre|post <operation>, where <operation>
# is the *overall* operation, so both phases of suspend-then-hibernate arrive as
# "suspend-then-hibernate" (see systemd sleep.c: arguments[2] = arg_operation).

STATE=/run/iptsd-sleep-units
LOG=/run/iptsd-sleep.log

log() {
	echo "$(date -Is) [$1] $2" >> "$LOG"
}

iptsd_active_units() {
	systemctl list-units --type=service --state=active --all --no-legend 'iptsd@*.service' 2>/dev/null |
		awk '{print $1}'
}

stop_iptsd() {
	units=$(iptsd_active_units)
	if [ -z "$units" ]; then
		log "$1" "no active iptsd units, nothing to stop"
		return 0
	fi
	printf '%s\n' "$units" > "$STATE"
	for u in $units; do
		log "$1" "stopping $u"
		timeout 20 systemctl stop "$u" || log "$1" "stop $u failed"
	done
	log "$1" "still active: $(iptsd_active_units | tr '\n' ' ')"
}

restore_later() {
	# Delayed on purpose: in suspend-then-hibernate the hibernate attempt starts
	# about a second after this hook runs, and a freshly restarted iptsd is
	# exactly the process that ends up stuck in the freeze.
	setsid /bin/sh -c '
		sleep 20
		udevadm trigger --subsystem-match=hidraw --action=add
		sleep 3
		systemctl list-units --type=service --state=active --all --no-legend "iptsd@*.service" |
			grep -q . && exit 0
		[ -s /run/iptsd-sleep-units ] || exit 0
		while read -r u; do
			[ -n "$u" ] && systemctl start "$u"
		done < /run/iptsd-sleep-units
		exit 0
	' >/dev/null 2>&1 </dev/null &
	log "$1" "scheduled iptsd restore in 20s"
}

case "$1:$2" in
	pre:hibernate|pre:suspend-then-hibernate) stop_iptsd "$1" ;;
	post:hibernate|post:suspend-then-hibernate) restore_later "$1" ;;
	*) log "$1" "ignored operation '$2'" ;;
esac

exit 0
