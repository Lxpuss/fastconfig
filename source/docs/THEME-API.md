# Theme API (live colours, no restart)

All functions live in `src\app\Theme.ps1` (dot-sourced by `src\app\MainWindow.ps1`: nothing to add to load lists).
Colours are '#RRGGBB'. Everything applies at once, in the same window. There is no restart any more.

## Set-AppTheme
    Set-AppTheme -Accent '#RRGGBB' [-Accent2 '#..'] [-Accent3 '#..'] [-Background '#..'] [-Text '#..'] [-Theme dark|light] [-Areas '..'] [-Animate] [-Save]

- `-Accent` : '#RRGGBB' or a built-in name ('Lime'). `-Accent2/-Accent3` : gradient stops, '' = solid.
- `-Background` / `-Text` : '' = the theme's own. `-Theme` : optional; without it, dark / light follows the background.
- `-Areas` : the colour areas below, '' = none (a call without it removes them).
- `-Animate` : cross-fade from the old look (none in Performance mode, hidden window or test runs).
- `-Save` : stores it in settings. WITHOUT `-Save` it is a preview only (nothing written).
- Unreadable colours are corrected; `$script:ThemeAdjusted` says whether something was changed.

## Colour areas
One text, parts separated by ';' (canonical form: `ConvertTo-ThemeAreaText`, `src\core\Storage.ps1`; stored in
`settings.themeAreas` and in each saved theme's `areas`):

    accent=@90;bg=#101010,#303060@45;side=#202020@0;panel=#222222,#333344,#445566@135;title=#FFE08A,#FF7AB0@0

| Part | What it paints | Colours | Readability rule |
|---|---|---|---|
| accent | direction of the accent gradient (colours are `-Accent..-Accent3`) | direction only | dark text on the accent: stops are lightened |
| bg | window background; `-Background` is the first stop | 2 or 3 | text colour picked for the stops, stops toned to 4.5:1 |
| side | side bar and top bar | 1 to 3 | the side bar picks its own ink, 4.5:1 |
| panel | buttons, selectors, boxes | 1 to 3 | toned to 4.5:1 against the text |
| title | page titles and the preset name on Home | 1 to 3 | toned to 3:1 against the background |

Directions: 0 across, 90 down, 45 diagonal, 135 rising.

One colour only (no gradient): body and secondary text, accent-coloured text, lines and borders, native text boxes,
drop-down lists, list row highlights (they show the panel's middle colour). Dialogs and other windows stay solid;
gradients are painted in the main window only (`Areas`, `src\ui\ThemeLive.cs`).

## Restore-AppTheme [-Animate]
Back to the saved colours (cancel a preview: Skip, Cancel, closing the tutorial).

## Get-ThemePalettes
The 2 built-ins (Lime, Cherry blossom) first, then the user's saved themes. Each item is a hashtable:
`@{ Name; A; B; C; Bg; Text; Theme; X; BuiltIn }` (X = the areas text; A may be 'Lime', '' = default / solid).
Someone whose saved look was a removed built-in finds it once under their own themes (`Save-RetiredTheme`).

## Use-ThemePalette $palette [-Animate] [-Save]
Applies one item of Get-ThemePalettes (or any hashtable with A, B, C, Bg, Text, X).

## Get-CurrentTheme
`@{ A; B; C; Bg; Text; Theme; X }` as shown now (the preview if there is one).

## Test-SameTheme $a $b
True when two such hashtables are the same colours.

## Set-ThemeTile $paletteTile $palette
Paints a `PaletteTile` with a palette.

## Add-ThemeEditor $parent x y width 'settings' | 'first'
The area editor (Settings > Advanced > Fine-tune colours and the first run). 'settings' saves every change; 'first' only shows it and
calls `Set-FirstRunOwnTheme` (`src\app\Onboarding.ps1`). `Get-LookArea` / `Set-LookArea` read and replace one area of a look.

## Add-ThemeCreator $parent x y width
The simple "Create a theme" panel of Settings > Look and themes (name, Dark / Light, Main colour, Background, optional second
colour, live preview). It is the editor in mode `'create'`: every change is a preview on the whole window (nothing saved,
`Set-AppTheme` without `-Save`); it uses the editor's colour picker, so the window follows a colour only once it has stood still
for 350 ms. `Sync-ThemeCreator`, `Select-ThemeCreatorColour`, `Set-ThemeCreatorBlend`, `Set-ThemeCreatorStyle` drive it;
the page keeps the look with `Save-UserTheme` (`Invoke-SettingsCreatorSave`) or drops it with `Restore-AppTheme`
(`Close-SettingsCreator`). The full six-area editor (`Add-ThemeEditor`) stays under Settings > Advanced > Fine-tune colours.
The theme file format (`Save-UserTheme`, `settings.userThemes`) is unchanged.
## Save-UserTheme -Name 'My theme'
Saves the colours shown now (preview included) under that name; the same name is overwritten.
Returns `@{ Ok; Name; Message }` (Ok = $false: empty or built-in name, or 24 themes already).

## Remove-UserTheme -Name 'My theme'
`$true` when removed. Built-in palettes cannot be removed.

Note for FirstRun.ps1: `Save-FirstRunColour` / `Test-FirstRunRestart` keep working (Set-AppAccent now applies the whole
saved look live, so no restart is ever asked), but new code should call the functions above.
