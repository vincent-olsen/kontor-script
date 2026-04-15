# kontor

A lightweight macOS CLI for saving and restoring window layouts per external display. Named profiles, pixel-exact positions, custom gaps — no grid tiling, no GUI, just a shell script.

Built for the case where your laptop lid is closed and you're working off a large external display (42" TV, 4K monitor, etc.) and want to stop manually dragging the same five apps into the same five positions every time you plug in.

## Why this exists

macOS has unreliable built-in window position memory for external displays. Hot-plug a monitor and windows get reshuffled. Tools like Magnet and Rectangle snap to a grid, but on a large display you often want specific pixel placements with whitespace between windows — not wall-to-wall tiles. Moom and Display Maid solve this but cost money and add GUI overhead.

`kontor` is a ~460-line bash script. Save your current arrangement, restore it later, done.

## Installation

```bash
# Put it on your PATH
cp kontor /usr/local/bin/kontor
chmod +x /usr/local/bin/kontor

# Identify your external display
kontor displays
# Look for your monitor's model name (e.g. "DELL U2723QE")

# Lock kontor to that specific display
echo 'export KONTOR_DISPLAY="DELL U2723QE"' >> ~/.zshrc
source ~/.zshrc
```

The `KONTOR_DISPLAY` guard prevents restore from running when the external display isn't connected — so you don't accidentally scramble your laptop's built-in display layout.

### Accessibility permission

On first run, macOS will prompt you to grant your terminal app Accessibility access under `System Settings → Privacy & Security → Accessibility`. This is required for any process that manipulates other apps' windows via `osascript`. Approve it once and you're done.

## Usage

| Command | Description |
|---|---|
| `kontor save <profile> [description]` | Capture current window layout |
| `kontor <profile>` | Restore a saved layout |
| `kontor list` | Show all profiles with apps and descriptions |
| `kontor rm <profile>` | Delete a profile |
| `kontor rename <old> <new>` | Rename a profile |
| `kontor edit <profile>` | Open profile JSON in `$EDITOR` for manual tweaking |
| `kontor current` | Print current window positions without saving |
| `kontor displays` | Show connected displays (for initial setup) |
| `kontor help` | Usage reference |

Profiles are stored as JSON under `~/.config/kontor/`.

### Example workflow

```bash
# Arrange windows exactly how you want them on the external display
# Then capture the layout
kontor save code "IDE + terminal + browser + Slack + Claude"

# Next time you plug in the monitor, open your apps, then:
kontor code
```

Any argument that isn't a known subcommand is treated as a profile name to restore. So `kontor code`, `kontor writing`, `kontor meetings` all just work as restore shortcuts.

### What restore does

1. Checks that `KONTOR_DISPLAY` is connected (bails out if not)
2. Repositions every window in the profile by **window index per app** (1st window, 2nd window, etc.) — not by title, so it's agnostic to which browser tab or document you had open when you saved
3. Hides any currently-visible app that isn't part of the profile (same as Cmd+H — apps stay running, just tucked away)
4. Prints a summary of what moved and what was hidden

## How it works

A few design notes, since the obvious approaches don't all work.

### Window enumeration: two-pass capture

The script uses a two-pass strategy to enumerate windows, because no single macOS API covers all apps cleanly:

**Pass 1 — System Events (`osascript` via JXA):**
```javascript
Application("System Events").processes.whose({visible: true})()
```
This works for nearly all native macOS apps. It reads window positions and sizes through the Accessibility API. Fast, reliable, and distinguishes between hidden (Cmd+H) and visible processes via `proc.visible()`.

**Pass 2 — Direct app scripting:**
Some Electron-based apps (Claude, Spotify, Discord) register as visible processes but their windows are invisible to System Events. They're still scriptable through the Standard Suite though, so the script falls back to:
```javascript
Application("Claude").windows()[0].bounds()
```
which returns `{x, y, width, height}` for apps that support it.

The alternative I tried first was `CGWindowListCopyWindowInfo` via `ObjC.import('Quartz')` in JXA — the same low-level API that yabai and screenshot tools use. That function isn't bridged through JXA's ObjC import on recent macOS versions, so it throws `TypeError: $.CGWindowListCopyWindowInfo is not a function`. You can reach it from Python with `pyobjc-framework-Quartz`, but that isn't guaranteed to be present on CommandLineTools Python — hence the two-pass JXA approach, which uses only what ships with every Mac.

### Restore: index-based matching

Each saved window records its `idx` within its app (1st, 2nd, etc.) and the `method` that captured it (`se` or `bounds`). Restore repositions `window {idx}` of the matching app. This makes the script title-agnostic — if you saved while Arc was on one tab and restore while on another, it still works because we don't care about the window title.

Restore also uses the same capture method first (SE-captured apps restored via SE, bounds-captured apps restored via direct bounds) and falls back to the other method if needed.

### Display guard

`system_profiler SPDisplaysDataType` is parsed to check for the display model name stored in `KONTOR_DISPLAY`. This is a substring match, so `"DELL U2723QE"` matches a display reporting exactly that model. The restore bails out with a clear error if the target display isn't connected, which is what you want when your external monitor is unplugged.

### Hide-other-apps

After positioning the profile's windows, the restore queries all currently-visible processes and sets `visible of process "AppName" to false` for anything not in the profile (minus a denylist of system apps like Finder, Dock, SystemUIServer). This gives you a clean workspace with just the apps you wanted for that context. Apps aren't quit, just hidden.

## Profile format

A saved profile is JSON. Example:

```json
{
  "profile": "code",
  "description": "IDE + terminal + browser + Slack + Claude",
  "savedAt": "2026-04-15T10:34:00",
  "display": "DELL U2723QE",
  "apps": ["Arc", "Claude", "Code", "Slack", "iTerm2"],
  "windowCount": 5,
  "windows": [
    {
      "app": "Arc",
      "title": "kontor on GitHub",
      "idx": 1,
      "method": "se",
      "x": 1512,
      "y": 25,
      "w": 1400,
      "h": 1300
    }
  ]
}
```

You can edit profiles directly with `kontor edit <profile>` — useful for tweaking pixel positions without having to rearrange windows manually and re-save.

## Limitations

- **Single-display only.** The display guard is a single match. If you run a multi-monitor setup with several externals, you'd need to extend the script to store a per-display profile.
- **App must be open during restore.** If Slack isn't running, it won't get positioned. Restore doesn't launch apps.
- **Electron apps with non-scriptable windows won't be captured.** The Standard Suite is usually there, but a few Electron apps strip it out.
- **Window counts must match between save and restore.** If you saved with 3 Arc windows and only have 2 open during restore, the 3rd won't be positioned (you'll see "fewer windows open" in the output).

## Troubleshooting

**Restore reports "not running or fewer windows open":** The app isn't open, or you have fewer windows open than when you saved. Open the app, arrange as needed, re-save if the layout changed.

**`kontor current` shows an app as missing, but it's clearly on screen:** That app is likely an Electron app whose windows are invisible to System Events *and* doesn't expose the Standard Suite scripting interface. Rare, but possible.

**Nothing moves when I run restore:** Check that Accessibility permission is granted for your terminal in `System Settings → Privacy & Security → Accessibility`.

**Display guard blocks restore when the external is connected:** Run `kontor displays` and check the full output section — the model name reported by `system_profiler` might differ from what you set in `KONTOR_DISPLAY`.

## License

MIT.
