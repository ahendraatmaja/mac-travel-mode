<p align="center"><img src="assets/icon.png" width="128" alt="Travel Mode icon"></p>

# Travel Mode for Mac

Close your MacBook's lid and keep it working: long downloads, builds, AI coding sessions you
follow from your phone. Travel Mode keeps the Mac awake with the lid closed, **locks the screen
when you close it**, tells you whether Wi-Fi is on your **iPhone Personal Hotspot**, and can
**rejoin the hotspot** when Wi-Fi drops.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
    <img src="assets/screenshot-light.png" width="400" alt="Travel Mode window: on, on the iPhone hotspot, 82% battery">
  </picture>
</p>

## Why

macOS always sleeps when you close the lid, unless an external display is plugged in.
`caffeinate` and most "keep awake" apps only stop *idle* sleep, not lid-close sleep.
Travel Mode uses the built-in `pmset disablesleep` switch, and adds what you want on the road:
an automatic screen lock, a hotspot check and a way back onto the hotspot.

## What it does

| | |
|---|---|
| **Stays awake with the lid closed** | `pmset -a disablesleep 1` while on, back to normal when off |
| **Locks on lid close** | A small background watcher locks the screen within about 2 seconds of the lid closing |
| **Hotspot check** | Shows "On your iPhone hotspot", or a warning when you're on anything else |
| **Join and rejoin (optional)** | Save your hotspot's name and password once: a **Join** button, and while on, Travel Mode joins the hotspot again when Wi-Fi drops |
| **Wi-Fi log** | While on, notes when Wi-Fi drops, each rejoin attempt, and how long until it's back |
| **Battery at a glance** | Shown in the window and the menu bar menu |
| **Menu bar icon (optional)** | A suitcase icon, filled when on, with Turn On / Off in its menu |
| **Survives restarts** | If you restart while it's on, the watcher comes back on its own |
| **Update check** | Click **Check for Updates** to see if there's a newer release, with a link to it on GitHub |

The app asks for your Mac password (the normal macOS dialog) each time you turn it on or off.
Your password goes to macOS, never to the app. If the screen lock can't start, Travel Mode
turns normal sleep straight back on rather than leave an unlocked Mac awake, and the window
warns you if the lock ever stops while Travel Mode is on.

## Install

Requires macOS 13 or later on Apple silicon or Intel, and an administrator account.

### From the disk image

1. Download `Travel-Mode-<version>.dmg` from the
   [Releases](https://github.com/ahendraatmaja/mac-travel-mode/releases) page and open it.
2. Drag **Travel Mode** onto **Applications**, then eject the disk image.
3. Open Travel Mode from Applications.

**First launch:** the app isn't notarised by Apple yet, so macOS says it can't verify it.
Click **Done**, open **System Settings > Privacy & Security**, scroll down to the message about
Travel Mode, click **Open Anyway** and confirm with your password. You only do this once.
(Comfortable in Terminal? `xattr -dr com.apple.quarantine "/Applications/Travel Mode.app"`
does the same.)

To use the `travel-mode` command as well:
`ln -s "/Applications/Travel Mode.app/Contents/Resources/bin/travel-mode" ~/.local/bin/travel-mode`

### From source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/ahendraatmaja/mac-travel-mode.git
cd mac-travel-mode
./install.sh
```

This builds **Travel Mode.app** (a small native Swift app) into `~/Applications` and adds the
`travel-mode` command in `~/.local/bin`. Running `./install.sh` again upgrades in place, even
while Travel Mode is on. A source build runs without the first-launch approval.

Nothing is downloaded at install time. While Travel Mode is off, nothing runs in the background
(the app itself only if you keep it open in the menu bar).

## Use

**App:** press Cmd+Space, type "Travel Mode", press Return. It's a normal Mac window with the
usual close, minimise and zoom buttons (Cmd+W, Cmd+M, Cmd+Q work too).

**Menu bar:** switch on **Show in menu bar** to keep a suitcase icon in the menu bar (filled while
Travel Mode is on). Its menu shows the status, Turn On / Off, Join (with a saved hotspot), Check
for Updates and Open. With
the icon on, closing the window keeps Travel Mode in the menu bar; with it off, closing the
window quits the app. To have the icon after a restart, add Travel Mode to **System Settings >
General > Login Items**.

**Command line:**

```text
travel-mode on | off | toggle | status
travel-mode wifi              hotspot / other / off / none, plus a message
travel-mode hotspot           show the saved hotspot
travel-mode hotspot set       save a hotspot (asks for its name and Wi-Fi password)
travel-mode hotspot forget    delete the saved hotspot
travel-mode join              join the saved hotspot now
travel-mode log               recent lid locks, Wi-Fi changes and rejoin attempts
```

## Updates

Click **Check for Updates** at the bottom of the window (also in the **Travel Mode** menu and the
menu bar menu). It asks GitHub for this repository's latest release and shows either "You're up
to date" or the new version with a **View on GitHub** link. If the check can't get through
(offline, a hotel Wi-Fi sign-in page, GitHub busy), it says why and links to the releases page so
you can look yourself. Travel Mode never checks on its own, and never downloads or installs
anything itself.

To update: download the new disk image from the release page, quit Travel Mode, drag the new
Travel Mode onto Applications and choose **Replace**. Your settings stay. If Travel Mode was on,
it keeps running, and the background watcher switches to the new version the next time you open
the app. From source: `git pull`, then `./install.sh`.

Want to hear about new versions without checking? On GitHub, click **Watch > Custom > Releases**
on this repository.

## Getting on your hotspot, and back on after a drop

You can always join your iPhone's hotspot from the **Wi-Fi menu** in the menu bar, under Personal
Hotspot. Travel Mode shows a warning while you're on anything else.

### Let Travel Mode join it

Click **Set Up…** next to **Hotspot** and enter the hotspot's name and Wi-Fi password. Both are on
the iPhone under **Settings > Personal Hotspot**. After that:

- a **Join** button appears in the window and the menu bar menu whenever you're not on the hotspot;
- while Travel Mode is on and Wi-Fi has no network, it joins the hotspot by itself: the first try
  10 seconds after the drop, then every 30 seconds for 5 minutes, then every 2 minutes. Each try
  is in the log (`travel-mode log`).

It only joins when Wi-Fi has **no** network. If macOS moved to another saved network, or you
switched Wi-Fi off, Travel Mode leaves that alone. It joins only a network that asks for the
password: a network without one that copies your hotspot's name is refused.

Why you have to type the password: when your iPhone and Mac share an Apple Account, the Mac gets
the hotspot password from iCloud, and only macOS's own Wi-Fi menu can use that copy. A join
without the password fails with error -3900. If you change the password on the iPhone, change it
in Travel Mode too (**Change…**).

**One limit:** Travel Mode can only join a hotspot it can see. An iPhone stops showing its hotspot
some time after the last device leaves, and only the Wi-Fi menu can wake it again (over Bluetooth).
So a short drop is rejoined, and a long one waits until the hotspot is visible again. To keep it
visible: on the iPhone, open **Settings > Personal Hotspot**, turn on **Allow Others to Join** and
**Maximize Compatibility**, and avoid Low Power Mode while travelling. A USB cable to the iPhone
is the most reliable of all, and Travel Mode recognises it as your hotspot too.

### Or leave it to macOS

Without a saved hotspot, Travel Mode joins nothing. Open **System Settings > Wi-Fi** and set
**Ask to join hotspots** to **Automatic** (macOS 26 or later; older versions word it differently).
macOS then reconnects the same way the Wi-Fi menu does, and can wake the iPhone. If another saved
Wi-Fi network is in range, macOS may choose that one instead. Both ways can be on together.

## How the hotspot check works

On recent macOS versions, the name of the current Wi-Fi network counts as location data and is hidden
from scripts (`<redacted>`) unless you grant Location Services. Travel Mode doesn't need it:
an iPhone or iPad Personal Hotspot always uses the `172.20.10.0/28` network with router
`172.20.10.1`. Travel Mode reads each network interface's own router address, so a VPN doesn't
confuse it.

To show the network's name, a small helper (`wifiname`) reads it from the copy of the current
network's details that macOS keeps in its network state, with no extra permissions. That name is
only displayed. If a future macOS hides it there too, the window just leaves the name out.

Android hotspots use other addresses and show as "another Wi-Fi network". Any network can hand
out the iPhone's addresses, so a lookalike would show as a hotspot too.

## How joining works

A second helper (`hotspot`) keeps the saved hotspot and joins it.

- **Where the password is.** In your login keychain, as an item called "Travel Mode hotspot". Only
  the helper may read it: macOS ties the item to that exact program. The password is never in a
  settings file, a log, or a command line (where other programs could see it), and Travel Mode
  never shows it again. Check or delete the item in **Keychain Access**.
- **After an update.** A new version of the helper counts as a different program, so it may not
  be allowed to read the item. Travel Mode then shows a warning and **Enter Password…**; it never
  shows a keychain prompt while the lid is closed.
- **A wrong password.** Nothing can check the password when you save it, only the iPhone at the
  next join. If the iPhone refuses it, the log says so, the window shows a warning and
  **Enter Password…**, and Travel Mode tries only every 2 minutes until you save it again. Tick
  **Show password** while typing to compare it with the iPhone's screen.
- **How it joins.** It scans for that one name, refuses a match without a password, and asks
  macOS's Wi-Fi framework (CoreWLAN) to join with the saved password. macOS hides network names in
  scan results from programs without Location Services and then won't join a result that has no
  name, so the helper writes the name it asked for back into its copy of the result. That step
  uses two calls CoreWLAN doesn't document. If a future macOS removes them, joining fails with a
  message, and everything else keeps working.

## Privacy

- Travel Mode has no accounts, analytics or tracking.
- It goes online only when you click **Check for Updates**: one anonymous request to
  `api.github.com` for this repository's latest release. Like any web request, GitHub sees your IP
  address; the app sends nothing else about you or your Mac.
- The event log stays on your Mac (see "Files it touches") and is deleted when you uninstall.
- It joins a Wi-Fi network only if you saved a hotspot, and only that one. It never changes or
  forgets the networks macOS knows.
- A saved hotspot's name and password stay in your Mac's login keychain. They are never sent
  anywhere.

## Travel tips

- **Heat:** a closed laptop in a bag has little airflow. Light work is fine; avoid long heavy
  workloads inside a tight sleeve.
- **Battery:** it never sleeps while on, even on battery. Turn it off when you arrive.
- **Internet:** connect to your hotspot *before* closing the lid, and save it in Travel Mode so a
  drop is rejoined.

## Uninstall

In the app, choose **Travel Mode > Uninstall Travel Mode…** (or run `./uninstall.sh` from the
source folder). Either way it restores normal sleep (asking for your password if Travel Mode is
on) and removes the app, the command, the background watcher, the saved hotspot and the settings.

Please don't just drag the app to the Trash while Travel Mode is on: your Mac would stay set to
never sleep. If that happens, run `sudo pmset -a disablesleep 0` in Terminal.

## Files it touches

| Path | What |
|---|---|
| `~/Applications/Travel Mode.app` | The app (the scripts live inside it) |
| `~/.local/bin/travel-mode` | Link to the command |
| `~/Library/LaunchAgents/io.github.ahendraatmaja.mac-travel-mode.lid-lock.plist` | The watcher (lid lock, Wi-Fi log, hotspot rejoin), only while on |
| `~/Library/Logs/travel-mode.log` | Lid locks, Wi-Fi changes and rejoin attempts (trimmed to the newest 1000 lines past 512 KB) |
| Login keychain item "Travel Mode hotspot" | The saved hotspot's name and password, only if you set one up |
| `~/Library/Application Support/Travel Mode/hotspot-refused` | An empty file, present only while the iPhone has refused the saved password |
| `~/Library/Preferences/io.github.ahendraatmaja.mac-travel-mode.plist` | The "Show in menu bar" choice and window position |
| System power setting `SleepDisabled` | Set to 1 while on, 0 when off |

## Development

`./test.sh` replays Wi-Fi sequences (hotspot drop and recovery, long outage, rejoin attempts and
their back-off, switching networks, Wi-Fi off) through the watcher with a simulated clock, and
checks the launchd file for unusual install folders. It changes nothing on your Mac and never
touches Wi-Fi or the keychain.

The app is one Swift file (`src/app/main.swift`) driving the `travel-mode` script. `./build.sh`
builds a universal app (Apple silicon + Intel); `./make-dmg.sh` wraps it in a drag-to-Applications
disk image (`build/Travel-Mode-<version>.dmg`), and signs and notarises it when `SIGN_IDENTITY`
and `NOTARY_PROFILE` are set (see the script). In a fork, build with
`UPDATE_REPO=<owner>/<repo> ./build.sh` so the update check follows your releases; run
`"build/Travel Mode.app/Contents/MacOS/TravelMode" --check-update` to test it. To redraw the
README screenshots: `"build/Travel Mode.app/Contents/MacOS/TravelMode" --snapshot out.png --demo`
(add `--dark` for dark mode, `--away` for the not-on-hotspot warning, `--sheet` for the hotspot
sheet).

## License

MIT
