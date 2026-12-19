# FastConfig

A free Windows app for PC gamers. One button, **Activate**, applies what you picked: a stretched resolution, screen colours, a few PC options, a crosshair and key overlays drawn over the game. **Back to normal** puts it all back as it was. It was built around Fortnite and the rest works with any game.

Website: <https://lxpuss.github.io/fastconfig/> · [Download](https://github.com/Lxpuss/fastconfig/releases/latest) · [Changelog](CHANGELOG.md)

![FastConfig home screen in Active mode: stretched 1440 by 1080, the list of what Activate turns on](assets/screens/home.jpg)

**Beta 0.9.4.** Still in development, and several modules have not been tried in a real game yet. Please [report problems](https://github.com/Lxpuss/fastconfig/issues/new/choose).

## What it does

- **Stretched screen:** pick a resolution (4:3, 5:4, 16:10 or your own) and a refresh rate, stretch to fill or keep the black bars, with a preview first.
- **Colours:** brightness, contrast, gamma and vibrance while the mode is on.
- **Crosshair:** 12 ready shapes and an editor, drawn over the game.
- **Key overlays:** keyboard (WASD or ZQSD), mouse and controller.
- **PC boost:** power plan, mouse acceleration, Game Mode, background recording, Windows Update and search indexing. You tick what you want. No FPS gain is promised.
- **Game page:** can Activate when the game starts and go back to normal when it closes. Presets, and an F8 quick menu.
- **Fortnite plugin:** graphics written to Fortnite's settings file, an Epic account switcher, key presets. It is added from the Library and lives in [fastconfig-plugins](https://github.com/Lxpuss/fastconfig-plugins).

Everything except the Fortnite plugin works with any game. 16 games are listed at first launch, and you can add another by its `.exe`. Every module is described on the [website](https://lxpuss.github.io/fastconfig/#modules).

## Install

Needs Windows 10 or 11. Nothing is changed on your PC until you press Activate, and the basics need no admin rights.

1. Open the [latest release](https://github.com/Lxpuss/fastconfig/releases/latest).
2. **Installer:** download `FastConfig-Setup-<version>.exe` and run it. It installs for your user only.
3. **Portable ZIP:** download `FastConfig-<version>-portable.zip`, right-click it, Properties, tick **Unblock**, extract it to a folder you can write to (not Program Files) and run `FastConfig.exe`. Nothing gets installed, and deleting the folder removes it.

### If Windows or Chrome warns you

FastConfig is not code-signed. Windows SmartScreen, Chrome and some antivirus tools warn about unsigned apps that few people have downloaded.

- **Chrome blocks the download:** in the downloads list, open the three dots and pick *Keep*.
- **SmartScreen, "Windows protected your PC":** click *More info*, then *Run anyway*.
- **Your antivirus quarantines it:** restore the file and add an exception for the FastConfig folder.

To check a file before you run it, each release lists a SHA-256 for every file. In PowerShell:

```powershell
Get-FileHash .\FastConfig-0.9.4-portable.zip
```

If the result differs from the one on the release page, do not run the file. The check shows that the file is the one that was released. What is inside it, you can read in [source](source). The portable ZIP is the safer first try, since it installs nothing.

## What it changes, and how it comes back

- **Screen resolution and colours**, through standard Windows calls. *Back to normal* restores the previous values.
- **Fortnite's `GameUserSettings.ini`** (graphics, resolution, motion blur), only with the plugin. A copy is kept next to it the first time (`GameUserSettings.ini.fastconfig-backup`). *Repair > Restore original file* on the Game page puts it back. Fortnite is only closed or restarted when a setting really changes, and never without asking.
- **PC boost:** only the options you switch on, only while Active. Every value is saved before it changes and restored afterwards, also after a crash. Pausing Windows Update and indexing, and changing the DNS, need admin rights, and only if you turn them on.
- **Account switcher:** the launcher's saved login is copied and kept encrypted for your Windows user only. No password is read or typed.

If the screen looks wrong (black screen, odd resolution), run **FastConfig - Emergency reset** from the app folder or the Start menu. It restores the screen, colours and Fortnite settings without opening the app.

Your settings live in `%APPDATA%\TryhardSwitch`. There is no account, and the app sends no telemetry. You choose at first launch whether the app may use the internet. If you say no, it never connects. If you say yes, it checks GitHub for a new version, and the optional lyrics (lrclib.net) and ping in In-game stats use the network only when you turn them on. The website, not the app, counts visits and download clicks anonymously with GoatCounter.

### In a game

The overlays are separate transparent windows drawn over the game (use borderless or windowed fullscreen). FastConfig injects nothing into a game and does not read its memory. Anti-cheat rules differ per publisher and change, so overlays are used at your own risk. The app shows a rules notice per game, and a game is marked *Checked* only once it has been verified.

## Updates

With internet allowed, the app checks for a new version at launch. If there is one, you see **Update available** on Home and in Settings > Updates. It downloads the portable ZIP, checks its SHA-256 against the one in `latest.json`, then replaces the app files and restarts. If a step fails, the current version stays. Your settings are not touched.

A version found to have a problem can be flagged in `latest.json` with a reason: *minor* (a quiet line with an Update button), *major* (a notice at every launch until you update) or *extreme* (the app updates itself once at launch after showing the reason). Flagged versions are listed in the [changelog](CHANGELOG.md#known-problem-versions).

## Known limits

- Beta. Clips, screen recording, screenshots, in-game stats, per-app volume and the session recap have not been tried in every game.
- Stretching depends on your graphics driver's scaling setting (NVIDIA, AMD, Intel). If it refuses, you get black bars and the app says so.
- Windows only.

## Remove it

Settings > More options > Remove my data and quit. It resets the screen, removes the startup entry and deletes your settings. Then delete the folder, or uninstall from Windows' Installed apps.

## Report a problem

1. In FastConfig, Settings > Help > Export diagnostics. It writes a text file on your Desktop.
2. Read it first: the log can contain file paths.
3. [Open an issue](https://github.com/Lxpuss/fastconfig/issues/new/choose) and attach the file.

Ideas can go through the same link. For security problems see [SECURITY.md](SECURITY.md).

## Support

FastConfig is free, with no ads. There is a [Ko-fi page](https://ko-fi.com/lupussse) if you want to help; no feature depends on it.

## License and usage

Free to use for yourself. The source is in [source](source) and you may read it and build it for your own use. Re-uploading, redistributing or reselling FastConfig is not permitted, and this is not an open-source license: see [LICENSE.md](LICENSE.md).

FastConfig is not affiliated with or endorsed by Epic Games. Fortnite is a trademark of Epic Games.
