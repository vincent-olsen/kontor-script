# kontor

Save and restore macOS window layouts from the terminal. Arrange your windows once, save them as a named profile, and put every window back in place with one command the next time you plug in your monitor.

Positions are pixel-exact, so you keep the gaps between windows that a grid tiler would snap away. *Kontor* is Norwegian for "office".

```text
$ kontor save code "IDE + terminal + browser"
Saving layout: code
  Captured 4 windows across 3 apps
    - Code (2 windows)
    - Safari
    - Terminal
  Restores only while connected to: DELL U2723QE
  Description: IDE + terminal + browser
Saved to: /Users/you/.config/kontor/code.json

$ kontor code
Restoring layout: code
  IDE + terminal + browser
  ✓ Code — 2 placed
  ✓ Safari — 1 placed
  ✓ Terminal — 1 placed

  4 restored
  Hidden: Mail, Music
```

## Why

macOS is unreliable at remembering where windows go on an external display. Plug a monitor in, and windows get reshuffled. Tools like Rectangle and Magnet snap windows to a grid, which isn't what you want on a large display with space between windows. Hence kontor: save the exact arrangement once, and restore it whenever you sit down at that desk again.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/main/install.sh | bash
```

That's the whole setup. The installer:

1. Checks that you're on macOS and that `python3` works. If it doesn't, it opens the Xcode Command Line Tools installer and asks you to run it again afterwards.
2. Installs `kontor` to `/usr/local/bin` when that is writable without sudo, otherwise to `~/.local/bin`. It never uses sudo.
3. Adds that directory to your `PATH` in `~/.zshrc`, your bash login file (the first of `~/.bash_profile`, `~/.bash_login` and `~/.profile` that exists) or fish's `conf.d` if it isn't there already.
4. Runs `kontor doctor`, which triggers the macOS permission prompts and checks that everything works.

There is nothing to configure afterwards. kontor detects your displays by itself (see [Display check](#display-check)).

### Read it before you run it

Piping a script into `bash` asks for trust. If you'd rather look first:

```bash
curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/main/install.sh -o install.sh
less install.sh
bash install.sh
```

Or install from a clone, which uses the `kontor` in the clone instead of downloading it:

```bash
git clone https://github.com/vincent-olsen/kontor-script.git
cd kontor-script
./install.sh
```

### Install a fixed release

The command above installs what is on `main`. Each [release](https://github.com/vincent-olsen/kontor-script/releases) lists a command that installs that version instead and refuses to install unless `kontor` has the release's SHA-256 checksum:

```bash
curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/<tag>/install.sh | KONTOR_REF=<tag> KONTOR_SHA256=<checksum> bash
```

### Installer options

Set these in front of `bash`, e.g. `curl -fsSL <url> | KONTOR_INSTALL_DIR=~/bin bash`.

| Variable | Effect |
|---|---|
| `KONTOR_INSTALL_DIR` | Install somewhere else |
| `KONTOR_REF` | Install a tag or branch instead of `main` |
| `KONTOR_NO_MODIFY_PATH=1` | Don't touch shell startup files; print the line to add instead |
| `KONTOR_SHA256` | Refuse to install unless the downloaded `kontor` has this SHA-256 |

### Permissions

macOS asks for two permissions for the terminal app you run kontor from (Terminal, iTerm, Ghostty, and so on):

- **Automation → System Events**, so kontor can list apps and their windows
- **Accessibility**, so kontor can read and move those windows

The installer triggers both prompts. If you miss one, turn it on under `System Settings → Privacy & Security`, restart the terminal and run `kontor doctor` again.

Some apps, mostly Electron apps, hide their windows from System Events. kontor then asks the app directly, and macOS shows one more prompt per app the first time ("Terminal wants to control Slack"). Allow it for the apps you want in your layouts.

## Quick start

First, open the apps you want and arrange the windows exactly how you like them. Then save the layout:

```bash
kontor save code "IDE + terminal + browser"
```

Next time you plug in the monitor, open the same apps and run:

```bash
kontor code
```

Any argument that isn't a command is treated as a profile name, so `kontor code`, `kontor writing` and `kontor meetings` all restore their profiles. Save as many as you like and see them with `kontor list`. A profile whose name is a command, such as `doctor`, `version` or `restore`, restores with `kontor restore <profile>`; or give it another name with `kontor rename`.

## Commands

| Command | Description |
|---|---|
| `kontor save <profile> [description]` | Save the current window layout |
| `kontor <profile> [--force]` | Restore a profile. `--force` skips the display check |
| `kontor list` | List profiles with their apps, displays and descriptions |
| `kontor rm <profile>` | Delete a profile |
| `kontor rename <profile> <new-name>` | Rename a profile |
| `kontor edit <profile>` | Open the profile JSON in `$VISUAL` or `$EDITOR` to tweak positions by hand |
| `kontor current` | Print current window positions without saving |
| `kontor displays` | Show connected displays and which ones a save will record |
| `kontor doctor` | Check dependencies and permissions |
| `kontor version` | Print the version |
| `kontor help` | Usage reference |

Profile names can contain letters, digits, `.`, `_` and `-`. Profiles are stored as JSON in `~/.config/kontor/`.

## What restore does

1. **Checks the displays.** If an external display from the profile isn't connected, restore stops instead of moving windows off-screen.
2. **Matches windows.** For each app it pairs saved windows with open windows by title first (exact, then partial, then fuzzy). The rest go to open windows that have a title, closest in size to the saved window first. That way it still works when your browser is on a different tab than when you saved.
3. **Places them.** Position and size are set and checked, with a retry for apps that ignore the first attempt. If an app has more windows open than the profile saved, the extra ones stay where they are, so settings windows and palettes keep their size.
4. **Restores the stacking order.** Apps come back in the order they were stacked, and each app's windows in their saved order, so the window that was in front when you saved ends up in front again. macOS raises all windows of an app together, so windows of different apps can't be interleaved.
5. **Hides everything else.** Apps that aren't in the profile are hidden, like Cmd+H. They keep running.

If you run two copies of the same app (e.g. duplicated `.app` bundles for separate accounts), kontor tells them apart by their bundle path and puts each copy's windows back where they belong. A copy that isn't in the profile is hidden like any other app. This needs System Events to see their windows; see [Limitations](#limitations).

## Display check

When you save, kontor records the name of every external display that is connected. Restore then only runs while those displays are connected. A profile saved on the laptop screen alone has no display check.

Run `kontor displays` to see what is connected and what a save would record:

```text
Connected displays:

  Color LCD                      built-in  1800 x 1169 @ 120.00Hz  (main)
  DELL U2723QE                   external  3840 x 2160 @ 60.00Hz

  Profiles saved now restore only while connected to: DELL U2723QE
```

You normally don't need anything else. However, if you want one rule for all profiles, set `KONTOR_DISPLAY`. Restore then requires a connected display whose name contains that value, whatever the profile stored. The value can also be part of an external display's serial number, product id or resolution, as `system_profiler SPDisplaysDataType` shows them:

```bash
export KONTOR_DISPLAY="DELL"
```

## Profile format

A profile is plain JSON, and `kontor edit <profile>` opens it in your editor. Useful when you want to nudge a window a few pixels without rearranging everything and saving again.

```json
{
  "profile": "code",
  "description": "IDE + terminal + browser",
  "savedAt": "2026-12-10T09:30:00",
  "displays": ["DELL U2723QE"],
  "apps": ["Code", "Safari", "Terminal"],
  "windowCount": 4,
  "windows": [
    {
      "app": "Safari",
      "appPath": "/Applications/Safari.app",
      "bundleId": "com.apple.Safari",
      "pid": 812,
      "title": "kontor on GitHub",
      "idx": 1,
      "method": "se",
      "x": 1512,
      "y": 25,
      "w": 1400,
      "h": 1300,
      "z": 2
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `x`, `y`, `w`, `h` | Position and size in macOS global coordinates, top-left origin |
| `title` | Window title at save time, used to match windows on restore |
| `idx` | Window number within the app at save time, for reference only. Restore matches by title and size, and changing it does nothing |
| `appPath` | Bundle path, used to tell copies of the same app apart |
| `method` | `se` (captured via System Events) or `bounds` (captured via the app's own scripting) |
| `z` | Stacking order at save time, 0 is frontmost |
| `displays` | External displays required for restore |

## How it works

kontor is two scripts: `kontor` itself (bash with embedded JXA and Python) and `install.sh`. It only uses what ships with macOS plus `python3` from the Command Line Tools. A few design notes, since the obvious approaches don't all work:

**Window capture runs in two passes.** First, System Events reads windows through the Accessibility API. That covers nearly every native app. Secondly, some Electron apps register as visible processes while their windows stay invisible to System Events. For those, kontor asks the app directly through the Standard Suite (`Application("Slack").windows()[0].bounds()`).

**Stacking order comes from CoreGraphics.** System Events can't tell which window is in front across apps. Hence, kontor calls `CGWindowListCopyWindowInfo` from JXA (through `ObjC.bindFunction`, since a plain `ObjC.import` doesn't expose it) and matches each window by process id and position.

**Restore looks up processes through NSWorkspace.** It answers in-process instead of one Apple Event per property, so restore stays fast even with slow-to-respond apps like Docker running.

**Displays come from `system_profiler SPDisplaysDataType -json`.** Built-in panels are recognised by their connection type, so the check works the same with the lid open or closed.

## Limitations

- **Restore doesn't launch apps.** Open them first; apps that aren't running are listed as skipped.
- **Positions are absolute.** If you change the display arrangement or resolution in System Settings, saved positions point to the wrong place. Save the profile again.
- **Displays are matched by name.** Two identical monitors have the same name, so kontor can't tell which one is on the left.
- **Some apps can't be captured.** An Electron app that hides its windows from System Events *and* has no scripting support won't show up in `kontor current`.
- **Copies of an app that hide their windows can't be told apart.** When two copies of one app (same bundle id) both hide their windows from System Events, asking the app directly reaches only one of them. kontor saves that copy's windows and prints a warning naming the other copy, whose windows are left out. Restore leaves both copies visible.
- **Restore hides every other app.** That's the point for focused layouts, but worth knowing before you run it with unsaved work in view.

## Troubleshooting

**Nothing moves, or `save` finds no windows.** Run `kontor doctor`. Missing Accessibility or Automation access is the usual cause. After granting access, restart the terminal app.

**"Display '…' is not connected".** The profile was saved with a display that isn't connected now. Compare with `kontor displays`. Then either connect it, run `kontor restore <profile> --force`, or arrange the windows and save the profile again.

**An app is listed as "not running" or "no windows found".** Open the app, or the window, and restore again.

**A window lands slightly off.** macOS clamps windows to the visible screen area and some apps enforce a minimum size. Adjust the numbers with `kontor edit <profile>`.

**macOS asks for permissions again after a terminal update.** Permissions are tied to the app's code signature. Turn them back on in System Settings and run `kontor doctor`.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/vincent-olsen/kontor-script/main/install.sh | bash -s -- --uninstall
```

This removes the `kontor` binary and the `PATH` line the installer added. Your profiles stay in `~/.config/kontor`; delete that folder too if you want them gone.

## Contributing

Issues and pull requests are welcome. For a security problem, follow [SECURITY.md](SECURITY.md) instead of opening an issue. Before opening a pull request, run:

```bash
bash -n kontor install.sh
shellcheck kontor install.sh
/usr/bin/python3 -I tests/test_kontor.py
```

The unit tests load the Python embedded in `kontor` and test window matching, process lookup, the display check and profile parsing, without touching any windows. Then test `kontor save`, `kontor <profile>` and `kontor doctor` on your own setup, and mention your macOS version in the pull request. CI runs the same checks on every pull request, and also compiles the Python and JavaScript embedded in `kontor`.

To release, set `KONTOR_VERSION` in `kontor`, merge to `main` and push a tag `v` plus that version (e.g. `v1.0.0`). The release workflow runs the checks on the tag, refuses a tag that doesn't match `KONTOR_VERSION`, and publishes `kontor`, `install.sh` and their checksums with the install command.

## License

[MIT](LICENSE)
