#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_DIR="$CONFIG_HOME/hypr"
QS_DIR="$CONFIG_HOME/quickshell/switcher"

mkdir -p "$HYPR_DIR/config" "$QS_DIR"

install -m 0644 "$REPO_DIR/hypr/switcher.lua" "$HYPR_DIR/config/switcher.lua"
install -m 0644 "$REPO_DIR/quickshell/switcher/shell.qml" "$QS_DIR/shell.qml"
echo "Installed switcher.lua and shell.qml"

if [ -f "$HYPR_DIR/hyprland.lua" ]; then
  if ! grep -q 'require("config/switcher")' "$HYPR_DIR/hyprland.lua"; then
    printf '\nrequire("config/switcher")\n' >> "$HYPR_DIR/hyprland.lua"
    echo "Added require(\"config/switcher\") to hyprland.lua"
  fi
else
  echo "Warning: $HYPR_DIR/hyprland.lua not found; add require(\"config/switcher\") to your Hyprland config manually."
fi

AUTOSTART="$HYPR_DIR/config/autostart.lua"
if [ -f "$AUTOSTART" ]; then
  if ! grep -q 'quickshell -n -d -c switcher' "$AUTOSTART"; then
    cat >> "$AUTOSTART" <<'EOF'

hl.on("hyprland.start", function()
  hl.exec_cmd("env -u LD_LIBRARY_PATH -u LD_LIBRARY_PATH_ORIG quickshell -n -d -c switcher")
end)
EOF
    echo "Added switcher autostart to autostart.lua"
  fi
else
  mkdir -p "$(dirname "$AUTOSTART")"
  cat > "$AUTOSTART" <<'EOF'
hl.on("hyprland.start", function()
  hl.exec_cmd("env -u LD_LIBRARY_PATH -u LD_LIBRARY_PATH_ORIG quickshell -n -d -c switcher")
end)
EOF
  echo "Created autostart.lua with switcher autostart"
fi

if command -v hyprctl >/dev/null 2>&1 && [ -n "${WAYLAND_DISPLAY:-}" ]; then
  hyprctl reload >/dev/null 2>&1 || true
fi

if command -v quickshell >/dev/null 2>&1 && [ -n "${WAYLAND_DISPLAY:-}" ]; then
  if ! pgrep -f '^quickshell.* -c switcher' >/dev/null 2>&1; then
    env -u LD_LIBRARY_PATH -u LD_LIBRARY_PATH_ORIG quickshell -n -d -c switcher >/dev/null 2>&1 || true
  fi
fi

echo "Done. Try Alt+Tab."
