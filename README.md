<h1>
  <picture><source media="(prefers-color-scheme: dark)" srcset="logo/menuhike-polygon-dark.svg"><img src="logo/menuhike-polygon.svg" width="240" alt="Menu Hike"></picture>
</h1>

English | [日本語](README.ja.md)

Menu Hike is a small, free Mac app that hides and shows menu bar icons, and shows how busy your Mac is, such as CPU and memory usage.

Menu Hike is still in development (before 1.0), but you can already download it from [Releases](../../releases).

<img src="docs/menubar-hidden.png" width="480" alt="The menu bar with icons hidden. The “mh” is solid">

Click the “mh” to show the hidden icons. Click it again to hide them.

<img src="docs/menubar-shown.png" width="480" alt="The menu bar with icons showing. The “mh” is faded">

## Why I made this

On a MacBook with a notch, the menu bar fills up quickly. Some apps that tidy it up ask for permission to control your Mac or see your screen. I use this every day and wanted one that doesn’t need that much access, so I made it.

## What it does

### Tidies the icons

- **Hides icons:** Click the “mh” to hide or show the icons of the apps you choose. When the “mh” is solid, they are hidden. When it is faded, they are showing.
- **Includes macOS icons:** Wi-Fi, Bluetooth, Battery, Focus, Sound, Weather, Time Machine and the others can be hidden the same way, except for the clock and Control Center. Icons it doesn’t know by name are found in the settings of Control Center too. If one is missing, switch it on or off once in System Settings > Menu Bar.
- **Brings back what you turned off:** Icons you switched off in System Settings can show only while the hidden ones do.
- **Hides them again:** If you like, the icons go back into hiding after 5 seconds to 1 minute.
- **Keeps them together:** Hidden icons are gathered to the left of the “mh”. Turn this off to go back to the original order.
- **Changes the spacing:** Icons can sit closer together than the macOS standard.
- **Adds gaps:** Put empty icons with an adjustable width between the others, to separate them into groups.

### Shows usage

- **Shows usage:** Choose from CPU, GPU, memory, CPU temperature and network to show in the menu bar.
- **Shows the details:** Click a number to see the last 5 minutes, the top processes, what is using memory, your local and external IP addresses, and more.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/en/panels-dark.png"><img src="docs/en/panels-light.png" width="840" alt="Panels for CPU, memory, GPU, CPU temperature and network"></picture>

### Other settings

- **General settings:** Choose whether to open Menu Hike at login, and whether it looks light, dark or the same as the system.
- **Languages:** Menu Hike is available in English and Japanese.

## Requirements

- macOS 27 or later (tested with 27.3). On any other version, the app asks first whether to go on
- A Mac with Apple silicon
- No Screen Recording or Accessibility permission is needed

## Install

Download the disk image from [Releases](../../releases), open it, and move MenuHike to Applications.

## First setup

1. Open the app. The settings window appears.
2. Click “Allow Access…”. A window opens with `group.com.apple.controlcenter.plist` already selected, so just click “Allow”.
3. Move the icons you want to hide to “Usually Hidden”, then click “Apply”.

The first time you turn on **Keep hidden icons to the left of the “mh”**, Menu Hike also asks for access to `com.apple.MenuBar.plist`.

If you can’t find the “mh”, open the app again to bring up the settings window.

## Undoing everything

### Before you delete the app

1. Right-click the “mh” and choose “Undo Everything and Quit…”. The hidden icons and the order go back to how they were, the spacing goes back to the macOS standard, and Menu Hike no longer opens at login.
2. Delete the app and `~/Library/Application Support/MenuHike/`.

Other apps take the standard spacing the next time you open them.

“Restore Icons and Quit” in the same menu is for everyday use. It only puts the hidden icons back, and leaves the order, the spacing and the login setting as they are.

### If the app won’t open

- **Icons that are still hidden:** turn them on in System Settings > Menu Bar.
- **Order:** hold ⌘ and drag the icons.
- **Spacing:** run this in Terminal, then reopen your apps.

```bash
defaults -currentHost delete -g NSStatusItemSpacing
killall ControlCenter TextInputMenuAgent
```

## Network use

Menu Hike contacts [country.is](https://country.is/) only to show your external IP address. This happens only while the network panel is open, and the answer is reused for 5 minutes. It sends nothing about your Mac or your apps. You can turn this off in the Usage settings.

The app makes no other connections.

## How it works, and how it stays safe

To hide and show icons, Menu Hike changes the same setting as the switches in System Settings > Menu Bar. This is not a public API, so a macOS update may break it.

<details>
<summary>The rules in detail, and how the spacing works</summary>

- Before it changes anything, it records the apps and their original positions in `~/Library/Application Support/MenuHike/`. It keeps two copies, so it can still recover if one is damaged. If neither can be used, it tells you instead of guessing.
- When you first allow access, it saves a copy of the settings file in the `Backups` folder in the same place.
- When you quit, hidden icons are switched back on or off, as they were before (the order and the spacing stay changed). The same happens after a force quit, and after a crash the app opens again. If that fails, it tells you. After a power failure, open the app again to bring them back.
- Icons you turned off in System Settings are shown only if you move them to “Usually Hidden”. They go back to off when the icons are hidden again and when you quit.
- If you drag a gathered icon to the right of the “mh” yourself, it returns to the left at the next “Apply” or launch. Menu Hike remembers where you put it, and moves it there when you stop gathering the icons or move it to “Always Shown”.
- It reads the settings again just before writing. Still, a change made by System Settings or another app at that very moment can be overwritten.
- If the settings file doesn’t look as expected, it changes nothing.
- An icon that stays when its switch in System Settings is off can’t be hidden. ChatGPT’s logo icon is one: turn it off in the app’s own settings.

The spacing is a macOS setting called `NSStatusItemSpacing`. It stays after you quit Menu Hike. To go back, click “Use Standard”, then “Apply”.

- An app takes the new spacing when it starts. When you click “Apply”, the apps you selected quit normally and open again. Menu Hike never force quits them.
- Security and VPN apps are not reopened.
- The icons of macOS, such as Wi-Fi and the clock, change when “Apply” reopens the parts of macOS that draw them (Control Center and the input menu). No restart is needed. The gaps between two icons of Control Center, such as Wi-Fi and the clock, stay as they are (checked on macOS 27.3).

</details>

## About the numbers

- CPU and GPU show usage.
- CPU temperature is the average of the CPU cores, in °C. It comes from sensors Apple doesn’t document, so take it as a guide. It may differ from other apps by a few degrees. It was tried on M2, M3 and M5 Pro. On other chips the value may be wrong or missing.
- Some macOS processes, such as WindowServer, aren’t included in “Top Processes”.
- “Receiving” may not include macOS itself, such as its updates.

## For developers

### Build

You need Xcode 27 (tested with 27.3).

```bash
./build.sh Release
```

This runs the tests, builds the app and checks for missing translations. The app is saved as `build/dd/Build/Products/Release/MenuHike.app`. Without an argument, the script makes a Debug build.

`./release.sh` makes the disk image to give to people. It needs a Developer ID certificate.

### Folders

| Folder | Contents |
|---|---|
| `Core/` | Reading and writing settings, ordering, measuring |
| `MenuHike/` | Windows, menu bar items, translations |
| `MenuHikeTests/` | Tests |
| `logo/` | Source files for the logo, the app icon and the “mh” |
| `docs/` | Pictures for the README |
| `prototype/` | Experiments made to find out how things work |

Comments and commit messages are partly in Japanese.

## Feedback

Comments, bug reports and ideas are welcome in [Issues](../../issues), in English or Japanese.

## License

The code is under the [MIT License](LICENSE).

The name “Menu Hike”, the logo, the app icon and the character are not included. If you distribute a modified version, please use a different name and artwork. See [BRAND.md](BRAND.md) for details.
