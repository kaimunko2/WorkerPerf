# Erzeugt die Demo-Seite des Vergleichs aus einer simulierten Stunde: pwsh -File tests/New-GroupDemo.ps1 [-OutFile pages/gemeinsam.html]
# Drei erfundene Server mit bearbeiteten Kopien der Simulation, damit gemeinsame und verschiedene Vorfaelle entstehen: SIM-VDA01
# unveraendert; SIM-VDA02 mit zwei Aufzeichnungen und ohne Abstuerze; SIM-VDA03 10 Minuten versetzt und mit schnellen Freigaben.
param([string]$OutFile = (Join-Path $PSScriptRoot '../pages/gemeinsam.html'))
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$work = Join-Path ([IO.Path]::GetTempPath()) ('wp-demo-' + [guid]::NewGuid().ToString('N')); $shown = 'D:\\WorkerPerf\\Montag'   # wie im JSON der Seite
try {
    $sim = Invoke-SimCapture (Join-Path $work 'sim'); $dir = Join-Path $work 'demo'; $at = [DateTimeOffset]'2026-12-21T09:00:00+01:00'
    [void](Copy-SimServer $sim $dir 'SIM-VDA01' $at '+01:00')
    foreach ($run in @((Copy-SimServer $sim $dir 'SIM-VDA02' $at '+01:00' -Minutes 42), (Copy-SimServer $sim $dir 'SIM-VDA02' $at.AddMinutes(44) '+01:00' -Minutes 30))) {
        $f = Join-Path $run 'events.csv'; $rows = [IO.File]::ReadAllLines($f); [IO.File]::WriteAllLines($f, [string[]]@($rows | Where-Object { $_ -notmatch ',(crash|hang|service),' }))
    }
    $run = Copy-SimServer $sim $dir 'SIM-VDA03' $at.AddMinutes(-10) '+01:00'
    $f = Join-Path $run 'shares.csv'; $rows = Import-Csv $f; foreach ($r in $rows) { foreach ($c in 'ReadLatMs', 'WriteLatMs') { if ($r.$c -and [double]::Parse($r.$c, [cultureinfo]::InvariantCulture) -gt 6) { $r.$c = '4.2' } } }
    $rows | Export-Csv $f -NoTypeInformation -UseQuotes AsNeeded
    $page = Join-Path $work 'page.html'
    [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $page)
    # die Befehle der Seite nennen einen erfundenen Ordner statt des Arbeitsordners
    $html = [IO.File]::ReadAllText($page).Replace($dir + '/', $shown + '\\').Replace($dir, $shown)
    if ($html.Contains($work)) { throw 'Die Seite nennt noch den Arbeitsordner.' }
    [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile), $html)
} finally { if (Test-Path $work) { Remove-Item $work -Recurse -Force } }
