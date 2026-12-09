# Changelog

All notable changes to FastConfig. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). FastConfig is still in beta, so versions are `0.x`.

## [0.9.1] - 2026-12-09

Friends told me the app felt like too much, so this one is mostly about making it simpler.

### Added
- Pick which screen a preset applies to. Handy with more than one monitor.
- More detailed Fortnite graphics: a foliage row, and a *More options* fold for the rest. A small helper also sets the `-NOSPLASH` launch option.
- First-run risk notice. It says "use at your own risk", and only games I have really confirmed are marked *Checked*.
- Optional supporter code and a quiet support reminder. Nothing is locked behind it.
- Update check with one-click update. It switches on once the repository is live.

### Changed
- Settings is shorter. The rare options sit in a *More options* fold, and the theme editor starts in a simple mode.
- Faster activation and start-up.
- Animation timing follows real time, so animations no longer drift when the PC is busy.

### Fixed
- Colour picker freeze.

## [0.9.0] - 2026-12-08

First beta, sent to a few friends. Almost everything the app does was already in it.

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
- Chrome flagged the unsigned installer for some people. The ZIP worked.
- No automatic updates yet (added in 0.9.1).

## Known problem versions

Versions I have flagged. The app reads this list from `latest.json` and tells you if the version you run is on it. Severity is `minor`, `major` or `extreme`, and the reason is always shown.

| Version | Severity | Reason | Fixed in |
|---|---|---|---|
| 0.9.0 | minor | No automatic updates | 0.9.1 |

[0.9.1]: https://github.com/Lxpuss/fastconfig/releases/tag/v0.9.1
[0.9.0]: https://github.com/Lxpuss/fastconfig/releases/tag/v0.9.0
