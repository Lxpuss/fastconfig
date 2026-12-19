# FastConfig, source

This folder is the source of the app released as 0.9.4. The website and the downloads are described in the README one level up.

FastConfig is written in PowerShell 5.1 with Windows Forms, plus some C# that is compiled when the app starts. The exe is a small C# host that runs the script inside its own process. Nothing else is needed to build it: Windows PowerShell and the .NET Framework compiler (`csc.exe`) that ship with Windows.

## Layout

| Folder | What is in it |
|---|---|
| `src\core` | Logic without any window: presets, storage, the settings file, activation, restore |
| `src\native` | C# for the screen (resolution, gamma, vibrance), hotkeys, capture, audio |
| `src\ui` | The controls drawn by hand and the on-screen windows (crosshair, overlays, decor) |
| `src\app` | The window, its pages and their actions |
| `src\host` | The exe that hosts the script |
| `plugins\fortnite` | The Fortnite plugin. The same files are in [fastconfig-plugins](https://github.com/Lxpuss/fastconfig-plugins), which hosts the release zip the app downloads |
| `lang\fr` | French texts. English is the default and lives in the code |
| `tools` | Build scripts |
| `tests` | The test suites |
| `docs` | Notes on the update file and on themes |

## Build

```powershell
powershell -ExecutionPolicy Bypass -File tools\Build-Exe.ps1
powershell -ExecutionPolicy Bypass -File tools\Build-Installer.ps1
```

The first one builds a folder you can run (`dist\FastConfig`), the second the installer and the portable zip. The plugin zip is built by `tools\Build-Plugin.ps1`. The build puts the SHA-256 of that zip into the app, and the app refuses any other file, so a change to a plugin needs a new build.

## Run from the source

```powershell
powershell -ExecutionPolicy Bypass -STA -File TryhardSwitch.ps1
```

Nothing is changed on your PC until you press Activate. To keep your own settings out of a test, set `TRYHARD_DATA` to an empty folder first.

## Tests

`tests\Run-Headless.ps1` runs the suites that open no window. `tests\Run-Tests.ps1` runs all of them, some in an off-screen window. They use a fake display and a fake Fortnite settings file, and never touch the real ones. Two suites, `ClipTests.ps1` and `StatsVolumeTests.ps1`, play sounds: run them on purpose, not by accident.

## Rules

Read the license in the root of the repository before using the code. In short: read it and build it for yourself, but do not redistribute or sell it. The Inter font in `assets\fonts` is under the SIL Open Font License (`Inter-LICENSE.txt`).
