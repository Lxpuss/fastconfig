# Charge le code C# (ecran, raccourci, controles dessines a la main).
# Compile une seule fois dans un .dll mis en cache (nom = empreinte des sources) : les lancements suivants sont instantanes.
# Si le cache est inutilisable, on compile en memoire : plus lent, mais ca marche toujours.

function Import-Native {
    $files = @(
        'src\native\NetGate.cs', 'src\ui\I18n.cs', 'src\ui\Anim.cs', 'src\ui\Fx.cs', 'src\ui\IntroShapes.cs', 'src\ui\Intro.cs', 'src\ui\ThemeLive.cs', 'src\native\Display.cs', 'src\native\Vibrance.cs', 'src\native\Hotkey.cs', 'src\native\Keys.cs', 'src\ui\Controls.cs', 'src\ui\WindowChrome.cs', 'src\ui\Glass.cs', 'src\ui\ScreenShot.cs', 'src\ui\Extras.cs', 'src\ui\CrossStudio.cs', 'src\ui\CrossLive.cs', 'src\ui\ReticleCal.cs', 'src\ui\Segmented.cs', 'src\ui\QuickMenu.cs',
        'src\native\PerfSampler.cs', 'src\ui\Monitor.cs', 'src\native\FpsEtw.cs', 'src\ui\InputOverlay.cs', 'src\ui\OverlayEditor.cs', 'src\ui\ShareTools.cs', 'src\ui\PadArt.cs', 'src\ui\ColorFx.cs',
        'src\ui\CaptureGuard.cs', 'src\ui\RichList.cs', 'src\ui\SessionOverlay.cs', 'src\ui\PadCurve.cs', 'src\ui\PadDrift.cs', 'src\ui\DriftFix.cs', 'src\ui\OptimizeViews.cs', 'src\native\Boost.cs', 'src\ui\ModuleViews.cs', 'src\ui\DecorOverlay.cs', 'src\ui\HomeViews.cs', 'src\ui\NowPlayingOverlay.cs', 'src\ui\DiscordRpc.cs', 'src\ui\UiWatch.cs', 'src\ui\OverlayHost.cs', 'src\ui\Onboard.cs', 'src\native\Capture.cs', 'src\native\AudioSessions.cs', 'src\ui\RecapCard.cs'
    ) | ForEach-Object { Join-Path $script:Root $_ }
    # V2 drawing code (src\v2\ui, docs\V1-PLAN.md): compiled when the folder is there (dev, tests), absent from the public
    # build. Nothing in the V1 code needs these types.
    foreach ($v in 'src\v2\ui\MicOverlay.cs', 'src\v2\ui\NetDiagViews.cs') { $vp = Join-Path $script:Root $v; if (Test-Path -LiteralPath $vp) { $files += $vp } }
    $refs = 'System.Windows.Forms', 'System.Drawing'

    # A shipped build (bin\ next to the app, tools\Build-Exe.ps1) never changes its sources: the one DLL it carries is the one
    # (reading + hashing about 80 files cost 370 ms of every start, docs\PERF.md). Dev and tests have no bin\: hashed as before.
    $dll = ''
    $shipped = @(try { [IO.Directory]::GetFiles((Join-Path $script:Root 'bin'), 'Tryhard.*.dll') } catch { @() })
    if ($shipped.Count -eq 1) {
        $cand = Join-Path $script:App.BinDir ([IO.Path]::GetFileName($shipped[0]))
        if ([IO.File]::Exists($cand)) { $dll = $cand }
    }
    if (-not $dll) {
        $sha = [Security.Cryptography.SHA1]::Create()
        $all = ($files | ForEach-Object { [IO.File]::ReadAllText($_) }) -join "`n"
        $hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($all))[0..5] | ForEach-Object { $_.ToString('x2') })
        $dll = Join-Path $script:App.BinDir "Tryhard.$hash.dll"
    }

    try {
        if (-not (Test-Path -LiteralPath $dll)) {
            New-Item -ItemType Directory -Force -Path $script:App.BinDir | Out-Null
            Get-ChildItem -LiteralPath $script:App.BinDir -Filter 'Tryhard.*.dll' -ErrorAction SilentlyContinue | ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Force } catch { } }
            # Add-Type cannot write into a folder whose name holds [ ]: compiled in %TEMP%, then moved there
            $tmpDll = Join-Path ([IO.Path]::GetTempPath()) ("Tryhard.$hash.$PID.dll")
            Add-Type -LiteralPath $files -ReferencedAssemblies $refs -OutputAssembly $tmpDll -OutputType Library -ErrorAction Stop
            [IO.File]::Move($tmpDll, $dll)
            Write-Log INFO "Code natif compile : $dll"
        }
        Unblock-File -LiteralPath $dll -ErrorAction SilentlyContinue   # a DLL out of a downloaded zip is refused while marked
        [void][Reflection.Assembly]::LoadFrom($dll)   # same effect as Add-Type -LiteralPath, without the cmdlet (about 100 ms)
        return
    } catch {
        Write-Log WARN "Cache natif inutilisable ($($_.Exception.Message)), compilation en memoire"
    }
    if (-not ('Display' -as [type])) { Add-Type -LiteralPath $files -ReferencedAssemblies $refs -ErrorAction Stop }
}
