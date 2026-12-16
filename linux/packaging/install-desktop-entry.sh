#!/usr/bin/env bash
# Installs the launcher icon and a desktop entry for the current user, so Wordterm shows up in the
# application menu and window lists with its icon (needed on Wayland, e.g. KDE Plasma 6).
#
#   linux/packaging/install-desktop-entry.sh [path to the built executable]
#
# Default executable: build/linux/x64/release/bundle/wordterm_gui (flutter build linux).
set -eu
cd "$(dirname "$0")/../.."
exe="$(realpath "${1:-build/linux/x64/release/bundle/wordterm_gui}")"
[ -x "$exe" ] || { echo "Executable not found: $exe (run 'flutter build linux' first)" >&2; exit 1; }

id="com.example.wordterm_gui"
for size in 48 128 256 512; do
  dir="$HOME/.local/share/icons/hicolor/${size}x${size}/apps"
  mkdir -p "$dir"
  cp "linux/packaging/icons/${size}.png" "$dir/$id.png"
done
apps="$HOME/.local/share/applications"
mkdir -p "$apps"
sed "s|@EXEC@|$exe|" "linux/packaging/$id.desktop" > "$apps/$id.desktop"

command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" || true
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" || true
echo "Installed: $apps/$id.desktop"
