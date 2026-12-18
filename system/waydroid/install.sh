#!/usr/bin/env bash
# Optional: run Android apps on this machine via Waydroid. Idempotent, safe
# to re-run. Called from ../../install.sh when the user opts in, or run
# directly:
#
#   system/waydroid/install.sh            # asks: with Play Store or without
#   system/waydroid/install.sh --gapps    # with Google Play Store
#   system/waydroid/install.sh --vanilla  # plain LineageOS, no Google apps
#   add --reinit to re-download the Android image (switch gapps <-> vanilla)
#
# What it does:
#   1. checks the kernel has binder (stock Arch `linux` does; built in)
#   2. installs waydroid (official `extra` repo)
#   3. downloads the Android image (~1 GB), unless already initialized
#   4. enables waydroid-container.service
#   5. firewall: Docker's FORWARD=DROP policy silently cuts Android off the
#      internet — installs waydroid-docker-fix.service to allow waydroid0
#      (re-applied on every docker start). Also opens ufw/firewalld if active.
#
# Runs as the desktop user and sudo's the root steps (waydroid's session
# must belong to the user, not root).
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
	echo "Run this as your normal user, not with sudo — it asks for your password when it needs root." >&2
	exit 1
fi

here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"

variant=""
reinit=0
for arg in "$@"; do
	case "$arg" in
	--gapps) variant=GAPPS ;;
	--vanilla) variant=VANILLA ;;
	--reinit) reinit=1 ;;
	-h | --help)
		sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "Unknown option: $arg (see --help)" >&2
		exit 1
		;;
	esac
done

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && tput setaf 1 >/dev/null 2>&1; then
	c_reset=$(tput sgr0) c_bold=$(tput bold) c_dim=$(tput dim)
	c_green=$(tput setaf 2) c_yellow=$(tput setaf 3)
else
	c_reset="" c_bold="" c_dim="" c_green="" c_yellow=""
fi
step() { printf '\n%s%s==>%s %s%s%s\n' "$c_bold" "$c_green" "$c_reset" "$c_bold" "$*" "$c_reset"; }
note() { printf '%s    %s%s\n' "$c_dim" "$*" "$c_reset"; }
warn() { printf '%s    %s%s\n' "$c_yellow" "$*" "$c_reset"; }

# --- 1. kernel support ---------------------------------------------------
step "Checking kernel binder support"
if grep -qw binder /proc/filesystems; then
	note "binder is available ($(uname -r))"
else
	warn "This kernel has no binder support, which Waydroid needs."
	warn "Use the stock 'linux' or 'linux-zen' kernel, or install binder_linux-dkms (AUR),"
	warn "then reboot and re-run this script."
	exit 1
fi
if [ "${XDG_SESSION_TYPE:-}" != "wayland" ]; then
	warn "Not in a Wayland session — Waydroid's UI only works under Wayland (Hyprland is fine)."
fi

# --- 2. package ------------------------------------------------------------
step "Installing waydroid"
sudo pacman -S --needed waydroid

# --- 3. Android image --------------------------------------------------------
if [ -f /var/lib/waydroid/waydroid.cfg ] && [ "$reinit" -eq 0 ]; then
	step "Android image already initialized — skipping download"
	note "re-run with --reinit (plus --gapps/--vanilla) to switch images"
else
	if [ -z "$variant" ]; then
		if [ -t 0 ]; then
			printf '\n%sInclude the Google Play Store?%s [Y/n] ' "$c_bold" "$c_reset"
			read -r reply
			case "$reply" in [nN]*) variant=VANILLA ;; *) variant=GAPPS ;; esac
		else
			variant=GAPPS
		fi
	fi
	step "Downloading the Android image ($variant, ~1 GB)"
	init_args=(-s "$variant")
	[ "$reinit" -eq 1 ] && init_args+=(-f)
	# A running session/container holds the image open; stop it for --reinit.
	if [ "$reinit" -eq 1 ]; then
		waydroid session stop 2>/dev/null || true
		sudo systemctl stop waydroid-container 2>/dev/null || true
	fi
	sudo waydroid init "${init_args[@]}"
fi

# --- 4. container service ----------------------------------------------------
step "Enabling the Waydroid container service"
sudo systemctl enable --now waydroid-container

# --- 5. networking -------------------------------------------------------------
if systemctl list-unit-files docker.service >/dev/null 2>&1; then
	step "Docker found — letting Waydroid's traffic through Docker's firewall"
	note "installs waydroid-docker-fix.service (runs every time docker starts)"
	sudo install -m 644 "$here/waydroid-docker-fix.service" /etc/systemd/system/waydroid-docker-fix.service
	sudo systemctl daemon-reload
	sudo systemctl enable waydroid-docker-fix.service
	# Apply now only if docker is up (otherwise DOCKER-USER doesn't exist yet;
	# it will run on the next docker start via WantedBy=).
	if systemctl is-active --quiet docker; then
		sudo systemctl restart waydroid-docker-fix.service
	fi
fi

if command -v ufw >/dev/null 2>&1 && sudo ufw status | grep -q '^Status: active'; then
	step "ufw is active — allowing Waydroid's network"
	sudo ufw allow in on waydroid0
	sudo ufw route allow in on waydroid0
	sudo ufw route allow out on waydroid0
fi

if systemctl is-active --quiet firewalld; then
	step "firewalld is active — trusting the waydroid0 interface"
	sudo firewall-cmd --permanent --zone=trusted --add-interface=waydroid0
	sudo firewall-cmd --reload
fi

# --- done ------------------------------------------------------------------------
step "Waydroid is set up"
note "Start Android:   waydroid session start &   (wait ~15s, then)   waydroid show-full-ui"
note "Stop it:         waydroid session stop"
note "Install an APK:  waydroid app install /path/to/app.apk"
note "Test internet:   sudo waydroid shell -- ping -c 3 google.com"
note "The Wi-Fi toggle inside Android never works — it uses a virtual wired link."
if grep -qs '^system_ota.*GAPPS' /var/lib/waydroid/waydroid.cfg; then
	note ""
	note "Play Store sign-in needs a one-time device registration:"
	note "  1. waydroid session start, wait for Android to boot, then run:"
	note "     sudo waydroid shell -- sh -c \"sqlite3 /data/data/com.google.android.gsf/databases/gservices.db \\\"select * from main where name='android_id';\\\"\""
	note "  2. paste the number at https://www.google.com/android/uncertified"
	note "  3. wait 10-30 min, then: waydroid session stop && waydroid session start"
fi
note ""
note "ARM-only apps (many games) need a translation layer: yay -S waydroid-script-git,"
note "then run it with sudo and install libndk (best on AMD) or libhoudini (Intel)."
