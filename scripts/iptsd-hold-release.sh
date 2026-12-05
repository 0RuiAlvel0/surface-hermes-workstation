#!/bin/sh
# iptsd-hold-release — clear /run/iptsd-hold and bring the touchscreen back.
#
# Run out-of-band (systemd-run --on-active=20s) by 40-iptsd-freeze-fix after a
# sleep operation. It must NOT be a plain background child of the sleep hook:
# systemd tears down the sleep unit's cgroup when the unit finishes, which kills
# those children — that is how the hold flag was left behind the first time.
rm -f /run/iptsd-hold
udevadm trigger --subsystem-match=hidraw --action=add
sleep 3

# udev normally starts the daemon on the "add"; if it did not, start the
# instances that were running before the sleep.
systemctl list-units --type=service --state=active --all --no-legend 'iptsd@*.service' |
	grep -q . && exit 0
[ -s /run/iptsd-sleep-units ] || exit 0
while read -r u; do
	[ -n "$u" ] && systemctl start "$u"
done < /run/iptsd-sleep-units
exit 0
