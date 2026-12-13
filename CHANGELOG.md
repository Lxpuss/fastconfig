# Changelog

All notable changes to FastConfig. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). FastConfig is still in beta, so versions are `0.x`.

## [0.9.4] - 2026-12-13

### Changed
- Fortnite and Epic Games features are now a plugin, added from the Library. Existing Fortnite users get it automatically. The plugin lives in [fastconfig-plugins](https://github.com/Lxpuss/fastconfig-plugins).
- Simpler navigation: a fixed sidebar, one Fortnite page, one Screen and colours page, one PC boost page. A shorter first setup.
- Rendering mode (Performance or DirectX) is chosen on Home and stays.

### Fixed
- The stretched screen, vibrance and Fortnite graphics settings no longer switch off on their own.
- Overlays come back above the taskbar and Start menu.
- A "What's new" window after an update.
- Missing French texts.

## [0.9.3] - 2026-12-12

New modules in this version are beta: most of them have not been tried in a real game yet.

### Added
- Clips (keep the last seconds), Screen recording and Screenshot, each on its own shortcut, with an "As on screen (stretched)" option.
- In-game stats (CPU, GPU, RAM, ping; FPS needs administrator rights) and per-app volume.
- Session recap: a card with your play time when the game closes.
- A choice between automatic updates and never connecting to the internet.
- A warning at launch to read your game's rules.

### Changed
- The Library is sorted into five groups. "Input overlays" is now "On-screen keys", "Hotkey" is now "Shortcut".

## [0.9.2.1] - 2026-12-12

### Changed
- Fewer, fuller modules: Fortnite graphics is one module with its whole list, PC boost is three. Every module page has its own settings.
- Updates install on their own (can be switched off in Settings). The app checks at every launch and remembers an update it found.

### Fixed
- Sliders and clicks answer much faster.
- No more old Windows title bar drawn over the maximised window.
- Fortnite in exclusive fullscreen no longer makes the screen flip between two sizes; FastConfig says which setting to change.
- Overlays stay on screen after a resolution change, and Reset position works.
- The window keeps its place when the screen is stretched.

## [0.9.2] - 2026-12-12

### Added
- **Small modules.** Fortnite graphics, colours, PC boost, overlays, decor and the account switcher are split into separate modules, each with its own switch, page and explanation.
- A Library with search, groups and a Recommended starting set.
- Epic accounts can be renamed. Quick account switch and Launcher restart are their own settings.

### Changed
- Windowed games follow the stretched screen without a restart. Fullscreen games say clearly when they need one.
- The app gives its memory back when hidden or idle, and starts and opens the Library faster.
- Old presets are upgraded automatically, nothing is lost.

## [0.9.1] - 2026-12-09

### Added
- **Automatic updates.** The app checks at launch and updates in one click. Every file is checked before it is installed.
- Versions with a known problem are flagged with the reason (minor, major or extreme). Extreme ones update themselves.
- The window can be resized, maximized and set to full screen.
- A *Stretched screen* switch in the quick menu.
- Each preset can pick its screen. More detailed Fortnite graphics.

### Changed
- Simpler first launch, simpler settings, and an easier theme creator.

### Fixed
- The stretched screen is put back if a game resets it.
- Colour picker freeze, and animations that drifted when the PC was busy.

## [0.9.0] - 2026-12-08

First beta. It already included most of what the app does today.

### Added
- One **Activate** button and one **Back to normal**. Activate turns on everything you picked, Back to normal puts back what was there before.
- Stretched screen with your own resolution and refresh rate, brighter colours, and Fortnite graphics written for you (quality, resolution, motion blur). A copy of the original file is kept and can be restored.
- PC boost: power plan, mouse acceleration, Game Mode, background recording, Windows Update and indexing paused while you play. Every value is saved first and restored after, even after a crash.
- Crosshair studio: ready shapes, a layer editor, colours, size and outline, a live preview, sharing and importing.
- Input overlays for keyboard, mouse and controller, plus decor (pictures, GIFs, text) and a now playing card, all as transparent windows over the game. Nothing is injected into the game.
- Quick menu on a hotkey (F8), a Library of modules and tools, a module store, and a Game page to start Fortnite after Activate and to Activate on launch and go Back on close.
- Controller tools: live sticks, a 10 second drift test, dead zone advice, plus a sensitivity helper and key presets.
- Presets you can name, save and switch, per-game profiles, backup and import of everything, and an account switcher that keeps your logins encrypted for your Windows user only.
- Themes (dark, light, gradients, your own colours), start with Windows, an emergency reset shortcut, diagnostics you can export, and a *Remove my data* button.
- A portable ZIP and an installer.

### Known issues
- In some cases Chrome flagged the unsigned installer. The ZIP was not affected.
- No automatic updates yet (added in 0.9.1).

## Known problem versions

Flagged versions. The app reads this list from `latest.json` and tells you if the version you run is on it. Severity is `minor`, `major` or `extreme`, and the reason is always shown.

| Version | Severity | Reason | Fixed in |
|---|---|---|---|
| 0.9.0 | minor | No automatic updates | 0.9.1 |

[0.9.1]: https://github.com/Lxpuss/fastconfig/releases/tag/v0.9.1
[0.9.0]: https://github.com/Lxpuss/fastconfig/releases/tag/v0.9.0
