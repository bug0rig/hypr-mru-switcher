# hypr-mru-switcher

A KDE / driftwm-style `Alt+Tab` window switcher for **Hyprland** (Lua config) with a passive **Quickshell** overlay.

- Frozen MRU list — first `Tab` goes to the previously focused window, further presses dig deeper
- Focus changes only on commit (release `Alt`), so workspaces don't flash while cycling
- Overlay appears after a 120 ms hold, so a quick tap switches silently without flashing the menu
- Quick-tap `Alt+Tab` toggles between the last two windows; after picking any window once, `Alt+Tab` bunny-hops directly between those two
- `Alt+Shift+Tab` cycles backward
- `Alt+Escape` cancels without changing focus
- Overlay shows live window thumbnails, app icons, titles and workspace numbers in MRU order
- Works across workspaces and monitors
- Passive layer-shell overlay: never takes keyboard or pointer focus

## Requirements

- Hyprland 0.56+ using the Lua config (`hyprland.lua`)
- Quickshell 0.3+ (`Quickshell.Hyprland`, `Quickshell.Wayland`, `Quickshell.Widgets`)

## Install

```bash
git clone https://github.com/bug0rig/hypr-mru-switcher.git
cd hypr-mru-switcher
./install.sh
```

The script copies the files into:

- `~/.config/hypr/config/switcher.lua`
- `~/.config/quickshell/switcher/shell.qml`

It also adds `require("config/switcher")` to `~/.config/hypr/hyprland.lua` and the overlay autostart to `~/.config/hypr/config/autostart.lua` if they are missing, then reloads Hyprland and starts the overlay.

### Manual install

1. Copy `hypr/switcher.lua` to `~/.config/hypr/config/switcher.lua`
2. Copy `quickshell/switcher/shell.qml` to `~/.config/quickshell/switcher/shell.qml`
3. Add to `~/.config/hypr/hyprland.lua`:

   ```lua
   require("config/switcher")
   ```

4. Add to `~/.config/hypr/config/autostart.lua`:

   ```lua
   hl.on("hyprland.start", function()
     hl.exec_cmd("env -u LD_LIBRARY_PATH -u LD_LIBRARY_PATH_ORIG quickshell -n -d -c switcher")
   end)
   ```

5. Reload Hyprland (`hyprctl reload`) and start the overlay now with:

   ```bash
   env -u LD_LIBRARY_PATH -u LD_LIBRARY_PATH_ORIG quickshell -n -d -c switcher
   ```

## Keybinds

| Keys | Action |
| --- | --- |
| `Alt+Tab` | Cycle forward through MRU windows |
| `Alt+Shift+Tab` | Cycle backward |
| Release `Alt` | Commit the highlighted window |
| `Alt+Escape` | Cancel and keep the current window |

Holding `Tab` repeats. With only one window the switcher does nothing.

## How it works

`hypr/switcher.lua` freezes the current MRU order using Hyprland's `focus_history_id`, tracks the highlighted index, and writes the order plus selection to `$XDG_RUNTIME_DIR/hypr-switcher.state`. A 10 ms timer watches for `Alt` release, then focuses the selected window once. The overlay write is deferred by `SHOW_DELAY_MS` (120 ms) so quick taps commit without showing the menu. Because focus is not changed while cycling, Hyprland moves the committed window to the front and keeps the origin window second, preserving the intuitive "switch back" order.

`quickshell/switcher/shell.qml` watches the state file and renders the overlay with `ScreencopyView` thumbnails and desktop-entry icons. The window is an overlay layer surface with an empty input mask and no keyboard focus.

## License

MIT
