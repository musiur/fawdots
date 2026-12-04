#!/usr/bin/env bash
# Installs the fawdots SDDM theme (system-level; re-run after editing the
# theme's QML). Re-execs itself with sudo. Idempotent.
#
#   /usr/share/sddm/themes/fawdots/   QML + metadata + icon font (root-owned)
#   /var/lib/fawdots-sddm/            background.jpg, avatar.png,
#                                     theme.conf.user — owned by the desktop
#                                     user so sddm-theme-sync (run from
#                                     matugen-apply) updates them without root.
#   theme.conf.user in the theme dir is a symlink into that data dir, so the
#   user can change colors/background but never the greeter's code.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

repo="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
user="${SUDO_USER:-$(logname)}"
home="$(getent passwd "$user" | cut -d: -f6)"
theme=/usr/share/sddm/themes/fawdots
data=/var/lib/fawdots-sddm

install -d -m 755 "$theme"
install -m 644 "$repo/system/sddm/fawdots/"{Main.qml,metadata.desktop,theme.conf} "$theme/"
install -m 644 "$repo/fonts/.local/share/fonts/hugeicons/hgi-stroke-rounded-bold.ttf" "$theme/"
# Fallback background until the first sync (Hyprland's bundled wallpaper).
[ -f /usr/share/hypr/wall2.png ] && install -m 644 /usr/share/hypr/wall2.png "$theme/background.png"

install -d -m 755 -o "$user" -g "$(id -gn "$user")" "$data"
ln -sfn "$data/theme.conf.user" "$theme/theme.conf.user"

install -d -m 755 /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-fawdots-theme.conf <<CONF
# Written by fawdots system/sddm/install.sh
[Theme]
Current=fawdots
CONF

# First sync as the desktop user (colors from the current matugen output).
sudo -u "$user" env HOME="$home" "$repo/scripts/.local/bin/sddm-theme-sync" || true

echo "fawdots SDDM theme installed. Preview without logging out:"
echo "  sddm-greeter-qt6 --test-mode --theme $theme"
