#!/usr/bin/env bash
# Repair a Waydroid that is broken or never worked. Start with the plain
# command and only move down the list if Android still doesn't boot:
#
#   system/waydroid/recover.sh --check        # only diagnose; changes nothing
#   system/waydroid/recover.sh                # repair; keeps apps and data
#   system/waydroid/recover.sh --fresh-image  # + re-download Android (~1 GB)
#   system/waydroid/recover.sh --reset-data   # + start with empty Android data
#   add --yes to skip the questions
#
# The plain repair force-stops Waydroid, clears stale mounts/network/binder
# nodes, reinstalls a damaged package, then re-runs install.sh and checks that
# Android boots. An incomplete image is downloaded again automatically.
# --fresh-image keeps apps and data, but drops add-ons put in the image by
# waydroid-script (libndk, libhoudini, Magisk): install those again.
# --reset-data doesn't delete: old data is renamed to data.bak-<date>.
# The last two can be combined.
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
	echo "Run this as your normal user, not with sudo — it asks for your password when it needs root." >&2
	exit 1
fi

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

check_only=0 fresh=0 reset=0 yes=0
for arg in "$@"; do
	case "$arg" in
	--check) check_only=1 ;;
	--fresh-image) fresh=1 ;;
	--reset-data) reset=1 ;;
	-y | --yes) yes=1 ;;
	-h | --help)
		sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "Unknown option: $arg (see --help)" >&2
		exit 1
		;;
	esac
done

# --- diagnosis (no root, read-only) ------------------------------------------
problems=0 blocked=0
good() { note "ok   $*"; }
bad() { warn "BAD  $*"; problems=$((problems + 1)); }
hint() { warn "     $*"; }

diagnose() {
	if [ ! -d "/usr/lib/modules/$(uname -r)" ]; then
		bad "modules for the running kernel ($(uname -r)) are gone: the kernel was updated"
		hint "Reboot first; nothing else can fix this."
		blocked=1
	elif grep -qw binder /proc/filesystems || modinfo binder_linux >/dev/null 2>&1; then
		good "kernel has binder ($(uname -r))"
	else
		bad "kernel $(uname -r) has no binder support"
		hint "Boot the stock 'linux' or 'linux-zen' kernel, or install binder_linux-dkms (AUR)."
		blocked=1
	fi

	if ! pacman -Qq waydroid >/dev/null 2>&1; then
		bad "waydroid package is not installed"
	elif ! pacman -Qkq waydroid >/dev/null 2>&1; then
		bad "waydroid package has missing files"
	elif ! /usr/bin/python3 -c 'import gbinder, dbus, gi' >/dev/null 2>&1; then
		bad "waydroid's Python modules don't load (partial system upgrade?)"
		hint "Run: sudo pacman -Syu"
	else
		good "waydroid package"
	fi

	if wd_image_complete; then
		good "Android image"
	else
		bad "Android image is missing or its download never finished"
	fi
	if [ "$(wd_cfg_get mount_overlays)" = False ]; then
		bad "overlays were switched off after a failed mount"
	fi

	if systemctl is-active --quiet waydroid-container \
		&& systemctl is-enabled --quiet waydroid-container; then
		good "container service"
	else
		bad "waydroid-container.service is not enabled and running"
	fi

	if [ -e "$WD_RUN/network_up" ] && [ ! -d /sys/class/net/waydroid0 ]; then
		bad "network is marked as up, but the waydroid0 bridge is gone"
	fi
	if systemctl is-active --quiet docker; then
		if systemctl is-active --quiet waydroid-docker-fix; then
			good "Docker firewall exception"
		else
			bad "Docker is running without waydroid-docker-fix: Android has no internet"
		fi
	fi

	# Not counted as problems: recover.sh can't change these.
	if [ -z "${WAYLAND_DISPLAY:-}" ]; then
		warn "note: not in a Wayland session; Android can't start from here"
	fi
	if [ -d /sys/module/nvidia ]; then
		warn "note: NVIDIA's proprietary driver doesn't work with Waydroid; use an"
		warn "      integrated GPU or software rendering (see the Waydroid docs)"
	fi
}

step "Checking Waydroid"
diagnose
if [ "$check_only" -eq 1 ]; then
	if [ "$problems" -eq 0 ]; then
		step "No problems found"
		note "If Android still doesn't start, run: $here/recover.sh"
		exit 0
	fi
	step "$problems problem(s) found"
	[ "$blocked" -eq 1 ] || note "Repair with: $here/recover.sh"
	exit 1
fi
[ "$blocked" -eq 0 ] || exit 1

wd_image_complete || fresh=1
if [ "$fresh" -eq 1 ]; then
	avail="$(df --output=avail -B1G /var/lib | tail -n1 | tr -d ' ')"
	if [ "$avail" -lt 6 ]; then
		warn "Only ${avail} GB free on /var/lib; a fresh image needs about 6 GB while unpacking."
		exit 1
	fi
fi

if [ "$yes" -eq 0 ]; then
	if [ ! -t 0 ]; then
		echo "No terminal to ask on; pass --yes to repair unattended." >&2
		exit 1
	fi
	plan="Stop Waydroid and repair it"
	[ "$fresh" -eq 0 ] || plan+=", downloading Android again (~1 GB)"
	[ "$reset" -eq 0 ] || plan+=", setting your current Android data aside"
	ask "$plan?" || { note "Nothing changed."; exit 0; }
fi

# --- repair ------------------------------------------------------------------
step "Stopping Waydroid and clearing leftovers"
wd_stop
# Waydroid doesn't recreate binder nodes whose (dangling) links still exist.
for link in /dev/*binder*; do
	if [ -L "$link" ] && [ ! -e "$link" ]; then sudo rm -f "$link"; fi
done
grep -qw binder /proc/filesystems || sudo modprobe binder_linux

if ! pacman -Qkq waydroid >/dev/null 2>&1; then
	step "Reinstalling the missing or damaged waydroid package"
	sudo pacman -S --noconfirm waydroid
fi
if [ "$(wd_cfg_get mount_overlays)" = False ]; then
	sudo sed -i 's/^mount_overlays *=.*/mount_overlays = True/' "$WD_CFG"
fi

install_args=()
case "$(wd_cfg_get system_ota)" in
*GAPPS*) install_args=(--gapps) ;;
*VANILLA*) install_args=(--vanilla) ;;
*) [ "$yes" -eq 0 ] || install_args=(--gapps) ;;
esac

if [ "$fresh" -eq 1 ] && [ -e "$WD_DIR" ]; then
	# Keep the old image until the new one is in place, so a failed download
	# can't leave things worse. An existing .old is from an interrupted run
	# and is the one worth keeping.
	if [ -e "$WD_DIR.old" ]; then
		sudo rm -rf --one-file-system "$WD_DIR"
	else
		sudo mv -T "$WD_DIR" "$WD_DIR.old"
	fi
fi

if ! "$here/install.sh" "${install_args[@]}"; then
	if [ "$fresh" -eq 1 ] && [ -e "$WD_DIR.old" ]; then
		warn "Setup failed; putting the previous image back."
		wd_stop
		sudo rm -rf --one-file-system "$WD_DIR"
		sudo mv -T "$WD_DIR.old" "$WD_DIR"
		sudo systemctl start waydroid-container || true
	fi
	warn "Repair failed, see the error above. Your Android data was not touched."
	exit 1
fi
[ "$fresh" -eq 0 ] || sudo rm -rf --one-file-system "$WD_DIR.old"

if [ "$reset" -eq 1 ] && [ -e "$WD_USER_DIR/data" ]; then
	backup="$WD_USER_DIR/data.bak-$(date +%Y%m%d-%H%M%S)"
	mv -T "$WD_USER_DIR/data" "$backup"
	step "Old Android data set aside"
	note "in $backup"
	note "Restore: stop Waydroid, remove the new 'data', rename this back to 'data'."
	note "Delete once you don't need it: sudo rm -rf '$backup'"
fi

# --- does it boot? -------------------------------------------------------------
if [ -z "${WAYLAND_DISPLAY:-}" ]; then
	step "Repaired, but not tested"
	note "Log into Hyprland and run: waydroid session start"
	exit 0
fi
step "Starting Android to test it (up to 2 minutes)"
log="$(mktemp --tmpdir waydroid-recover.XXXXXX.log)"
setsid -f waydroid session start >"$log" 2>&1 </dev/null
deadline=$((SECONDS + 120))
while [ "$SECONDS" -lt "$deadline" ]; do
	booted="$(sudo timeout 10 waydroid shell -- getprop sys.boot_completed 2>/dev/null </dev/null | tr -d '\r\n' || true)"
	if [ "$booted" = 1 ]; then
		rm -f "$log"
		step "Android boots. Waydroid is working"
		note "Open it with: waydroid show-full-ui"
		exit 0
	fi
	sleep 2
done

warn "Android did not finish booting. Last messages:"
tail -n 15 "$log" | sed 's/^/      /'
note "Full logs: $log, $WD_DIR/waydroid.log, sudo waydroid logcat"
if [ "$fresh" -eq 0 ]; then
	warn "Next: $here/recover.sh --fresh-image"
elif [ "$reset" -eq 0 ]; then
	warn "Next: $here/recover.sh --reset-data"
else
	warn "Image and data are both new, so the cause is likely the kernel or GPU driver."
fi
exit 1
