#!/usr/bin/env bash
# Quiet, graphical boot: no boot menu, no scrolling text — just the Arch logo
# with a progress bar under it (Plymouth) until SDDM appears.
#
# System-level, so it re-execs itself with sudo. Idempotent: only rebuilds
# the initramfs/UKI when something actually changed. Every file it edits is
# backed up once as <file>.fawdots.bak.
#
#   1. plymouth package + the fawdots theme (system/boot/plymouth/fawdots)
#   2. mkinitcpio: `plymouth` hook right after `kms`
#   3. kernel cmdline (/etc/kernel/cmdline, baked into the UKI): quiet splash …
#   4. systemd-boot: `timeout 0` — boots the default entry immediately.
#      Hold Space (or tap it) during power-on to get the menu back
#      (other entries, "Reboot Into Firmware Interface", …).
#   5. mkinitcpio -P to rebuild the UKI
#
# Only systemd-boot + mkinitcpio UKIs are handled automatically (that's what
# these machines use); on anything else it installs the theme and prints
# what's left to do by hand.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

repo="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
src="$repo/system/boot/plymouth/fawdots"
theme=/usr/share/plymouth/themes/fawdots
rebuild=0

backup() { [ -e "$1" ] && [ ! -e "$1.fawdots.bak" ] && cp -a "$1" "$1.fawdots.bak"; true; }

# ------------------------------------------------------------- 1. plymouth
if ! pacman -Q plymouth >/dev/null 2>&1; then
	pacman -S --needed --noconfirm plymouth
	rebuild=1
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp "$src/fawdots.plymouth" "$src/fawdots.script" "$tmp/"
# Logo: the same bitmap systemd-stub shows (preset's --splash), so the
# handoff is seamless. Fallback: render Arch's SVG logo at the same size.
if [ -f /usr/share/systemd/bootctl/splash-arch.bmp ]; then
	magick /usr/share/systemd/bootctl/splash-arch.bmp -define png:exclude-chunks=date,time "PNG32:$tmp/logo.png"
else
	magick -background none -density 300 /usr/share/pixmaps/archlinux-logo-text-dark.svg \
		-resize 566x -define png:exclude-chunks=date,time "PNG32:$tmp/logo.png"
fi
# Bar pieces (scaled to size by the script). Arch blue on a faint track.
magick -size 440x8 xc:none -fill 'rgba(255,255,255,0.16)' -draw 'roundrectangle 0,0 439,7 4,4' -define png:exclude-chunks=date,time "PNG32:$tmp/track.png"
magick -size 440x8 xc:none -fill '#1793d1' -draw 'roundrectangle 0,0 439,7 4,4' -define png:exclude-chunks=date,time "PNG32:$tmp/fill.png"

if ! diff -rq "$tmp" "$theme" >/dev/null 2>&1; then
	install -d -m 755 "$theme"
	install -m 644 "$tmp"/* "$theme/"
	rebuild=1
fi

conf=/etc/plymouth/plymouthd.conf
want=$'# Written by fawdots system/boot/install.sh\n[Daemon]\nTheme=fawdots\nShowDelay=0\nDeviceTimeout=8'
if [ "$(cat "$conf" 2>/dev/null)" != "$want" ]; then
	backup "$conf"
	install -d -m 755 /etc/plymouth
	printf '%s\n' "$want" > "$conf"
	rebuild=1
fi

# ------------------------------------------------------- 2. mkinitcpio hook
mk=/etc/mkinitcpio.conf
if [ -f "$mk" ] && ! grep -qE '^HOOKS=\(.*\bplymouth\b' "$mk"; then
	backup "$mk"
	if grep -qE '^HOOKS=\(.*\bkms\b' "$mk"; then
		sed -i -E '/^HOOKS=\(/ s/\bkms\b/kms plymouth/' "$mk"
	elif grep -qE '^HOOKS=\(.*\bsystemd\b' "$mk"; then
		sed -i -E '/^HOOKS=\(/ s/\bsystemd\b/systemd plymouth/' "$mk"
	else
		sed -i -E '/^HOOKS=\(/ s/\budev\b/udev plymouth/' "$mk"
	fi
	rebuild=1
fi

# ----------------------------------------------------------- 3. cmdline
QUIET=(quiet splash loglevel=3 udev.log_level=3 rd.udev.log_level=3
	systemd.show_status=auto vt.global_cursor_default=0)
cmdline=/etc/kernel/cmdline
if [ -f "$cmdline" ]; then
	cur=$(tr -s ' \n' ' ' < "$cmdline" | sed 's/ $//')
	new="$cur"
	for opt in "${QUIET[@]}"; do
		key="${opt%%=*}"
		grep -qE "(^| )${key}(=| |$)" <<<"$new" || new="$new $opt"
	done
	if [ "$new" != "$cur" ]; then
		backup "$cmdline"
		printf '%s\n' "$new" > "$cmdline"
		rebuild=1
	fi
else
	echo "!! No /etc/kernel/cmdline (not a UKI setup?)."
	echo "   Add to your bootloader's kernel options by hand: ${QUIET[*]}"
fi

# ------------------------------------------------------- 4. systemd-boot
esp=$(bootctl --print-esp-path 2>/dev/null || true)
if [ -n "$esp" ] && [ -f "$esp/loader/loader.conf" ]; then
	lc="$esp/loader/loader.conf"
	if ! grep -qE '^timeout[[:space:]]+0[[:space:]]*$' "$lc"; then
		backup "$lc"
		if grep -qE '^#?[[:space:]]*timeout' "$lc"; then
			sed -i -E 's/^#?[[:space:]]*timeout.*/timeout 0/' "$lc"
		else
			echo 'timeout 0' >> "$lc"
		fi
	fi
	# A timeout chosen from the menu itself (t/T keys) is stored in an EFI
	# variable and overrides loader.conf; clear it.
	bootctl set-timeout '' >/dev/null 2>&1 || true
elif [ -n "$esp" ] && bootctl is-installed >/dev/null 2>&1; then
	install -d "$esp/loader"
	printf 'timeout 0\n' > "$esp/loader/loader.conf"
else
	echo "!! systemd-boot not found — hide your bootloader's menu by hand."
fi

# --------------------------------------------------------------- 5. rebuild
if [ "$rebuild" -eq 1 ]; then
	mkinitcpio -P
else
	echo "Boot splash already up to date; initramfs not rebuilt."
fi

echo
echo "Done. Reboot to see it. Hold Space at power-on for the boot menu."
echo "Undo: restore the *.fawdots.bak files listed below, then mkinitcpio -P."
ls -1 /etc/mkinitcpio.conf.fawdots.bak /etc/kernel/cmdline.fawdots.bak \
	/etc/plymouth/plymouthd.conf.fawdots.bak "${esp:-/boot}/loader/loader.conf.fawdots.bak" 2>/dev/null || true
