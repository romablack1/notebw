#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/notebw"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

if [[ ! -x "$BUNDLE/notebw" ]]; then
  echo "Сначала выполни: flutter build linux --release" >&2
  echo "Ожидаемый исполняемый файл: $BUNDLE/notebw" >&2
  exit 1
fi

install -d "$DEST" "$ICON_DIR" "$DESKTOP_DIR"
cp -a "$BUNDLE/." "$DEST/"
install -m 0644 "$ROOT/assets/icon/notebw_logo.png" "$ICON_DIR/notebw.png"

cat > "$DESKTOP_DIR/notebw.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=NoteBW
Comment=Локальная база знаний и материалы расследований
Exec="$DEST/notebw" %U
TryExec=$DEST/notebw
Icon=notebw
Terminal=false
Categories=Office;Utility;
StartupNotify=true
StartupWMClass=notebw
DESKTOP

chmod 0644 "$DESKTOP_DIR/notebw.desktop"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$DESKTOP_DIR" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor" >/dev/null 2>&1 || true
fi

echo "NoteBW добавлен в меню приложений текущего пользователя."
echo "Программа: $DEST/notebw"
echo "Desktop entry: $DESKTOP_DIR/notebw.desktop"
