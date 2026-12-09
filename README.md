<div align="center">

<a href="https://lxpuss.github.io/fastconfig/">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/fastconfig-wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/fastconfig-wordmark-light.png">
    <img src="assets/fastconfig-wordmark-dark.png" alt="FastConfig" width="420">
  </picture>
</a>

### One button. Your whole setup.

A small, free Windows config for tryhards: stretched res, crosshair, key overlays and PC boost. Made for Fortnite first, works with any game. **Activate** turns on everything you picked: stretched screen, brighter colours, Fortnite graphics, your crosshair, on-screen keys and a PC boost. **Back to normal** puts it all back.

[![Latest release](https://img.shields.io/github/v/release/Lxpuss/fastconfig?style=for-the-badge&color=BEF02E&labelColor=0a0a0c&label=release)](https://github.com/Lxpuss/fastconfig/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Lxpuss/fastconfig/total?style=for-the-badge&color=BEF02E&labelColor=0a0a0c)](https://github.com/Lxpuss/fastconfig/releases)
![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-BEF02E?style=for-the-badge&labelColor=0a0a0c)
![Price](https://img.shields.io/badge/price-free-BEF02E?style=for-the-badge&labelColor=0a0a0c)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-support-BEF02E?style=for-the-badge&logo=ko-fi&logoColor=white&labelColor=0a0a0c)](https://ko-fi.com/lupussse)

[**Website**](https://lxpuss.github.io/fastconfig/) &nbsp;·&nbsp;
[**Download**](https://github.com/Lxpuss/fastconfig/releases/latest) &nbsp;·&nbsp;
[**Devlog**](https://lxpuss.github.io/fastconfig/#devlog) &nbsp;·&nbsp;
[**Changelog**](CHANGELOG.md) &nbsp;·&nbsp;
[**Ko-fi**](https://ko-fi.com/lupussse)

<br>

<img src="assets/screens/home.jpg" alt="FastConfig home screen in Active mode: stretched 1440 by 1080, vivid colours, the list of what Activate turns on" width="860">

</div>

> **Beta 0.9.1.** It works and a few friends use it daily, but expect rough edges. If you hit one, [tell me](https://github.com/Lxpuss/fastconfig/issues/new/choose).

## Why it exists

I got tired of redoing the same settings before every match: change the resolution, fix the colours, start the crosshair, close the stuff running in the background, and undo all of it afterwards. FastConfig does that with one click, and it remembers what your PC looked like before so it can put it back.

## What you get

| | |
|---|---|
| **Stretched screen** | Pick any resolution (4:3, 5:4, 16:10 or your own) and refresh rate. Stretch to fill or keep the black bars. Live preview before you commit. |
| **Colours** | Punchier colours while you play, only while the mode is on. |
| **Crosshair** | 12 ready shapes plus an editor for size, thickness, gap, colour and outline. Drawn over the game. |
| **Key overlays** | Keyboard (WASD or ZQSD), mouse and controller, with press effects. Handy for clips and streams. |
| **PC boost** | Power plan, mouse acceleration, Game Mode, background recording, Windows Update and search indexing. Tick what you want. |
| **Hands-off mode** | Activate when the game starts, Back to normal when it closes. Named presets and an F8 quick menu. |
| **Fortnite extras** | Graphics written to Fortnite's settings file (with a backup and a Repair button), an account switcher, and controller stick and drift tests. |

<table>
  <tr>
    <td width="50%"><img src="assets/screens/screen.jpg" alt="Presets page: 4:3 format, 1440 by 1080, stretch to fill, live preview"><br><sub><b>Stretched screen</b> with a live preview</sub></td>
    <td width="50%"><img src="assets/screens/crosshair.jpg" alt="Crosshair page: ready shapes and the style editor"><br><sub><b>Crosshair</b> studio</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/screens/overlays.jpg" alt="Input overlays page: keyboard, WASD, mouse and controller with press effects"><br><sub><b>Key overlays</b> for keyboard, mouse and controller</sub></td>
    <td width="50%"><img src="assets/screens/boost.jpg" alt="PC boost page: options to tick, Recommended, Undo all"><br><sub><b>PC boost</b>, every value saved first</sub></td>
  </tr>
  <tr>
    <td width="50%" colspan="2" align="center"><img src="assets/screens/game.jpg" alt="Game page: preset, launch, activate when the game starts" width="60%"><br><sub><b>Game page</b>: launch Fortnite, Activate on start, Back to normal on close</sub></td>
  </tr>
</table>

Stretched screen, colours, crosshair, key overlays, controller tools and PC boost work with any game. Sixteen games are listed at first launch and you can add any other by its `.exe`.

## Install

1. Go to the [latest release](https://github.com/Lxpuss/fastconfig/releases/latest).
2. **Installer (recommended):** download `FastConfig-Setup-<version>.exe` and run it. It installs for your user only, no admin rights needed.
3. **Portable ZIP:** download `FastConfig-<version>-portable.zip`, right-click it, *Properties*, tick **Unblock**, then extract it to a folder you can write to (not Program Files) and run `FastConfig.exe`. Nothing gets installed.

Needs Windows 10 or 11. Nothing is changed on your PC until you press Activate.

### About the Windows or Chrome warning

FastConfig is **not code-signed**. A signing certificate costs real money every year and the app earns nothing, so Windows SmartScreen, Chrome and some antivirus tools flag it like any small program they have not seen much. It's a common false alarm, but being careful is fair.

- **Chrome blocks the download:** open the three dots in the downloads list and pick *Keep*.
- **SmartScreen says "Windows protected your PC":** click *More info*, then *Run anyway*.
- **Your antivirus quarantines it:** restore the file and add an exception for the FastConfig folder.
- **Want to check the file?** Each release lists a SHA256 hash. Compare it with `Get-FileHash <file>` in PowerShell. If you're still unsure, use the portable ZIP, which installs nothing.

The source code is not published yet, so you can't read it here. See [License and usage](#license-and-usage).

## How updates work

- FastConfig checks for a new version when it starts (and then about once a day).
- If there is one, you see **Update available** on the Home page and in *Settings > Updates*. One click does the rest.
- The app downloads the portable ZIP, **checks its SHA256** against the one published in `latest.json`, and only then copies it over the app folder and restarts. If any step fails, your current version stays as it is.
- Your settings and presets live in `%APPDATA%\TryhardSwitch` and are never touched by an update.
- If a version turns out to have a problem, I can flag it. Flags come in three sizes, and the reason is always shown to you:

| Flag | Meaning | What the app does |
|---|---|---|
| **minor** | Not worth worrying about | A calm line with the reason and an Update button |
| **major** | Can hurt your PC, at least for a while | A clear notice with the reason at every launch, until you update |
| **extreme** | Serious problem | Updates itself once at launch, after showing the reason for a few seconds. If anything fails, nothing changes and the notice stays |

The list of flagged versions is in [CHANGELOG.md](CHANGELOG.md#known-problem-versions).

## What it changes, and how it comes back

- **Screen resolution and colours**, through standard Windows display calls. *Back to normal* restores what the screen had before.
- **Fortnite's `GameUserSettings.ini`** (graphics, resolution, motion blur). The first time it changes, a copy is kept next to it (`GameUserSettings.ini.fastconfig-backup`). *Repair > Restore original file* on the Game page puts it back. Fortnite is only closed or restarted when a setting really changes, and never without asking.
- **PC boost**, only the options you switch on, only while Active. Every value is saved before it changes and restored afterwards, also after a crash.
- **Account switcher:** the launcher's saved login is copied and kept encrypted for your Windows user only. No password is read or typed.

If something ever looks wrong (black screen, odd resolution), run **FastConfig - Emergency reset** from the app folder or the Start menu. It puts the screen, colours and Fortnite settings back without opening the app.

### Is it safe to use in a game?

FastConfig **injects nothing into the game and never reads its memory.** The crosshair, key overlays and other extras are separate transparent windows shown over the game (use borderless or windowed fullscreen). It changes Windows settings and a settings file, that's all.

I can't promise what each publisher's anti-cheat thinks of overlays, and those rules change. **Use overlays at your own risk.** The app shows a notice per game, and only games I have really checked are marked *Checked*.

## FAQ

The full FAQ is on the [website](https://lxpuss.github.io/fastconfig/#faq). The short version:

- **Is it free?** Yes. No ads, no account.
- **Black bars on my stretched screen?** That depends on the full-screen scaling option in your graphics driver (NVIDIA Control Panel, AMD Software, Intel Graphics Command Center). The resolution is still set, and the app tells you.
- **How do I remove it and my data?** *Settings > More options > Remove my data and quit*, then delete the folder or uninstall it from Windows' Installed apps.
- **Other platforms?** Windows only for now.

## Support the project

FastConfig is free and made by one person. If it saves you time, you can leave a tip on **[Ko-fi](https://ko-fi.com/lupussse)**. It's optional and nothing is locked behind it. Telling a friend or sharing a clip helps just as much.

## Report a bug

1. In FastConfig, open *Settings > Help > Export diagnostics*. It writes a text file on your Desktop.
2. Read it first. The log can contain file paths.
3. [Open an issue](https://github.com/Lxpuss/fastconfig/issues/new/choose) and attach the file.

Ideas are welcome too, through the same link. For security problems, see [SECURITY.md](SECURITY.md).

## License and usage

**Free to use. The source code is not published yet.** You may download, install and use FastConfig for free, for yourself. Please don't re-upload or resell it. This repository only holds the website, docs, logos and releases. No open-source license applies to it.

<div align="center">
<sub>Made by <a href="https://github.com/Lxpuss">Lxpuss</a>. FastConfig is not affiliated with or endorsed by Epic Games. Fortnite is a trademark of Epic Games.</sub>
</div>
