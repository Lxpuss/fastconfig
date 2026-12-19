# Publishing an update

FastConfig reads `latest.json` from `https://github.com/Lxpuss/fastconfig/releases/latest/download/latest.json` (`$script:UpdateManifestUrl`, `src\core\Paths.ps1`). It checks at every launch (in the background, after the window is shown) and keeps a found update (`settings.updateManifest`), so the Home banner is back at every start, even offline, until the app has caught up. Silent on any failure.

**Install updates automatically** (Settings > Updates, on by default): a newer version installs by itself after a short "Updating..." notice. Not while a configuration is Active or a game is running, not from a source tree (a `tests` folder), and never twice for the same version (`settings.updateAutoTried`): after a failed install the banner stays. Off = banner only (a flagged `extreme` version still installs itself).

1. Raise `Version` in `src\core\Paths.ps1`, then build: `tools\Build-Exe.ps1` (portable zip `dist\FastConfig-<version>.zip`) and `tools\Build-Installer.ps1` (installer).
2. Make the manifest (computes the SHA256): `tools\Make-UpdateManifest.ps1 -Zip dist\FastConfig-0.9.2.zip -ZipUrl https://github.com/Lxpuss/fastconfig/releases/download/v0.9.2/FastConfig-0.9.2.zip -Notes "What changed"`. It writes `dist\latest.json`.
3. On GitHub create a normal release (not a pre-release; `latest` ignores pre-releases), tag `v0.9.2`. Upload three assets: the portable zip, the installer, and `latest.json` (the asset must be named exactly `latest.json`).
4. With automatic updates off (or blocked), players see "Update 0.9.2 available" on Home and in Settings > Updates. The button, like the automatic install, downloads the zip, checks the SHA256, extracts it aside, then restarts FastConfig after copying it over the app folder. `%APPDATA%\TryhardSwitch` is never touched; a failed step leaves the current app as it is.

`latest.json` fields: `version`, `zip` (https, the portable zip), `sha256` (64 hex), `notes` (optional, one short line). To test with another file set `updateUrl` in the settings to a `file:///` or https address.

## Small updates and the whole ladder
Optional top-level `importance`: `small` | `normal` (default; unknown = normal). `small` = a minor bug-fix update: a short "Small update available: x.y.z" on Home and in Settings > Updates (installed by itself too when automatic updates are on). Make it with `Make-UpdateManifest.ps1 -Importance small`. It describes the new release only (not kept by `-KeepFrom`). A flagged installed version always overrides it.

| Grade | Where the player sees it | Action |
|---|---|---|
| small update | Home banner + Settings | automatic, or click Update |
| normal update | Home banner + Settings | automatic, or click Update |
| flagged `minor` | calm notice with the reason, Home + Settings | click Update |
| flagged `major` | clear notice, every launch, two buttons | click Update |
| flagged `extreme` | message, then updates itself | none |

## Problem versions (optional `flagged` and `releases`)

```json
{
  "version": "0.10.0", "zip": "https://.../FastConfig-0.10.0.zip", "sha256": "...", "notes": "...",
  "flagged":  [ { "version": "0.9.0", "reason": "No automatic updates", "severity": "minor", "fixedIn": "0.9.1" } ],
  "releases": [ { "version": "0.9.1", "zip": "https://...", "sha256": "...", "notes": "..." } ]
}
```
- `flagged[]`: `version`, `reason` (short, shown to the player, 200 characters max), `severity` = `minor` | `major` | `extreme` (old names still read: `bug` = major, `security` = extreme; anything else = major), `fixedIn` (optional version that fixes it).
- `releases[]`: installable versions (same fields as the top level; zip https, sha256 64 hex). The top-level version is the newest and is always installable, it need not be repeated. Lets the app offer the version just above a flagged one, not only the newest.
- Old files (four fields) keep working; a bad entry in either array is skipped, never the whole file. Versions compare numerically (0.9.0 < 0.9.1 < 0.10.0).
- What the app does when the INSTALLED version is flagged (an old, unflagged version is never treated differently: plain "Update x available", checked at every launch):
  - `minor` (not worth bothering about): a calm line with the reason on Home and in Settings > Updates, one `Update` button (to the newest).
  - `major` (can hurt the PC, at least for a while): a clear notice with the reason, shown at every launch (the check runs at every launch) until updated, with two buttons: `Update to <fixedIn, else the next release above>` and `Update to the latest (<newest>)`; one button `Update to <v>` when both are the same.
  - `extreme`: the app updates itself without a click, once per launch: it shows "Updating because this version has a serious problem: <reason>." for about 3 seconds when its window is visible, then uses the normal safe path (download, SHA256 check, copy over, restart). The target is the version just above (`fixedIn`, else the next higher unflagged release), never a newer one unless the fix is only in the newest. If the download, the hash or the copy fails, or a profile is Active, nothing is changed and the major notice stays. 
  - The reason is always shown.
- Make it with `tools\Make-UpdateManifest.ps1`: `-Flag '0.9.0=No automatic updates|minor|0.9.1'` (repeatable, `version=reason|severity|fixedIn`), `-FlaggedFile flagged.json`, `-ReleasesFile releases.json`, and `-KeepFrom <previous latest.json>` to carry the old flagged / releases forward (the previous version is added to `releases`). To flag a version later without a new build, re-run it for the current zip with `-KeepFrom` and the new `-Flag`, then replace the `latest.json` asset of the latest release.
- The website reads the same file (`.../releases/latest/download/latest.json`): `flagged[].version` / `reason` / `severity` / `fixedIn`.

## Who gets updated, and where
Installer and portable zip use the same updater: it copies the new files over the folder the app runs from (`$script:Root`). The installer puts the app in `%LOCALAPPDATA%\Programs\FastConfig` (per user, writable, no admin), a portable copy runs wherever it was extracted (it must be a writable folder, not Program Files). `latest.json` names the portable zip (its files are the same as the installer's, minus the uninstaller); the app never downloads the installer.

## Version numbers

- The 4th digit (0.9.1.1) is for releases that add NO option: fixes, site, reorganisation.
- Adding an option changes the digit before it (0.9.2, then 0.9.3...).
- The updater accepts up to four parts (`\d+(\.\d+){1,3}`).
