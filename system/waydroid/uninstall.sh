#!/usr/bin/env bash
# Remove Waydroid and everything install.sh set up. Safe to re-run, and works
# on a half-finished or broken install.
#
#   system/waydroid/uninstall.sh               # asks first, and about your data
#   system/waydroid/uninstall.sh --keep-data   # keep Android apps and data
#   system/waydroid/uninstall.sh --purge-data  # delete them too (no undo)
#   add --yes to skip the questions (keeps data unless --purge-data is given)
#
# Removes: the waydroid package, its service, the Android image
# (/var/lib/waydroid), the Docker/ufw/firewalld rules, the app-launcher entries.
# Kept data lives in ~/.local/share/waydroid and is picked up by a reinstall.
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
	echo "Run this as your normal user, not with sudo — it asks for your password when it needs root." >&2
	exit 1
fi

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

data=""
yes=0
for arg in "$@"; do
	case "$arg" in
	--keep-data) data=keep ;;
	--purge-data) data=purge ;;
	-y | --yes) yes=1 ;;
	-h | --help)
		sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "Unknown option: $arg (see --help)" >&2
		exit 1
		;;
	esac
done

if [ "$yes" -eq 0 ]; then
	if [ ! -t 0 ]; then
		echo "No terminal to ask on; pass --yes to uninstall unattended." >&2
		exit 1
	fi
	ask "Uninstall Waydroid and its Android image?" || { note "Nothing changed."; exit 0; }
	if [ -z "$data" ] && [ -e "$WD_USER_DIR" ]; then
		if ask "Also delete your Android apps, logins and files ($WD_USER_DIR)? This can't be undone."; then
			data=purge
		fi
	fi
fi
: "${data:=keep}"

step "Stopping Waydroid"
wd_stop

if systemctl cat waydroid-container.service >/dev/null 2>&1; then
	sudo systemctl disable waydroid-container
fi

step "Removing firewall rules"
if [ -e /etc/systemd/system/waydroid-docker-fix.service ]; then
	sudo systemctl disable --now waydroid-docker-fix.service || true
	sudo rm -f /etc/systemd/system/waydroid-docker-fix.service
	sudo systemctl daemon-reload
fi
# Same rules as waydroid-docker-fix.service; stopping it doesn't drop them.
if command -v iptables >/dev/null 2>&1; then
	for rule in "-i waydroid0 -j ACCEPT" \
		"-o waydroid0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"; do
		# $rule is split into arguments on purpose.
		# shellcheck disable=SC2086
		while sudo iptables -C DOCKER-USER $rule 2>/dev/null; do
			sudo iptables -D DOCKER-USER $rule || break
		done
	done
fi
if command -v ufw >/dev/null 2>&1; then
	sudo ufw delete allow in on waydroid0 || true
	sudo ufw route delete allow in on waydroid0 || true
	sudo ufw route delete allow out on waydroid0 || true
fi
if systemctl is-active --quiet firewalld; then
	sudo firewall-cmd --permanent --zone=trusted --remove-interface=waydroid0 || true
	sudo firewall-cmd --reload || true
fi

step "Removing the waydroid package"
if pacman -Qq waydroid >/dev/null 2>&1; then
	sudo pacman -Rn --noconfirm waydroid
else
	note "not installed"
fi

step "Deleting the Android image and launcher entries"
# recover.sh's .old is only there if it was interrupted.
sudo rm -rf --one-file-system "$WD_DIR" "$WD_DIR.old"
sudo rm -f /var/lib/misc/dnsmasq.waydroid0.leases
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
rm -f "$apps"/waydroid.*.desktop "$apps/Waydroid.desktop"

if [ "$data" = purge ]; then
	step "Deleting Android apps and data"
	# Android's files belong to its own uids, hence sudo.
	sudo rm -rf --one-file-system "$WD_USER_DIR"
fi

step "Waydroid is uninstalled"
if [ "$data" = keep ] && [ -e "$WD_USER_DIR" ]; then
	note "Your Android apps and data are still in $WD_USER_DIR"
	note "Reinstalling picks them up. To delete them: $here/uninstall.sh --purge-data"
fi
# Not removed automatically: you may use these for something else.
orphans="$(pacman -Qdtq 2>/dev/null | grep -xE 'lxc|dnsmasq|python-gbinder' | tr '\n' ' ' || true)"
if [ -n "$orphans" ]; then
	note "Dependencies nothing else needs now: sudo pacman -Rns ${orphans% }"
fi
