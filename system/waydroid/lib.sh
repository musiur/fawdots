# Shared by install.sh, recover.sh and uninstall.sh. Sourced, not run.
# shellcheck shell=bash

WD_DIR=/var/lib/waydroid
WD_CFG=$WD_DIR/waydroid.cfg
WD_RUN=/run/waydroid-lxc
WD_USER_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/waydroid"

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && tput setaf 1 >/dev/null 2>&1; then
	c_reset=$(tput sgr0) c_bold=$(tput bold) c_dim=$(tput dim)
	c_green=$(tput setaf 2) c_yellow=$(tput setaf 3)
else
	c_reset="" c_bold="" c_dim="" c_green="" c_yellow=""
fi
step() { printf '\n%s%s==>%s %s%s%s\n' "$c_bold" "$c_green" "$c_reset" "$c_bold" "$*" "$c_reset"; }
note() { printf '%s    %s%s\n' "$c_dim" "$*" "$c_reset"; }
warn() { printf '%s    %s%s\n' "$c_yellow" "$*" "$c_reset"; }

# ask "question" -> 0 only on an explicit yes
ask() {
	local reply
	printf '\n%s%s%s [y/N] ' "$c_bold" "$1" "$c_reset"
	read -r reply || return 1
	[[ "$reply" == [yY]* ]]
}

wd_cfg_get() { sed -n "s/^$1 *= *//p" "$WD_CFG" 2>/dev/null | head -n1; }

# Did `waydroid init` really finish? waydroid.cfg alone proves nothing: init
# writes it *before* downloading, and records each image's datetime (0 until
# then) only once that image is unpacked.
wd_image_complete() {
	local images f
	[ -f "$WD_CFG" ] && [ -d "$WD_DIR/rootfs" ] || return 1
	images="$(wd_cfg_get images_path)"
	for f in "${images:=$WD_DIR/images}/system.img" "$images/vendor.img" \
		"$WD_DIR/waydroid_base.prop" "$WD_DIR/lxc/waydroid/config"; do
		[ -s "$f" ] || [ -b "$f" ] || return 1
	done
	# Images supplied by a package (waydroid-extra) have no datetime.
	[ "$(wd_cfg_get system_ota)" = None ] && return 0
	[ "$(wd_cfg_get system_datetime)" != 0 ] && [ "$(wd_cfg_get vendor_datetime)" != 0 ]
}

# Mounts below /var/lib/waydroid, innermost first.
wd_mounts() { awk -v p="$WD_DIR/" 'index($5, p) == 1 { print $5 }' /proc/self/mountinfo | tac; }

# Stop session, container and network, including half-dead leftovers that
# `waydroid session stop` doesn't handle. Returns 1 if something is still
# mounted: deleting then could reach through a mount into the user's data.
wd_stop() {
	local m state
	if command -v waydroid >/dev/null 2>&1; then
		timeout 20 waydroid session stop >/dev/null 2>&1 || true
	fi
	if systemctl is-active --quiet waydroid-container; then
		sudo timeout 45 systemctl stop waydroid-container \
			|| sudo systemctl kill -s KILL waydroid-container || true
	fi
	if command -v lxc-info >/dev/null 2>&1 && [ -d "$WD_DIR/lxc/waydroid" ]; then
		state="$(sudo lxc-info -P "$WD_DIR/lxc" -n waydroid -sH 2>/dev/null || true)"
		if [ -n "$state" ] && [ "$state" != STOPPED ]; then
			warn "container is still $state; killing it"
			sudo timeout 20 lxc-stop -P "$WD_DIR/lxc" -n waydroid -k || true
		fi
	fi

	while IFS= read -r m; do
		sudo umount "$m" 2>/dev/null || sudo umount -l "$m" || true
	done < <(wd_mounts)
	if [ -n "$(wd_mounts)" ]; then
		warn "Still mounted, not touching anything:"
		wd_mounts | sed 's/^/      /'
		warn "Reboot, then run this again."
		return 1
	fi

	# A leftover network_up flag makes waydroid skip network setup; a leftover
	# bridge keeps its old dnsmasq. waydroid-net.sh only cleans up if the flag
	# is there, so set it first.
	if [ -d /sys/class/net/waydroid0 ]; then
		if [ -x /usr/lib/waydroid/data/scripts/waydroid-net.sh ]; then
			sudo mkdir -p "$WD_RUN"
			sudo touch "$WD_RUN/network_up"
			sudo /usr/lib/waydroid/data/scripts/waydroid-net.sh stop >/dev/null 2>&1 || true
		fi
		[ ! -d /sys/class/net/waydroid0 ] || sudo ip link delete waydroid0 || true
	fi
	sudo rm -f "$WD_RUN/network_up"
}
