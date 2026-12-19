## Install

Two downloads, same app:

- **FastConfig-Setup-x.y.z.exe**: installs for your Windows account only. No admin rights needed.
  Files go to `%LOCALAPPDATA%\Programs\FastConfig`. You get a Start Menu entry (plus an *Emergency reset* entry),
  an optional Desktop shortcut and an entry in *Settings > Apps > Installed apps*.
- **FastConfig-x.y.z-portable.zip**: extract the whole folder anywhere and run `FastConfig.exe`. Nothing is installed.

**Update:** run the newer setup. It installs into the same folder and keeps your presets and settings.
Close FastConfig first; setup asks you to if it is still running.

**Uninstall:** *Settings > Apps > Installed apps > FastConfig > Uninstall*.
The uninstaller puts the screen, colours and Fortnite resolution back to normal first (the same as *Emergency reset*),
then removes the program files, the shortcuts, the Installed apps entry and the "start with Windows" entry.
It asks whether to keep your settings and presets (`%APPDATA%\TryhardSwitch`), so a later reinstall picks them up.
Fortnite's own settings file is not touched (use *Restore original Fortnite file* in FastConfig before uninstalling if you want the original back).

## "Windows protected your PC" / unknown publisher

FastConfig is not code-signed. A signing certificate costs money every year, and this is a free hobby project.
Because of that, Windows SmartScreen shows **"Windows protected your PC"** and **Publisher: Unknown publisher** the first
time you run the setup, and some antivirus programs may be cautious with it too. This does not mean a virus was found;
it means Windows does not know who made the file yet.

To run it anyway: **More info > Run anyway**.

Only do that for a file you got from the official download page, and check it first:

## Check the download (SHA256)

Each download has a `.sha256` file next to it containing its fingerprint, for example:

```
3f2a...c91e *FastConfig-Setup-1.0.0.exe
```

Compute the fingerprint of the file you downloaded and compare. In PowerShell:

```powershell
Get-FileHash .\FastConfig-Setup-1.0.0.exe -Algorithm SHA256
```

or in a Command Prompt:

```
certutil -hashfile FastConfig-Setup-1.0.0.exe SHA256
```

The two values must be identical (upper/lower case does not matter). If they differ, delete the file and do not run it.
The hash proves the file is the one that was published; it does not replace the source code, which is included in full
(the app itself is plain PowerShell and C# source files you can read in the install folder).

## Advanced: command line

| Setup switch | Effect |
|---|---|
| `/silent` | no window; installs or updates with defaults |
| `/dir:<folder>` | install location (must be empty or an existing FastConfig install) |
| `/desktop` / `/nodesktop` | create / remove the Desktop shortcut |
| `/log:<file>` | write a log |

| Uninstaller switch (`uninstall.exe` in the install folder) | Effect |
|---|---|
| `/silent` | no window; keeps your settings unless `/removedata` |
| `/removedata` | also delete `%APPDATA%\TryhardSwitch` |
| `/log:<file>` | write a log |

Exit codes: 0 done, 2 cancelled, 5 FastConfig is running (close it and retry), 6 the chosen folder cannot be used, 1 other error.
