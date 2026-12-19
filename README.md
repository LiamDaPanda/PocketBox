# PocketBox

Play your own dumped Xbox 360 games on your iPhone. The game runs on your Windows PC in
[Xenia Canary](https://github.com/xenia-canary/xenia-canary), [Sunshine](https://github.com/LizardByte/Sunshine)
streams it over your Wi-Fi, and this app shows it with touch controls made for that game.

PocketBox contains no games. Use only discs you own and dumped yourself.

## Set up the PC

1. Put Xenia Canary in a `xenia` folder next to this repository, with an empty `portable.txt` beside
   `xenia_canary.exe`. Start it once so that it creates its config, then close it.
2. Set the Xenia options (Direct3D 12, XInput pad, stable audio decoder, 60 fps cap):

       python host/configure_xenia.py

3. Download the Sunshine `.msi` and the [ViGEmBus](https://github.com/nefarius/ViGEmBus/releases) installer.
   Create a login file for the Sunshine web page at `%LOCALAPPDATA%\PocketBox\sunshine.json`:

       {"user": "pocketbox", "password": "choose-a-long-password"}

   Then run this in an administrator PowerShell:

       host\install-host.ps1 -SunshineMsi <path> -ViGEmExe <path> -CredentialFile "$env:LOCALAPPDATA\PocketBox\sunshine.json"

   It installs both, adds the Sunshine firewall rules, and sets the AMD encoder to ultra low latency.
   On a PC without an AMD card, change `encoder` in the script.
4. Register your games:

       python host/register_games.py "D:\My Xbox 360 ISOs"

### Keep the game off the monitor (optional)

Sunshine streams a screen. With one monitor, the game has to take that monitor over. To avoid that, add an
invisible screen with the [Virtual Display Driver](https://github.com/VirtualDrivers/Virtual-Display-Driver):

1. Download and extract its "Driver Only" zip, then in an administrator PowerShell:

       host\install-virtual-display.ps1 -DriverFolder <extracted folder>

2. Restart Sunshine, then tell it to stream the invisible screen, and switch that screen off for normal use:

       python host/use_virtual_display.py
       powershell -ExecutionPolicy Bypass -File host\virtual-display-off.ps1

While a stream runs, Sunshine switches the invisible screen on as an extra screen, and `host/launch_on_display.ps1`
puts the game on it. Your taskbar and windows stay on the monitor. When the stream ends, Sunshine switches it off.
The game only reads the controller while its window is the active one: clicking another window on the PC pauses
your input until the game window is active again. The mouse can also slide off the right edge of the monitor onto
the invisible screen while a stream runs.
PC sound still goes to the phone during a stream. `python host/use_virtual_display.py --off` goes back to the monitor.

If the monitor ever stays black, start Windows in Safe Mode and remove **Virtual Display Driver** under
Device Manager, Display adapters.

## Install the app

Download `PocketBox.ipa` from [Releases](../../releases/latest). It is unsigned.

- **LiveContainer:** tap **+**, choose the IPA, then start PocketBox.
- **SideStore:** My Apps, **+**, choose the IPA.

If the app does not find the PC, open iOS Settings, Privacy & Security, Local Network, and turn on
**LiveContainer**. If it still does not work, install the IPA through SideStore instead.

## Pair the phone

1. Put the phone on the same Wi-Fi as the PC and open PocketBox.
2. Tap your PC. If it is not listed, tap **+** and type the PC's IP address. The app shows a PIN.
3. On the PC, open <https://localhost:47990>, accept the certificate warning, sign in with the login from
   `sunshine.json`, open **PIN**, and enter the PIN and any device name.
4. Tap a game.

## Add a game

1. Put the ISO in your ISO folder and run `python host/register_games.py "<folder>"` again. The app name comes from
   the file name without the parts in brackets. Files that are not Xbox discs are skipped.
2. The game now appears in PocketBox with the default controls.
3. To give it its own controls, either edit them on the phone (**Menu**, widget layout), or add
   `PocketBox/Layouts/<game>.layout.json`. Copy `dantes-inferno.layout.json` as a start. `match` holds lower-case
   text to look for in the Sunshine app name. Check the result with `python scripts/check_layouts.py`.

Layouts edited on the phone are saved per game in the app's `Documents/Layouts/<game>.json` and win over the bundled
ones. Delete that file to get the bundled layout back.

### Layout format

| Key | Meaning |
| --- | --- |
| `cmd` | `OSCA` `OSCB` `OSCX` `OSCY` `LB` `RB` `LT` `RT` `OSCL3` `OSCR3` `OSCSTART` `OSCBACK` `DPAD`, `LSPAD` and `RSPAD` (sticks), `TURBOA` `TURBOB` `TURBOX` `TURBOY`, `TOOLBOX` (menu) |
| `label` | Text on the button. `Light\|X` shows a small X under Light |
| `left` `right` `top` `bottom` | Distance from that screen edge, in points on a 390 pt high screen |
| `w` `h`, or `d` | Size, or diameter for a round button |
| `floating` | The stick centre is where the thumb lands |
| `sensitivity`, `alpha` | Stick sensitivity, button opacity |

A `TURBO` button switches rapid fire on for its face button. Hold the face button to mash it.

## Dante's Inferno

| Touch | Xbox 360 | Action |
| --- | --- | --- |
| Left side | Left stick | Move |
| Swipe on the right side | Right stick | Dodge |
| Light, Heavy | X, Y | Light attack, heavy attack |
| Jump, Cross | A, B | Jump, Holy Cross |
| Block | LT | Block, special combos |
| Magic | LB | Hold, then press A, B, X or Y |
| Grab | RT | Grab |
| Use | RB | Interact |

Magic and Use together release Redemption. Names come from the game's manual.

Xenia's newer audio decoder can lose sound and then hang this game
([report](https://github.com/xenia-canary/game-compatibility/issues/516)), so `configure_xenia.py` selects the old one.

## Saving

The game saves by itself at its checkpoints, like on the console, and continues from the last one. Xenia keeps those
saves in its `content` folder next to `xenia_canary.exe`; copy that folder to back them up.
Save states (freeze and resume at any moment) are not available: Xenia Canary has no working save-state feature.

## Stop playing

Tap **Exit** at the top of the screen and confirm. That also closes the game on the PC. **Menu**, then disconnect, does the same. If the connection only drops, the game keeps running so that
you can continue: tap the game again.

## Accessibility

- Every control is at least 36 pt and is labelled with its action in high contrast.
- VoiceOver and Switch Control read the action ("Light, X", "Rapid fire for A", "Move, left stick"), and controls take
  touches directly, without the VoiceOver double tap.
- The Debug screen follows the text size set in iOS Settings.
- Holding two buttons at once is hard for some players. To make a button stay down after one tap, add
  `"buttonMode": 3` to it in the layout file (for example on `LB` for Magic).
- The turbo buttons remove the need to mash: switch one on, then hold the face button.

## Logs, latency and fps

A small line at the top of the stream shows fps, dropped frames, bitrate and network latency. **Menu**, stats overlay,
switches it off or on. For the full numbers and the log, tap **Debug** on the PC list, or **Menu** and **Debug** during a stream. The log is also in `Documents/PocketBox.log`.

## Update the app

Every push to `main` builds a new IPA and publishes it under Releases. Install it over the old one, and settings,
pairing and layouts stay. To take new changes from upstream, merge its `Integration` branch and push.

## License and credits

GPLv3, see [LICENSE.txt](LICENSE.txt). PocketBox is a fork of
[VoidLink](https://github.com/The-Fried-Fish/VoidLink-previously-moonlight-zwm) by True Zhuanjia and contributors, which
is based on [Moonlight iOS](https://github.com/moonlight-stream/moonlight-ios) by the Moonlight team. The original
readme with the full credits is [README.upstream.md](README.upstream.md).
PocketBox is not affiliated with those projects, Microsoft or EA.
