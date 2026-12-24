BeforeAll {
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    . (Join-Path $PSScriptRoot '../src/WorkerPerf.Common.ps1')
    $script:R = New-TestReports (Join-Path $TestDrive 'r')
    $script:D = Get-ReportData $R.Report
    $script:Exp = @(Get-Content (Join-Path $R.Run 'expected.json') -Raw | ConvertFrom-Json)
    function Find-Incident($Data, $E) {
        @($Data.incidents | Where-Object { $_.type -eq $E.Type -and [bool]$_.chronic -eq [bool]$E.Chronic -and $_.lead -eq $E.Lead -and
            [Math]::Abs($_.start - $E.StartMs) -le 20000 -and [Math]::Abs($_.end - $E.EndMs) -le 20000 })
    }
    function Get-Hit([string]$Key) { (Find-Incident $D ($Exp | Where-Object Key -eq $Key))[0] }
    $script:ReportScript = Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1'; $script:RoleFile = Join-Path (Split-Path $R.Report) 'roles.sim.json'
    # Groesse des Servers: Katalog, Rollen der Simulation, die Aufzeichnung der Ursachen und ihr Bericht
    . (Join-Path $PSScriptRoot '../src/WorkerPerf.EventConfig.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Events.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Load.ps1')
    . (Join-Path $PSScriptRoot '../src/WorkerPerf.Findings.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Sizing.ps1')
    $script:Th = Read-WorkerPerfThresholds (Join-Path $PSScriptRoot '../src/thresholds.json')
    $script:Sz = Read-WorkerPerfSizing (Join-Path $PSScriptRoot '../src/sizing.de.json') $Th
    $script:SimRoles = Read-WorkerPerfRoles $RoleFile
    $c = New-CausesReport (Join-Path $TestDrive 'c') $RoleFile; $script:Causes = $c.Run; $script:CausesReport = $c.Report
    function New-ReportOf([string]$Run) {
        $out = Join-Path $TestDrive ('of-' + [IO.Path]::GetRandomFileName() + '.html')
        [void](& $ReportScript -Path $Run -OutFile $out -RoleFile $RoleFile 6>$null); $out
    }
    function New-BadSizing {
        $p = Join-Path $TestDrive 'sizing-bad.json'
        $j = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../src/sizing.de.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json; $j.thresholds.coreBusyPct.value = 40
        [IO.File]::WriteAllText($p, ($j | ConvertTo-Json -Depth 12), (New-Object Text.UTF8Encoding $false)); $p
    }
}
Describe 'Durchlauf Simulation -> Bericht' {
    It 'findet genau die Vorfaelle des Drehbuchs' {
        # Aussage geaendert (Task 8): der Vergleich laeuft ueber die Zeilen der Messzeit, weil expected.json jetzt auch den
        # Rueckblick nennt; die Ereignisvorfaelle der Messzeit stehen seit Task 8 im Bericht
        $D.incidents.Count | Should -Be @($Exp | Where-Object { -not $_.Before }).Count; $D.noFinding | Should -BeFalse
        foreach ($e in @($Exp | Where-Object { -not $_.Before })) {
            $hit = Find-Incident $D $e
            $hit.Count | Should -Be 1 -Because $e.Key
            if ($e.MainApp) { $hit[0].main.app | Should -Be $e.MainApp -Because $e.Key; $hit[0].main.user | Should -Be $e.MainUser -Because $e.Key }
            @($hit[0].affected).Count | Should -Be $e.Affected -Because $e.Key
        }
    }
    It 'beschreibt den CPU-Engpass im Klartext' {
        (Get-Hit 'cpu').text | Should -Match '^\d\d:\d\d:\d\d–\d\d:\d\d:\d\d: CPU-Engpass \(.+ Spitze .+, Soll .+\)\. Betroffen: 6 Sitzungen\. Hauptverursacher: EXCEL\.EXE in der Sitzung von user003 mit \d+ % der CPU-Zeit \(sonst \d+(,\d)? %\)\.'
    }
    It 'nennt den Dauerzustand einer Sitzung nicht bei Vorfaellen ohne diese Sitzung' {   # Task 14b, Punkt 2
        $i = Get-Hit 'cpu'
        @($i.chronicContext).Count | Should -Be 0; $i.text | Should -Not -Match 'Dauerhaft erhöht'
    }
    It 'fuehrt Speicher und Datentraeger in einem Vorfall' { (Get-Hit 'memory').resources | Should -Be @('memory', 'disk') }
    It 'nennt beim Speicher-Engpass den Prozess, der mit dem Vorfall endet' {          # Abschlussrunde C1
        $i = Get-Hit 'memory'
        $i.main.app | Should -Be 'ms-teams.exe'; $i.main.user | Should -Be 'user007'; $i.main.sharePct | Should -BeGreaterThan 35; $i.main.growthMB | Should -BeGreaterThan 20000
        $top = $i.contributors.memory.procs[0]; $top.name | Should -Be 'ms-teams.exe'
        $p = $D.procs | Where-Object k -eq $top.k
        $p.last | Should -BeLessThan $i.end                                         # im letzten Schnappschuss des Fensters ist der Prozess schon beendet
        $i.text | Should -Match 'Hauptverursacher: ms-teams\.exe in der Sitzung von user007 mit \d+ % des Arbeitsspeichers aller Prozesse \(Working Set\)'
    }
    It 'nennt den Begleiter beim Datentraeger-Engpass' {
        $i = Get-Hit 'disk'; $i.companion.label | Should -Be 'Microsoft Defender'; $i.scanActive | Should -BeTrue
    }
    It 'erkennt die Verzoegerung ohne Engpass samt Gegenstelle' {
        $i = Get-Hit 'backend'
        $i.delayProcs[0].name | Should -Be 'nexus.exe'; $i.resources | Should -Be @('endpoint')
        ($i.endpoints | Where-Object name -eq 'Oracle-Listener').maxMs | Should -BeGreaterOrEqual 200
        $i.text | Should -Match 'Die Ursache liegt vermutlich außerhalb des Servers'
    }
    It 'fuehrt den Schreibcache in den Berichtsdaten, ohne die Soll-Ist-Zeilen zu aendern' {
        $D.cache.measured | Should -BeTrue; $D.cache.totalGB | Should -Be 60; $D.cache.overflowGrew | Should -BeTrue; $D.cache.fileStartGB | Should -Be 2
        $D.cache.grewGB | Should -BeGreaterThan 2; $D.cache.freePctEnd | Should -BeLessThan 66.7
        @($D.host.cacheFree).Count | Should -Be @($D.tickT).Count; @($D.host.cacheFile).Count | Should -Be @($D.tickT).Count; $D.host.cacheFree[0] | Should -Be 40
        @($D.quality.sources | Where-Object { $_.id -eq 'mcs.cache' }).Count | Should -Be 1
        $D.cache.complete | Should -BeTrue; $D.cache.fileCurrent | Should -BeTrue; $D.cache.lastT | Should -Be $D.tickT[-1]                     # Befund I2
    }
    It 'bewertet alle zwoelf Messwerte gegen das Soll' {
        $D.sollIst.Count | Should -Be 12; @($D.sollIst | Where-Object measured).Count | Should -Be 12
        ($D.sollIst | Where-Object id -eq 'cpu.host').max | Should -BeGreaterOrEqual 90
    }
    It 'weist Messqualitaet und Collector-Anteil aus' {
        $D.quality.loadGuard.limitPct | Should -Be 2; $D.quality.loadGuard.throttledMin | Should -Be 0; $D.quality.loadGuard.firstMs | Should -BeNullOrEmpty
        $D.quality.skippedTicks | Should -Be 0; $D.quality.burstSnapshots | Should -BeGreaterThan 50
        $D.quality.collectorCpuPct | Should -BeGreaterThan 0; @($D.procs | Where-Object isCollector).Count | Should -Be 1
    }
    It 'benennt jede Datenquelle' {                                                   # Task 14b, Punkt 8
        @($D.quality.sources).Count | Should -BeGreaterThan 12
        @($D.quality.sources | Where-Object { $_.label -eq $_.id } | ForEach-Object { $_.id }) | Should -BeNullOrEmpty
    }
    It 'liefert Verlaeufe in voller Aufloesung' {
        $D.tickT.Count | Should -Be 1800; $D.host.cpu.Count | Should -Be 1800; $D.sessions[0].cpu.Count | Should -Be $D.snapT.Count
        $D.mainApp.label | Should -Be 'Nexus KIS'; $D.meta.usersPerCore | Should -Be 3.125
        ($D.volumes | Where-Object kind -eq 'profile').Count | Should -Be 25
    }
    It 'rechnet unter deutscher Kultur richtig' {                               # Review Focus 2
        $cpu = $D.sollIst | Where-Object id -eq 'cpu.host'
        $cpu.avg | Should -BeGreaterThan 30; $cpu.avg | Should -BeLessThan 50
        ($D.sessions | Measure-Object cpuShare -Sum).Sum | Should -BeGreaterThan 99
    }
    It 'bleibt unter 8 MB' { (Get-Item $R.Report).Length | Should -BeLessThan 8MB }
    It 'leitet die Bewertung der Messwerte aus den Befunden ab' {                    # Abschlussrunde I4
        ($D.sollIst | Where-Object id -eq 'cpu.host').status | Should -Be 2           # der CPU-Engpass ist ein kritischer Befund
        ($D.sollIst | Where-Object id -eq 'ica.rtt').status | Should -Be 1            # die Netzstrecke von user020 ist dauerhaft auffaellig
        ($D.sollIst | Where-Object id -eq 'cpu.steal').status | Should -Be 0; ($D.sollIst | Where-Object id -eq 'cpu.steal').exceeded | Should -BeFalse
        $D.unmeasured.input | Should -BeFalse; @($D.unmeasured.worker).Count | Should -Be 0
    }
    It 'nennt beim Dauerzustand der Netzstrecke nur Belege der eigenen Sitzung' {     # Abschlussrunde I2
        $i = Get-Hit 'homeoffice'; $own = @($i.signals | ForEach-Object { $_.s } | Sort-Object -Unique)
        $own.Count | Should -Be 1
        @($i.delayProcs | Where-Object { $_.s -ne $own[0] }).Count | Should -Be 0; @($i.endpoints).Count | Should -Be 0
        @($i.events).Count | Should -Be 0; $i.scanActive | Should -BeFalse; @($i.ica | Where-Object { $_.s -ne $own[0] }).Count | Should -Be 0
        $i.cause | Should -BeNullOrEmpty; $i.main | Should -BeNullOrEmpty
    }
    It 'gibt die Aussage zum Verursacher an die Seite weiter' {                       # Abschlussrunde I1 und I2
        $disk = Get-Hit 'disk'
        $disk.cause.kind | Should -Be 'main'; $disk.cause.measure | Should -Be 'io'; $disk.cause.scan | Should -BeTrue; $disk.cause.minSharePct | Should -Be 10
        $disk.text | Should -Match 'Hauptverursacher: robocopy\.exe in der Sitzung von user011 mit \d+ % der I/O-Menge \(sonst \d+(,\d)? %\)\. Begleiter: Microsoft Defender mit \d+ % der I/O-Menge; größter I/O-Erzeuger im Fenster: robocopy\.exe \(user011\)\. Scan-Ausschlüsse prüfen\.$'
        $profile = Get-Hit 'profile'
        $profile.contributors.profile.scope | Should -Be 'session'; $profile.text | Should -Match 'OUTLOOK\.EXE in der Sitzung von user009 mit \d+ % der I/O-Menge dieser Sitzung'
        (Get-Hit 'backend').cause | Should -BeNullOrEmpty
    }
}
Describe 'Mittelwerte der simulierten Stunde' {                                       # P3-R77
    BeforeAll {
        # Jeder Schnappschuss steht fuer die Sekunden seit dem vorigen, der erste fuer ein regulaeres Intervall (die Regel
        # steht in src/WorkerPerf.Load.ps1). Waehrend eines Vorfalls folgen die Schnappschuesse dichter aufeinander.
        $script:SnapW = New-Object double[] $D.snapT.Count; $SnapW[0] = [double]$D.meta.snapSec
        for ($i = 1; $i -lt $SnapW.Length; $i++) { $SnapW[$i] = ($D.snapT[$i] - $D.snapT[$i - 1]) / 1000.0 }
        function Get-SeriesMean($Series, [int]$Offset, [bool]$OverTime) {
            # mean of the values of a snapshot series (null = no value): over time or over the snapshots
            $sum = 0.0; $cov = 0.0
            for ($i = 0; $i -lt $Series.Count; $i++) {
                if ($null -eq $Series[$i]) { continue }
                $w = 1.0; if ($OverTime) { $w = $SnapW[$Offset + $i] }
                $sum += [double]$Series[$i] * $w; $cov += $w
            }
            if ($cov -le 0) { return $null }
            $sum / $cov
        }
    }
    It 'nennt fuer jede Sitzung, Anwendung und jeden Prozess das Mittel ueber die Zeit ihrer Verlaeufe' {
        $off = New-Object System.Collections.Generic.List[string]; $n = 0
        foreach ($kind in 'sessions', 'apps', 'procs') {
            foreach ($x in @($D.$kind)) {
                if ($null -eq $x.cpu -or $null -eq $x.ws) { continue }
                $o = 0; if ($kind -eq 'procs') { $o = [int]$x.o }
                $cpu = Get-SeriesMean $x.cpu $o $true; $ws = Get-SeriesMean $x.ws $o $true; $n++
                # Verlaeufe und Mittel sind gerundet (CPU auf 0,01 %, Working Set auf 1 MB)
                if ([Math]::Abs($cpu - $x.cpuAvg) -gt 0.011 -or [Math]::Abs($ws - $x.wsAvg) -gt 1.01) { $off.Add("$kind $($x.name)$($x.user): CPU $($x.cpuAvg) statt $cpu, RAM $($x.wsAvg) statt $ws") }
            }
        }
        $n | Should -BeGreaterThan 250
        $off | Should -BeNullOrEmpty
    }
    It 'neigt die Mittel nicht mehr zu den Vorfaellen' {
        # user003 traegt den CPU-Engpass: in den dichten Schnappschuessen des Vorfalls liegt seine Last hoch
        $u = $D.sessions | Where-Object user -eq 'user003'
        (Get-SeriesMean $u.cpu 0 $false) - $u.cpuAvg | Should -BeGreaterThan 1
        # CPU-Zeit durch die Kapazitaet der Zeit, die die Schnappschuesse der Sitzung abdecken
        $covered = 0.0; for ($i = 0; $i -lt $u.cpu.Count; $i++) { if ($null -ne $u.cpu[$i]) { $covered += $SnapW[$i] } }
        [Math]::Abs(100 * $u.cpuSec / ($D.meta.cores * $covered) - $u.cpuAvg) | Should -BeLessThan 0.02
        # ms-teams.exe von user007 waechst im Speicher-Engpass: das Mittel der Schnappschuesse laege weit ueber dem Mittel ueber die Zeit
        $t = $D.procs | Where-Object { $_.name -eq 'ms-teams.exe' } | Sort-Object wsMax -Descending | Select-Object -First 1
        (Get-SeriesMean $t.ws ([int]$t.o) $false) - $t.wsAvg | Should -BeGreaterThan 1000
        # "RAM Ø je Instanz" ist der Quotient der beiden Mittel ueber die Zeit
        $a = $D.apps | Where-Object name -eq 'EXCEL.EXE'
        [Math]::Abs($a.wsAvg / $a.instAvg - $a.wsPerInst) | Should -BeLessThan (0.06 * $a.wsPerInst)
    }
}
Describe 'Fokus, kein Befund, Zeitausschnitt' {
    It 'hebt Vorfaelle des gemeldeten Benutzers und der gemeldeten Uhrzeit hervor' {
        $f = Get-ReportData $R.Focus
        $f.meta.focus.found | Should -BeTrue
        $cpu = $f.incidents | Where-Object lead -eq 'cpu'
        $cpu.focus | Should -BeTrue; $cpu.nearReported | Should -BeTrue
        @($f.incidents | Where-Object focus).Count | Should -Be 1
    }
    It 'meldet einen unbekannten Benutzer, ohne abzubrechen' {
        $out = Join-Path $TestDrive 'u.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -FocusUser 'niemand' 6>$null)
        (Get-ReportData $out).meta.focus.found | Should -BeFalse
    }
    It 'sagt ausdruecklich, wenn nichts gefunden wurde' {
        $n = Get-ReportData $R.None; $n.noFinding | Should -BeTrue; $n.incidents.Count | Should -Be 0; $n.sollIst.Count | Should -Be 12
        @($n.sollIst | Where-Object { $_.exceeded -or $_.status -ne 0 }).Count | Should -Be 0
    }
    It 'nennt einzelne Ueberschreitungen ohne Befund, statt sie zu verneinen' {       # Abschlussrunde I4
        $n = Get-ReportData $R.Spike; $n.noFinding | Should -BeTrue; $n.incidents.Count | Should -Be 0
        $cpu = $n.sollIst | Where-Object id -eq 'cpu.host'
        $cpu.max | Should -Be 96.5; $cpu.pctCrit | Should -BeGreaterThan 0; $cpu.status | Should -Be 0; $cpu.exceeded | Should -BeTrue
        @($n.sollIst | Where-Object exceeded).id | Should -Be @('cpu.host')
        @($n.sollIst | Where-Object { -not $_.measured }).id | Should -Be @('ica.rtt', 'ica.latency')
    }
    It 'sagt bei einem Engpass ohne Prozessdaten und ohne gemessene Eingabeverzoegerung, was fehlt' {   # Abschlussrunde I1, I2 und I3
        $n = Get-ReportData $R.NoData
        $i = @($n.incidents | Where-Object { $_.type -eq 'engpass' -and $_.lead -eq 'cpu' }); $i.Count | Should -Be 1
        $i[0].cause.kind | Should -Be 'nodata'; $i[0].main | Should -BeNullOrEmpty; $n.unmeasured.input | Should -BeTrue
        $i[0].text | Should -Match 'CPU-Engpass \(.+\)\. Eingabeverzögerung nicht gemessen; betroffene Sitzungen sind nicht bestimmbar\. Kein Hauptverursacher ermittelt: im Fenster liegen keine Prozessdaten vor\.$'
    }
    It 'stellt die Verzoegerung nicht als Tatsache hin, wenn die Eingabeverzoegerung nicht gemessen wurde' {   # fix round 4, B2 (ruling P3-R65)
        $n = Get-ReportData $R.NoData
        $n.unmeasured.input | Should -BeTrue
        $fact = 'Eingaben, Fensterwechsel und Bildaufbau reagierten für die betroffenen Benutzer spürbar verzögert.'
        $likely = 'Eingaben, Fensterwechsel und Bildaufbau können für die Benutzer verzögert reagiert haben; die Eingabeverzögerung wurde nicht gemessen.'
        $i = @($n.incidents | Where-Object { $_.type -eq 'engpass' -and $_.lead -eq 'cpu' })[0]
        $i.guide.conditions | Should -Contain 'unmeasured.input.session'; $i.guide.userView | Should -Be 'Betroffene Sitzungen nicht bestimmbar.'
        $i.guide.impact | Should -BeExactly $likely
        # the copy text follows, with and without names
        foreach ($t in $i.copy.named, $i.copy.anonymous) {
            $flat = $t -replace '\r?\n\s*', ' '
            $flat | Should -Match ([regex]::Escape($likely)); $flat | Should -Not -Match 'reagierten für die betroffenen Benutzer'
        }
        # the incident of the network path: nothing points to affected sessions that cannot be named
        $u = @($n.incidents | Where-Object { $_.type -eq 'umfeld' })[0]
        $u.guide.situation | Should -Be 'fallback'; $u.guide.impact | Should -BeExactly 'Ob Benutzer die Auffälligkeit gespürt haben, ist nicht bestimmbar: Die Eingabeverzögerung wurde nicht gemessen.'
        # no incident of this report states a delay as a fact in its impact
        foreach ($x in @($n.incidents)) { $x.guide.impact | Should -Not -Match '\b(reagierten|dauerten|ließen|wirkten dabei)\b' -Because "Vorfall $($x.id)" }
        # with the input delay measured, the sentence stays as it was
        $D.unmeasured.input | Should -BeFalse
        $cpu = Get-Hit 'cpu'; $cpu.guide.conditions | Should -Not -Contain 'unmeasured.input.session'; $cpu.guide.impact | Should -BeExactly $fact
        ($cpu.copy.named -replace '\r?\n\s*', ' ') | Should -Match ([regex]::Escape($fact))
    }
    It 'schliesst einen Engpass in einer nicht gemessenen Ressource des Servers nicht aus' {   # Abschlussrunde I3
        $disk = $Exp | Where-Object Key -eq 'disk'; $out = Join-Path $TestDrive 'novol.html'
        $bare = Copy-SimRun $R.Run (Join-Path $TestDrive 'novol') @('volumes.csv')
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $bare -OutFile $out -From (Get-ServerTime $R.Run ($disk.StartMs - 60000)) -To (Get-ServerTime $R.Run ($disk.EndMs + 60000)) 6>$null)
        $n = Get-ReportData $out
        $n.unmeasured.worker | Should -Be @('Datenträger-Antwortzeit'); ($n.sollIst | Where-Object id -eq 'disk.latency').measured | Should -BeFalse
        $i = @($n.incidents | Where-Object type -eq 'ohne-engpass'); $i.Count | Should -Be 1
        $i[0].text | Should -Match 'Kein Engpass in den gemessenen Ressourcen des Servers\. Nicht gemessen: Datenträger-Antwortzeit; ein Engpass dort ist nicht ausgeschlossen\.'
        $i[0].text | Should -Not -Match 'außerhalb des Servers'
    }
    It 'wertet einen Zeitausschnitt aus' {
        $out = Join-Path $TestDrive 'cut.html'; $from = [DateTimeOffset]::FromUnixTimeMilliseconds($R.StartMs + 240000).LocalDateTime
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -From $from -To $from.AddMinutes(4) 6>$null)
        $c = Get-ReportData $out
        $c.incidents.Count | Should -Be 2; @($c.incidents | Where-Object chronic).Count | Should -Be 0     # vier Minuten sind kein Dauerzustand
        ($c.incidents | Where-Object type -eq 'engpass').lead | Should -Be 'cpu'
    }
    It 'nennt beim Speicher-Engpass denselben Hauptverursacher mit demselben Anteil, auch wenn der Ausschnitt kurz vor oder nach einem Stuetzpunkt beginnt' {   # Abschlussrunde I5
        $mem = $Exp | Where-Object Key -eq 'memory'; $full = Get-Hit 'memory'
        # der Stuetzpunkt im Speicher-Fenster (15 s nach dessen Beginn); Uhrzeiten als Ortszeit des Servers
        $key = @(Import-Csv (Join-Path $R.Run 'snapshots.csv') | Where-Object Kind -eq 'K' | ForEach-Object { [DateTimeOffset]::Parse($_.Timestamp, [cultureinfo]::InvariantCulture) } |
            Where-Object { $_.ToUnixTimeMilliseconds() -gt $mem.StartMs -and $_.ToUnixTimeMilliseconds() -lt $mem.EndMs })[0]
        $key | Should -Not -BeNullOrEmpty
        foreach ($shift in -5, 5) {
            $out = Join-Path $TestDrive "mem$shift.html"
            [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -From $key.AddSeconds($shift).DateTime -To $key.AddMinutes(8).DateTime 6>$null)
            $c = Get-ReportData $out
            $i = @($c.incidents | Where-Object lead -eq 'memory'); $i.Count | Should -Be 1 -Because "Schnitt $shift s"
            $i[0].main.app | Should -Be $full.main.app -Because "Schnitt $shift s"; $i[0].main.user | Should -Be $full.main.user
            [Math]::Abs($i[0].main.sharePct - $full.main.sharePct) | Should -BeLessOrEqual 0.2 -Because "Schnitt $shift s"
            $fullTop = @($full.contributors.memory.sessions | ForEach-Object { '{0}:{1:0}' -f $_.user, $_.sharePct })
            @($i[0].contributors.memory.sessions | ForEach-Object { '{0}:{1:0}' -f $_.user, $_.sharePct }) | Should -Be $fullTop -Because "Schnitt $shift s"
            # jeder Prozess, der am ersten Schnappschuss des Ausschnitts lebt, hat dort einen Speicherwert
            @($c.procs | Where-Object { $_.o -eq 0 -and $null -eq $_.ws[0] }).Count | Should -Be 0 -Because "Schnitt $shift s"
        }
    }
    It 'ersetzt einen vorhandenen Bericht ohne Reste' {                          # Task 14a: delete and move, no *.tmp
        $dir = Join-Path $TestDrive 'over'; [void](New-Item -ItemType Directory $dir)
        $out = Join-Path $dir 'report.html'; Copy-Item $R.Report $out
        $from = [DateTimeOffset]::FromUnixTimeMilliseconds($R.StartMs + 240000).LocalDateTime
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -From $from -To $from.AddMinutes(4) 6>$null)
        (Get-ReportData $out).tickT.Count | Should -BeLessThan $D.tickT.Count
        @(Get-ChildItem -LiteralPath $dir -Filter '*.tmp').Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $dir).Count | Should -Be 1
    }
    It 'nennt den fehlerhaften Schwellwert' {
        $bad = Join-Path $TestDrive 'bad.json'; [IO.File]::WriteAllText($bad, '{"thresholds":[{"id":"cpu.host"}]}')
        { & (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile (Join-Path $TestDrive 'x.html') -ThresholdFile $bad 6>$null } | Should -Throw '*cpu.host*'
    }
}
Describe 'Kleine Aufzeichnung: Maskierung, Fokus, Uhrzeit, Fehlermeldungen' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'LoadHelpers.ps1')
        $script:Report = Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1'
        $script:Base = [DateTimeOffset]'2026-01-15T08:00:00+02:00'                  # Server-Versatz 120 Minuten
        $script:Nasty = '</script> <b>&amp; "q" back\slash ' + [char]1 + " tab`t " + [char]::ConvertFromUtf32(0x1F600) + ' ' + [char]0x2028 + ' Ende'
        $csv = Format-WorkerPerfCsvText $Nasty
        $sess = 0..3 | ForEach-Object { "$_,2,user1,DOM,Active,ICA-1,CL1,,0" }
        $script:Small = Write-TestRun 'small' @{
            'ticks.csv' = @(0..7 | ForEach-Object { New-TickLine $_ }); 'snapshots.csv' = @(0..3 | ForEach-Object { New-SnapLine $_ $(if ($_ -eq 0) { 'K' } else { 'R' }) })
            'sessions.csv' = $sess; 'procinfo.csv' = @("0,100,1,EXCEL.EXE,2,,C:\x.exe,,$csv"); 'processes.csv' = @('0,0,100,1024,1024,0,0,0,10,2')
            'events.csv' = @("$(Get-Ts 5),Test,1,info,$csv")
        }
        function Invoke-Small([string]$Name, [hashtable]$Extra = @{}) {
            $out = Join-Path $TestDrive "$Name.html"
            [void](& $Report -Path $Small -OutFile $out @Extra 6>$null); $out
        }
        $script:SmallHtml = Invoke-Small 'small'
    }
    It 'maskiert Sonderzeichen im Datenblock' {
        $text = [IO.File]::ReadAllText($SmallHtml); $open = '<script id="wp-data" type="application/json">'
        $a = $text.IndexOf($open) + $open.Length; $block = $text.Substring($a, $text.IndexOf('</script>', $a) - $a)
        $block.IndexOfAny([char[]]@('<', '>', '&', [char]0x2028)) | Should -Be -1
        ([regex]::Matches($text, '</script>')).Count | Should -Be 2
        $d = Get-ReportData $SmallHtml
        $d.procs[0].cmd | Should -BeExactly $Nasty; $d.events[0].text | Should -BeExactly $Nasty
    }
    It 'findet den Fokus-Benutzer als Domaene\Benutzer ohne Ruecksicht auf Schreibweise' {
        (Get-ReportData (Invoke-Small 'dom' @{ FocusUser = 'dom\USER1' })).meta.focus.found | Should -BeTrue
    }
    It 'rechnet die gemeldete Uhrzeit mit dem Versatz des Servers um' {
        $expected = ([DateTimeOffset]'2026-01-15T08:00:10+02:00').ToUnixTimeMilliseconds()
        foreach ($kind in 'Unspecified', 'Utc') {
            $t = [datetime]::SpecifyKind([datetime]'2026-01-15 08:00:10', $kind)
            (Get-ReportData (Invoke-Small "rt$kind" @{ ReportedTime = $t })).meta.focus.reportedMs | Should -Be $expected -Because $kind
        }
    }
    It 'liest -From und -To als Ortszeit des Servers' {                               # Abschlussrunde Minor 3: der Server liegt zwei Stunden vor UTC
        $d = Get-ReportData (Invoke-Small 'cutsrv' @{ From = [datetime]'2026-01-15 08:00:09'; To = [datetime]'2026-01-15 08:00:13' })
        $d.tickT.Count | Should -Be 2
        $d.meta.start | Should -Be ([DateTimeOffset]'2026-01-15T08:00:10+02:00').ToUnixTimeMilliseconds()
        { Invoke-Small 'cutout' @{ From = [datetime]'2026-01-15 10:00:09' } } | Should -Throw '*liegt ausserhalb der Aufzeichnung (15.01.2026 08:00:02 bis 15.01.2026 08:00:16, Ortszeit des Servers)*'
    }
    It 'nennt die Mittelwerte von Sitzungen, Anwendungen, Paaren und Prozessen als Mittel ueber die Zeit' {     # P3-R77
        # 4 Kerne; Schnappschuesse bei 4, 6, 10 und 16 s: sie stehen fuer 4 s (der erste: ein regulaeres Intervall), 2 s, 4 s
        # und 6 s. K0 EXCEL (PID 100) lebt durchgehend, K1 EXCEL (PID 200) ab dem dritten Schnappschuss, K2 notepad ruht.
        $run = Write-TestRun 'means' @{
            'ticks.csv' = @(0..7 | ForEach-Object { New-TickLine $_ })
            'snapshots.csv' = @("0,1,$(Get-Ts 4),4,K,1,1,3,3,20", "1,2,$(Get-Ts 6),2,R,1,1,3,3,20", "2,4,$(Get-Ts 10),4,R,1,1,3,3,20", "3,7,$(Get-Ts 16),6,R,1,1,3,3,20")
            'sessions.csv' = @(0..3 | ForEach-Object { "$_,2,user1,DOM,Active,ICA-1,CL1,,0" })
            'procinfo.csv' = @('0,100,1,EXCEL.EXE,2,,C:\x\EXCEL.EXE,,', '1,200,1,EXCEL.EXE,2,,C:\x\EXCEL.EXE,,', '2,300,1,notepad.exe,2,,C:\x\notepad.exe,,')
            'processes.csv' = @('0,0,160,102400,102400,0,0,0,10,2', '0,2,0,10240,10240,0,0,0,10,2', '1,0,800,204800,204800,0,0,0,10,2',
                                '2,1,320,51200,51200,0,0,0,10,2', '3,0,480,122880,122880,0,0,0,10,2')
            'citrix.csv' = @('1,Citrix_Euem_RoundTrip,2,,RoundtripTime,20', '2,Citrix_Euem_RoundTrip,2,,RoundtripTime,100', '4,Citrix_Euem_RoundTrip,2,,RoundtripTime,40', '7,Citrix_Euem_RoundTrip,2,,RoundtripTime,40')
        }
        $out = Join-Path $TestDrive 'means.html'; [void](& $Report -Path $run -OutFile $out 6>$null); $j = Get-ReportData $out
        # Sitzung: CPU 1 %, 10 %, 2 %, 2 % der Kapazitaet des Schnappschusses -> (1*4 + 10*2 + 2*4 + 2*6) / 16 = 2,75 (= 1760 ms CPU-Zeit
        # durch 4 Kerne mal 16 s); ueber die Schnappschuesse waeren es 3,75
        $s = $j.sessions | Where-Object user -eq 'user1'
        $s.cpuAvg | Should -Be 2.75; $s.cpuSec | Should -Be 1.8
        # Working Set 110, 210, 260, 180 MB -> (440 + 420 + 1040 + 1080) / 16 = 186,25 (Schnappschuesse: 190); Private Bytes ebenso
        $s.wsAvg | Should -Be 186; $s.privAvg | Should -Be 186; $s.wsMax | Should -Be 260
        # Prozesse 2, 2, 3, 3 -> (8 + 4 + 12 + 18) / 16 = 2,625 (Schnappschuesse: 2,5)
        $s.procsAvg | Should -Be 2.6; $s.procsMax | Should -Be 3
        # ICA RTT 20, 100, 40, 40 ms -> (80 + 200 + 160 + 240) / 16 = 42,5 (Schnappschuesse: 50)
        $s.rttAvg | Should -Be 42.5; $s.rttMax | Should -Be 100
        $j.citrix[0].avg | Should -Be 42.5; $j.citrix[0].max | Should -Be 100; $j.citrix[0].n | Should -Be 4       # derselbe Messwert in der Tabelle der Citrix-Messwerte
        # Anwendung EXCEL.EXE: CPU wie die Sitzung; Working Set 100, 200, 250, 170 MB -> 2820 / 16 = 176,25 (Schnappschuesse: 180);
        # Instanzen 1, 1, 2, 2 -> 26 / 16 = 1,625 (Schnappschuesse: 1,5); je Instanz 176,25 / 1,625 = 108,5 (Schnappschuesse: 120)
        $a = $j.apps | Where-Object name -eq 'EXCEL.EXE'
        $a.cpuAvg | Should -Be 2.75; $a.wsAvg | Should -Be 176; $a.instAvg | Should -Be 1.6; $a.instMax | Should -Be 2; $a.wsPerInst | Should -Be 108
        # das Paar Sitzung x EXCEL.EXE: wie die Anwendung (Schnappschuesse: 180); notepad ruht mit 10 MB
        ($j.pairs | Where-Object a -eq $a.i).wsAvg | Should -Be 176
        ($j.pairs | Where-Object a -eq ($j.apps | Where-Object name -eq 'notepad.exe').i).wsAvg | Should -Be 10
        # Prozess K0: CPU 1 %, 10 %, 0 %, 2 % -> 36 / 16 = 2,25; Working Set 100, 200, 200, 120 MB -> 2320 / 16 = 145 (Schnappschuesse: 155)
        $p = $j.procs | Where-Object pid -eq 100
        $p.cpuAvg | Should -Be 2.25; $p.wsAvg | Should -Be 145
        # Prozess K1 lebt 10 s: CPU 2 %, 0 % -> 8 / 10 = 0,8; Working Set 50 MB
        $p = $j.procs | Where-Object pid -eq 200
        $p.cpuAvg | Should -Be 0.8; $p.wsAvg | Should -Be 50
    }
    It 'nennt einen fehlenden Aufzeichnungsordner' {
        { & $Report -Path (Join-Path $TestDrive 'fehlt') -OutFile (Join-Path $TestDrive 'y.html') 6>$null } | Should -Throw '*Aufzeichnungsordner*'
    }
    It 'nennt einen fehlenden Ausgabeordner' {
        { & $Report -Path $Small -OutFile (Join-Path $TestDrive 'fehlt/z.html') 6>$null } | Should -Throw '*Ausgabeordner*'
    }
}
Describe 'Ereignisvorfaelle im Bericht' {
    It 'bildet die Ereignisvorfaelle und Muster des Drehbuchs' {
        foreach ($e in @($Exp | Where-Object { $_.Type -eq 'ereignis' })) {
            $pool = if ($e.Before) { $D.before.incidents } else { $D.incidents }
            $hit = @($pool | Where-Object { $_.type -eq 'ereignis' -and $_.event.kind -eq $e.Kind -and [Math]::Abs($_.start - $e.StartMs) -le 20000 })
            $hit.Count | Should -Be 1 -Because $e.Key
            @($hit[0].event.patterns | ForEach-Object { $_.id }) | Should -Be @($e.Patterns) -Because $e.Key
        }
    }
    It 'nennt Anwendung, Modul, Benutzer und die Aussagen der Muster' {
        $i = $D.incidents | Where-Object { $_.event -and $_.event.app -eq 'OUTLOOK.EXE' }
        $i.event.count | Should -Be 3; $i.event.users | Should -Be @('user010', 'user011', 'user012'); $i.event.sameModule | Should -BeTrue
        $i.text | Should -Match 'Absturz von OUTLOOK\.EXE \(3-mal\)\..*olmapi32\.dll, immer dasselbe.*3 Benutzer betroffen: spricht für Installation oder Update\.'
        $m = $D.incidents | Where-Object { $_.event -and $_.event.app -eq 'chrome.exe' }
        $mem = $D.incidents | Where-Object lead -eq 'memory'
        $m.event.overlap | Should -Be @($mem.id); $mem.eventIncidents | Should -Be @($m.id); $m.text | Should -Match 'Wahrscheinlich Folge des Speichermangels\.'
        ($D.incidents | Where-Object { $_.event -and $_.event.kind -eq 'profileerror' }).text | Should -Match 'Kein Muster erkannt\.$'
    }
    It 'liefert Rueckblick, Druckzustand und Sitzungsereignisse' {
        # C1: the crash of the lookback without session and account is an incident of its own, worded as unknown session
        $ns = @($D.before.incidents | Where-Object { $_.event.app -eq 'simscan.exe' })
        $ns.Count | Should -Be 1; $ns[0].severity | Should -Be 1; $ns[0].event.sessionUnknown | Should -BeTrue
        $ns[0].text | Should -Match 'Absturz von simscan\.exe \(einmal\)\. Sitzung nicht ermittelt\. .*Kein Muster erkannt\.$'
        $D.before.days | Should -Be 7; $D.before.eventCount | Should -Be 6; ($D.before.perDay | Measure-Object count -Sum).Sum | Should -Be 6   # C1: ein Absturz ohne Sitzung dazu
        ($D.print.drivers | Where-Object involved).name | Should -Be 'HP Universal Printing PCL 6 (Sim)'
        ($D.print.queues | Where-Object name -eq 'PRN-EG-01').maxJobs | Should -Be 3; ($D.print.queues | Where-Object name -eq 'PRN-EG-01').jobErrors | Should -Be 1
        @($D.print.processes).name | Should -Contain 'spoolsv.exe'
        $s = $D.sessions | Where-Object user -eq 'user014'; @($s.events | ForEach-Object { $D.events[$_].kind }) | Should -Be @('logoff', 'logon')
        ($D.events | Where-Object app -eq 'chrome.exe').user | Should -Be 'user008'
    }
    It 'laesst die acht Leistungsvorfaelle mit und ohne die neuen Ereignisse gleich' {
        $dir = Copy-SimRun $R.Run (Join-Path $TestDrive 'onlysec') @('events_before.csv')
        $f = Join-Path $dir 'events.csv'; $lines = [IO.File]::ReadAllLines($f)
        [IO.File]::WriteAllLines($f, @($lines[0]) + @($lines | Select-Object -Skip 1 | Where-Object { (Split-WorkerPerfCsvLine $_)[5] -eq 'security' }))
        $out = Join-Path $TestDrive 'onlysec.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') 6>$null)
        # erweitert (Gefuehrter Bericht, Task 7): Rang, Anleitung und Kopiertext haengen von allen Vorfaellen der Messung ab
        $strip = { param($i) $c = $i.PSObject.Copy(); foreach ($f in 'eventIncidents', 'events', 'guide', 'rank', 'copy') { $c.PSObject.Properties.Remove($f) }; $c | ConvertTo-Json -Depth 8 }
        $a = @($D.incidents | Where-Object type -ne 'ereignis'); $b = @((Get-ReportData $out).incidents)
        $b.Count | Should -Be 9; $b[8].event.kind | Should -Be 'cache'; for ($k = 0; $k -lt 8; $k++) { & $strip $a[$k] | Should -Be (& $strip $b[$k]) }  # Aussage geaendert (Schreibcache 2b)
    }
    It 'wertet eine Aufzeichnung im Format 2 weiter aus' {
        $dir = Copy-SimRun $R.Run (Join-Path $TestDrive 'v2') @('events_before.csv', 'printdrivers.csv', 'printqueues.csv')
        $meta = Join-Path $dir 'meta.json'; [IO.File]::WriteAllText($meta, ([IO.File]::ReadAllText($meta) -replace '"SchemaVersion":\s*3', '"SchemaVersion": 2' -replace '(?s)"Skip":\s*\[\s*\],\s*', ''))
        $f = Join-Path $dir 'events.csv'
        $rows = @([IO.File]::ReadAllLines($f) | Select-Object -Skip 1 | ForEach-Object { $x = Split-WorkerPerfCsvLine $_; if ($x[5] -eq 'security') { '{0},{1},{2},{3},{4}' -f $x[0], $x[2], $x[3], $x[6], $x[19] } })
        [IO.File]::WriteAllLines($f, @('Timestamp,Source,EventId,Kind,Text') + $rows)
        $out = Join-Path $TestDrive 'v2.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out 6>$null)
        # Aussage geaendert (Schreibcache 2b): die Kopie behaelt die Spalten des Schreibcaches, also auch den Vorfall des Cache-Laufwerks
        $d2 = Get-ReportData $out; @($d2.incidents | Where-Object { $_.type -eq 'ereignis' -and $_.event.kind -ne 'cache' }).Count | Should -Be 0; @($d2.incidents).Count | Should -Be 9
        @($d2.before.incidents).Count | Should -Be 0; @($d2.print.drivers).Count | Should -Be 0
        # Messkategorien: eine Aufzeichnung im Format 2 kennt -Skip nicht; alles gilt als gemessen
        @($d2.skipped).Count | Should -Be 0; @($d2.PSObject.Properties.Name) | Should -Contain 'skipped'; (Get-Content $meta -Raw) | Should -Not -Match '"Skip"'
    }
}
Describe 'Ereignisdaten im Einzelnen' {
    It 'gibt jedes Ereignis mit seinem eigenen Zeitversatz aus und laesst leere Textfelder weg' {
        # Aussage geaendert (Task 8, Runde 1): ein leeres Feld fehlt im Datensatz (die Anmeldung hat keine Anwendung)
        @($D.events[0].PSObject.Properties.Name) | Should -Be @('t', 'offsetMin', 'log', 'source', 'id', 'level', 'group', 'kind', 's', 'user', 'text')
        $sp = $D.events | Where-Object { $_.PSObject.Properties['app'] -and $_.app -eq 'spoolsv.exe' }
        @($sp.PSObject.Properties.Name) | Should -Be @('t', 'offsetMin', 'log', 'source', 'id', 'level', 'group', 'kind', 'app', 'module', 'code', 's', 'text')
        $v2 = $D.events | Where-Object kind -eq 'scan-start'
        @($v2.PSObject.Properties.Name) | Should -Be @('t', 'offsetMin', 'log', 'source', 'id', 'level', 'group', 'kind', 's', 'text')
        @($D.events).Count | Should -Be 13; @($D.events | Where-Object { $_.offsetMin -ne $D.meta.offsetMin }).Count | Should -Be 0
        $c = $D.events | Where-Object app -eq 'chrome.exe'
        $c.module | Should -Be 'chrome.dll'; $c.code | Should -Be '0xc0000017'; $c.s | Should -BeGreaterOrEqual 0; $D.sessions[$c.s].user | Should -Be 'user008'
        ($D.events | Where-Object app -eq 'spoolsv.exe').s | Should -Be -1
    }
    It 'nennt in Leistungsvorfaellen keine Anwendungs-, Dienst- und Sitzungsereignisse' {
        $groups = @($D.incidents | Where-Object type -ne 'ereignis' | ForEach-Object { $_.events } | ForEach-Object { $_.group })
        $groups | Should -Not -Contain 'app'; $groups | Should -Not -Contain 'session'; $groups | Should -Not -Contain 'service'
        # der Absturz von chrome.exe im Fenster des Speicher-Engpasses ist ein eigener Vorfall mit gegenseitigem Verweis
        @((Get-Hit 'memory').events).Count | Should -Be 0; @((Get-Hit 'memory').eventIncidents).Count | Should -Be 1
    }
    It 'gibt Ereignisvorfaellen alle Schluessel eines Leistungsvorfalls und den Leistungsvorfaellen den Schluessel event' {
        $perf = @($D.incidents | Where-Object type -ne 'ereignis')[0]; $ev = @($D.incidents | Where-Object type -eq 'ereignis')[0]
        foreach ($k in $perf.PSObject.Properties.Name) { $ev.PSObject.Properties.Name | Should -Contain $k }
        $perf.event | Should -BeNullOrEmpty; @($perf.eventIncidents).Count | Should -BeGreaterOrEqual 0
        $ev.chronic | Should -BeFalse; $ev.lead | Should -BeNullOrEmpty; @($ev.resources).Count | Should -Be 0; $ev.security.totalPct | Should -BeNullOrEmpty
        @($D.incidents.id) | Should -Be @(1..13); @($D.before.incidents.id) | Should -Be @(14..17)   # C1: der Absturz ohne Sitzung im Rueckblick  # Aussage geaendert (Schreibcache 2b)
        @($D.incidents | Where-Object type -ne 'ereignis').Count | Should -Be 8; @($D.incidents)[8].type | Should -Be 'ereignis'
    }
    It 'meldet das knappe Cache-Laufwerk als letzten Vorfall der Messung (Schreibcache 2b)' {
        @($D.incidents | Where-Object type -eq 'ereignis').Count | Should -Be 5
        $c = @($D.incidents)[12]; $c.type | Should -Be 'ereignis'; $c.event.kind | Should -Be 'cache'; $c.id | Should -Be 13; $c.severity | Should -Be 2
        @($D.incidents | Where-Object { $_.event -and $_.event.kind -eq 'cache' }).Count | Should -Be 1
        $e = $Exp | Where-Object Key -eq 'cache'; $c.start | Should -Be $e.StartMs; $c.end | Should -Be $e.EndMs
        $c.event.cache.stage | Should -Be 'crit'; $c.event.cache.critReason | Should -Be 'pct'; $c.event.cache.freeEndGB | Should -Be 3.3; $c.event.cache.totalGB | Should -Be 60
        $c.event.cache.freePctEnd | Should -Be 5.5; $c.event.cache.dropGB | Should -Be 35.5; $c.event.cache.forecastAt | Should -Be $c.end; $c.event.cache.dropMin | Should -Be 30; $c.event.cache.limits.fullMin | Should -Be 60
        @($c.events).Count | Should -Be 2; @($c.events.kind) | Should -Be @('cache-warn', 'cache-crit'); $c.event.count | Should -Be 2
        @($c.event.sessions).Count | Should -Be 0; @($c.event.users).Count | Should -Be 0; @($c.event.patterns).Count | Should -Be 0; @($c.event.overlap).Count | Should -Be 0
        $c.focus | Should -BeFalse; $c.event.inSession | Should -BeFalse; $c.event.noUserSession | Should -BeFalse
        $c.text | Should -Match '^\d\d:\d\d:\d\d–\d\d:\d\d:\d\d: Das Cache-Laufwerk ist fast voll\. Frei am Ende des Vorfalls 3,3 von 60,0 GB \(5,5 %\)\. In den 30 Minuten vor \d\d:\d\d nahm der freie Platz um 35,5 GB ab; bei diesem Tempo wäre das Laufwerk um \d\d:\d\d voll gewesen\. Ab \d\d:\d\d unter der Grenze von 10 %\.$'
        $c.causeText | Should -Match '^Das Cache-Laufwerk ist fast voll\.'
        # kein Leistungsvorfall verweist auf ihn, die Vorfaelle aus Ereignissen haben das Feld leer
        foreach ($i in @($D.incidents | Where-Object type -ne 'ereignis')) { @($i.eventIncidents) | Should -Not -Contain 13 }
        foreach ($i in @($D.incidents | Where-Object { $_.event -and $_.event.kind -ne 'cache' })) { $i.event.cache | Should -BeNullOrEmpty }
        $D.sollIst.Count | Should -Be 12
        # eigene Grenzen aendern die Meldung: mit 4 % und 1 GB bleibt es bei der Warnung
        $run = Join-Path $TestDrive 'cache-own'; Copy-Item $R.Run $run -Recurse
        $tf = Join-Path $TestDrive 'th-cache.json'; $j = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../src/thresholds.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
        $j.cache.critFreePct = 4; $j.cache.critFreeGB = 1; [IO.File]::WriteAllText($tf, ($j | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding $false))
        $out = Join-Path $TestDrive 'cache-own.html'; [void](& $ReportScript -Path $run -OutFile $out -RoleFile $RoleFile -ThresholdFile $tf 6>$null)
        $own = @((Get-ReportData $out).incidents | Where-Object { $_.event -and $_.event.kind -eq 'cache' })
        $own.Count | Should -Be 1; $own[0].severity | Should -Be 1; $own[0].event.cache.stage | Should -Be 'warn'; $own[0].event.cache.limits.critPct | Should -Be 4
        $own[0].text | Should -Match 'Das Cache-Laufwerk läuft voll\.'
        # eine Aufzeichnung ohne die Spalten des Schreibcaches: kein solcher Vorfall
        $oldRun = New-OldCaptureCopy $R.Run (Join-Path $TestDrive 'old-nocache'); $old = Get-ReportData (New-ReportOf $oldRun)
        @($old.incidents | Where-Object { $_.event -and $_.event.kind -eq 'cache' }).Count | Should -Be 0; @($old.incidents).Count | Should -Be 12
        # Kleinigkeiten Schreibcache: ein Ausschnitt mit -From/-To rechnet die Vorausschau aus seinen eigenen Takten
        $cutOut = Join-Path $TestDrive 'cache-cut.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $cutOut -From (Get-ServerTime $R.Run ($c.start - 120000)) -To (Get-ServerTime $R.Run $c.end) 6>$null)
        $cut = @((Get-ReportData $cutOut).incidents | Where-Object { $_.event -and $_.event.kind -eq 'cache' })
        $cut.Count | Should -Be 1; $cut[0].event.cache.stage | Should -Be 'crit'; ($c.end - $cut[0].end) | Should -BeIn @(0, 2000)   # der Ausschnitt endet am letzten Takt vor -To
        # die Warnung braucht zehn Minuten Messung: im Ausschnitt beginnt sie spaeter als in der ganzen Aufzeichnung
        $cut[0].event.cache.warnAt | Should -BeGreaterThan $c.event.cache.warnAt; $cut[0].event.cache.dropMin | Should -BeLessThan 30
        # Kleinigkeiten Schreibcache: der Block "cache" wird auch dort geprueft, wo der Schreibcache nicht gemessen wurde
        $badCache = Join-Path $TestDrive 'bad-cache.json'
        $j = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../src/thresholds.json')) | ConvertFrom-Json; $j.cache.critFreePct = 0
        [IO.File]::WriteAllText($badCache, ($j | ConvertTo-Json -Depth 20))
        { & (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $oldRun -OutFile (Join-Path $TestDrive 'bc.html') -ThresholdFile $badCache 6>$null } | Should -Throw "*Schwellwert 'cache': Feld 'critFreePct'*"
    }
    It 'gibt die Aussagen der Muster einzeln und die Einzelheiten mit kleinen Schluesseln aus' {
        $p = ($D.incidents | Where-Object { $_.event -and $_.event.kind -eq 'print' }).event.patterns[0]
        $p.id | Should -Be 'printdriver'; $p.text | Should -BeExactly 'Das Modul hpsimgr.dll gehört zum Druckertreiber HP Universal Printing PCL 6 (Sim).'
        $p.detail.module | Should -Be 'hpsimgr.dll'; $p.detail.driver | Should -Be 'HP Universal Printing PCL 6 (Sim)'
        $r = ($D.incidents | Where-Object { $_.event -and $_.event.app -eq 'chrome.exe' }).event.patterns | Where-Object id -eq 'resource'
        $r.detail.signalId | Should -BeIn @('mem.used', 'mem.commit'); $r.detail.peak | Should -BeGreaterThan 0
        $sh = $D.before.incidents | Where-Object { $_.event.app -eq 'EXCEL.EXE' }
        $sh.event.before | Should -BeTrue; $sh.text | Should -Match '^\d\d\.\d\d\.\d{4} '; @($sh.event.patterns[0].detail.apps) | Should -Be @('EXCEL.EXE', 'WINWORD.EXE')
    }
    It 'liefert den Druckzustand mit beiden Beteiligungen und dem Verlauf der Druckprozesse' {
        $drv = $D.print.drivers[0]
        @($drv.PSObject.Properties.Name) | Should -Be @('name', 'manufacturer', 'version', 'type', 'isolation', 'isolated', 'files', 'involved', 'possiblyInvolved')
        @($D.print.drivers | Where-Object possiblyInvolved).Count | Should -Be 0; $drv.files | Should -Be @('hpsimgr.dll', 'hpsimui.dll')
        $sp = @($D.print.processes | Where-Object name -eq 'spoolsv.exe')[0]
        $proc = $D.procs | Where-Object k -eq $sp.k; $proc | Should -Not -BeNullOrEmpty
        $ws = @($proc.ws | Where-Object { $null -ne $_ })
        $sp.wsStartMB | Should -Be ([Math]::Round($ws[0])); $sp.wsEndMB | Should -Be ([Math]::Round($ws[-1])); $sp.wsMaxMB | Should -BeGreaterOrEqual $sp.wsEndMB
        $D.before.incidentEventCount | Should -Be 6; $D.before.from | Should -Be ($D.meta.start - 7 * 86400000)
    }
    It 'nennt im Rueckblick die Ereignisse um eine gemeldete Uhrzeit mit dem Zeitversatz des Ereignisses' {
        # die Absturzreihe von nexus.exe vor der Messung mit einem Versatz eine Stunde ueber dem der Messung (Sommerzeit)
        $dir = Copy-SimRun $R.Run (Join-Path $TestDrive 'dst'); $f = Join-Path $dir 'events_before.csv'; $lines = [IO.File]::ReadAllLines($f)
        $off = [DateTimeOffset]::Parse((Split-WorkerPerfCsvLine $lines[1])[0], [cultureinfo]::InvariantCulture).Offset.Add([TimeSpan]::FromHours(1))
        for ($i = 1; $i -lt $lines.Count; $i++) {
            $x = Split-WorkerPerfCsvLine $lines[$i]
            if ($x[7] -ne 'nexus.exe') { continue }
            $ts = [DateTimeOffset]::Parse($x[0], [cultureinfo]::InvariantCulture).ToOffset($off).ToString('yyyy-MM-ddTHH:mm:ss.fffffffzzz', [cultureinfo]::InvariantCulture)
            $lines[$i] = $ts + $lines[$i].Substring($lines[$i].IndexOf(','))
        }
        [IO.File]::WriteAllLines($f, $lines)
        $nexus = $Exp | Where-Object Key -eq 'before.oneuser'
        $wall = [DateTimeOffset]::FromUnixTimeMilliseconds($nexus.StartMs + 300000).ToOffset($off).DateTime
        $out = Join-Path $TestDrive 'dst.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -ReportedTime $wall 6>$null)
        $b = (Get-ReportData $out).before
        @($b.near | ForEach-Object { $_.app }) | Should -Be @('nexus.exe', 'nexus.exe', 'nexus.exe'); @($b.nearCapture).Count | Should -Be 0
        @($b.near)[0].offsetMin | Should -Be $off.TotalMinutes
        ($b.incidents | Where-Object { $_.event.app -eq 'nexus.exe' }).nearReported | Should -BeTrue
        @($b.incidents | Where-Object nearReported).Count | Should -Be 1
    }
    It 'nennt bei einer gemeldeten Uhrzeit kurz vor der Messung auch die Ereignisse der Messung' {
        $wall = Get-ServerTime $R.Run ($D.meta.start - 300000)
        $out = Join-Path $TestDrive 'pre.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -ReportedTime $wall 6>$null)
        $pre = Get-ReportData $out
        @($pre.before.near | ForEach-Object { $_.kind }) | Should -Be @('logoff', 'logon', 'profileerror')
        @($pre.before.nearCapture | ForEach-Object { $pre.events[$_].kind }) | Should -Be @('logoff', 'logon', 'profileerror')
        ($pre.incidents | Where-Object { $_.event -and $_.event.kind -eq 'profileerror' }).nearReported | Should -BeTrue
        @($pre.incidents | Where-Object { $_.type -eq 'ereignis' -and $_.nearReported }).Count | Should -Be 1
    }
    It 'hebt Ereignisvorfaelle des gemeldeten Benutzers hervor' {
        $out = Join-Path $TestDrive 'fu.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -FocusUser 'CONTOSO\USER011' 6>$null)
        $fu = Get-ReportData $out
        @($fu.incidents | Where-Object { $_.type -eq 'ereignis' -and $_.focus } | ForEach-Object { $_.event.app }) | Should -Be @('OUTLOOK.EXE')
        $out = Join-Path $TestDrive 'fu4.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -FocusUser 'user004' 6>$null)
        @((Get-ReportData $out).before.incidents | Where-Object focus | ForEach-Object { $_.event.app }) | Should -Be @('nexus.exe')
    }
    It 'hebt nichts hervor, wenn der gemeldete Benutzer nicht gefunden wird, und vergleicht wie die Sitzungssuche' {
        foreach ($u in 'OTHER\user008', 'OTHER\user004', 'niemand') {
            $out = Join-Path $TestDrive 'fx.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -FocusUser $u 6>$null)
            $fx = Get-ReportData $out
            $fx.meta.focus.found | Should -BeFalse -Because $u
            @($fx.incidents | Where-Object focus).Count | Should -Be 0 -Because $u; @($fx.before.incidents | Where-Object focus).Count | Should -Be 0 -Because $u
        }
        $dom = @($D.sessions | Where-Object user -eq 'user004')[0].domain
        $out = Join-Path $TestDrive 'fd.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -FocusUser "$dom\USER004" 6>$null)
        @((Get-ReportData $out).before.incidents | Where-Object focus | ForEach-Object { $_.event.app }) | Should -Be @('nexus.exe')
    }
    It 'nennt im Rueckblick bei einer mehrdeutigen Uhrzeit am Ende der Sommerzeit die Ereignisse beider Lesarten' {
        # EXCEL.EXE um 02:20 Sommerzeit (+01:00) und WINWORD.EXE um 02:35 Winterzeit (+00:00) desselben Tages: 02:30 liegt bei beiden
        $dir = Copy-SimRun $R.Run (Join-Path $TestDrive 'amb'); $f = Join-Path $dir 'events_before.csv'; $lines = [IO.File]::ReadAllLines($f)
        $day = (Split-WorkerPerfCsvLine $lines[1])[0].Substring(0, 10)
        $lines[1] = $day + 'T02:20:00.0000000+01:00' + $lines[1].Substring($lines[1].IndexOf(','))
        $lines[2] = $day + 'T02:35:00.0000000+00:00' + $lines[2].Substring($lines[2].IndexOf(','))
        [IO.File]::WriteAllLines($f, $lines)
        $out = Join-Path $TestDrive 'amb.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -ReportedTime ([datetime]::ParseExact("$day 02:30:00", 'yyyy-MM-dd HH:mm:ss', [cultureinfo]::InvariantCulture)) 6>$null)
        $b = (Get-ReportData $out).before
        @($b.near | ForEach-Object { $_.app }) | Should -Be @('EXCEL.EXE', 'WINWORD.EXE')
        @($b.incidents | Where-Object nearReported | ForEach-Object { $_.event.app }) | Should -Be @('EXCEL.EXE', 'WINWORD.EXE')
    }
    It 'beginnt den Rueckblick unter einem Zeitausschnitt mit dem Beginn der Aufzeichnung und zaehlt die herausgeschnittenen Ereignisse' {
        $from = Get-ServerTime $R.Run ($D.meta.start + 20 * 60000)
        $out = Join-Path $TestDrive 'lbcut.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -From $from 6>$null)
        $c = Get-ReportData $out
        $c.before.from | Should -Be $D.before.from; $c.before.eventCount | Should -Be 6
        $cut = @($D.events | Where-Object { $_.t -lt $c.meta.start }).Count; $cut | Should -BeGreaterThan 0
        $c.eventsOutsideCut | Should -Be $cut; @($c.events).Count | Should -Be (13 - $cut); $D.eventsOutsideCut | Should -Be 0
        # the start of the capture stays the first tick under the cut, so the page need not take the cut for the start (Task 9, C1)
        $D.before.captureStart | Should -Be $D.meta.start; $c.before.captureStart | Should -Be $D.before.captureStart
        $c.before.captureStart | Should -BeLessThan $c.meta.start
    }
    It 'sagt, ob der Rueckblick gelesen, abgeschaltet, nicht verfuegbar oder nicht aufgezeichnet ist' {     # Task 9, I1
        $D.before.status | Should -Be 'read'
        # changed in fix round 2 (N2): a missing file has its own status, the sources of this capture were available
        (Get-ReportData $R.None).before.status | Should -Be 'missingFile'          # ohne events_before.csv
        # Aussage geaendert (M10): ein Protokoll ohne Eintraege im Katalog wird nicht gelesen und nicht genannt
        @($D.before.logs | ForEach-Object { $_.id }) | Should -Be @('application', 'system', 'printservice', 'smbclient', 'defender', 'applocker')
        @($D.quality.sources | Where-Object { $_.id -eq 'events.profileservice' }).Count | Should -Be 0
        @($D.before.logs | Where-Object { -not $_.available }).Count | Should -Be 0
        @($D.before.logs | Where-Object id -eq 'application')[0].label | Should -Be 'Ereignisprotokoll Anwendung' 
        function New-MetaVariant([string]$Name, [scriptblock]$Change, [switch]$HeaderOnly) {
            $dir = Copy-SimRun $R.Run (Join-Path $TestDrive $Name); $f = Join-Path $dir 'meta.json'
            if ($HeaderOnly) { $lb = Join-Path $dir 'events_before.csv'; [IO.File]::WriteAllLines($lb, @([IO.File]::ReadAllLines($lb)[0])) }
            $m = Get-Content $f -Raw | ConvertFrom-Json; & $Change $m; [IO.File]::WriteAllText($f, ($m | ConvertTo-Json -Depth 8))
            $out = Join-Path $TestDrive "$Name.html"
            [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') 6>$null)
            (Get-ReportData $out).before
        }
        (New-MetaVariant 'lboff' { param($m) $m.EventLookbackDays = 0 }).status | Should -Be 'off'
        # the Windows source of today lists no lookback log apart from Defender and AppLocker and writes only the header line
        $win = New-MetaVariant 'lbwin' { param($m) foreach ($id in 'application', 'system', 'printservice', 'smbclient') { $m.Sources.PSObject.Properties.Remove("events.$id") } } -HeaderOnly
        $win.status | Should -Be 'unavailable'
        # read and empty: every lookback log listed and available, the file holds only its header line
        (New-MetaVariant 'lbempty' { param($m) } -HeaderOnly).status | Should -Be 'read'
        (New-MetaVariant 'lbfmt2' { param($m) $m.PSObject.Properties.Remove('EventLookbackDays') }).status | Should -Be 'notRecorded'
        # fix round 2 (N1): five lookback logs listed as not available, Defender and AppLocker available, header only
        $part = New-MetaVariant 'lbpart' { param($m) foreach ($id in 'application', 'system', 'printservice', 'smbclient') { $m.Sources."events.$id".Available = $false } } -HeaderOnly
        $part.status | Should -Be 'partial'
        @($part.logs | Where-Object available | ForEach-Object { $_.id }) | Should -Be @('defender', 'applocker')
        # the same with the lookback rows of the simulation: still partial, never read
        (New-MetaVariant 'lbpart2' { param($m) $m.Sources.'events.system'.Available = $false }).status | Should -Be 'partial'
    }
    It 'zeigt die Zaehler der Ereignis-Abrufe, Lesefehler je Protokoll und den Rueckblick eines abgeschalteten Protokolls (I5, M5, M13, M14)' {
        $dir = Copy-SimRun $R.Run (Join-Path $TestDrive 'reads'); $f = Join-Path $dir 'meta.json'
        $m = Get-Content $f -Raw | ConvertFrom-Json
        $cnt = { param($s, $u, $d) [pscustomobject]@{ SkippedRecords = $s; UnformattedMessages = $u; DroppedEvents = $d } }
        $m | Add-Member -Force EventReadCounts ([pscustomobject]@{ application = (& $cnt 3 0 1000); system = (& $cnt 0 0 0); defender = (& $cnt 0 2 0) })
        $m | Add-Member -Force LookbackReadCounts ([pscustomobject]@{ application = (& $cnt 2 1 0); system = (& $cnt 0 0 0) })
        $m.Sources.'events.system' | Add-Member -Force ReadFailed $true
        $m.Sources.'events.printservice'.Available = $false; $m.Sources.'events.printservice' | Add-Member -Force LookbackRead $true
        $err = { param($n, $msg) [pscustomobject]@{ Count = $n; FirstTime = $m.StartTime; FirstMessage = $msg } }
        $m.SourceErrors = [pscustomobject]@{ 'events.system' = (& $err 2 'Sim nicht lesbar'); 'eventsbefore.application' = (& $err 1 'Sim nicht lesbar') }
        $m.LookbackCapped = @('application')
        [IO.File]::WriteAllText($f, ($m | ConvertTo-Json -Depth 8))
        $out = Join-Path $TestDrive 'reads.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') 6>$null)
        $d = Get-ReportData $out
        @($d.quality.eventReads | ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f $_.log, $_.label, $_.dropped, $_.skipped, $_.unformatted }) |
            Should -Be @('application|Ereignisprotokoll Anwendung|1000|1|0', 'defender|Ereignisprotokoll Microsoft Defender|0|0|2')   # Aussage angepasst (Messkategorien Task 3): ohne die Zaehler des Rueckblicks
        @($d.before.readCounts | ForEach-Object { '{0}|{1}|{2}' -f $_.log, $_.skipped, $_.unformatted }) | Should -Be @('application|2|1')
        @($d.before.readCounts[0].PSObject.Properties.Name) | Should -Not -Contain 'dropped'
        @($d.quality.sources | Where-Object readFailed | ForEach-Object { $_.id }) | Should -Be @('events.system')
        @($d.quality.sources | Where-Object lookbackRead | ForEach-Object { $_.id }) | Should -Be @('events.printservice')
        ($d.before.logs | Where-Object id -eq 'printservice').available | Should -BeTrue                # im Rueckblick gelesen
        ($d.quality.sourceErrors | Where-Object source -eq 'events.system').label | Should -Be 'Ereignisprotokoll System'
        ($d.quality.sourceErrors | Where-Object source -eq 'eventsbefore.application').label | Should -Be ('Ereignisse vor der Messung ' + [char]0x2013 + ' Ereignisprotokoll Anwendung')
        # the oldest event read per log: the lookback of the simulation reads only the application log
        $first = @($d.before.incidents | ForEach-Object { $_.start } | Sort-Object)[0]
        @($d.before.oldest | ForEach-Object { '{0}|{1}' -f $_.log, $_.t }) | Should -Be @("application|$first")
        # a capture without these fields shows nothing of them
        $old = Copy-SimRun $R.Run (Join-Path $TestDrive 'reads-old'); $g = Join-Path $old 'meta.json'
        $o = Get-Content $g -Raw | ConvertFrom-Json; $o.PSObject.Properties.Remove('EventReadCounts'); $o.PSObject.Properties.Remove('LookbackReadCounts')
        [IO.File]::WriteAllText($g, ($o | ConvertTo-Json -Depth 8))
        $out2 = Join-Path $TestDrive 'reads-old.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $old -OutFile $out2 -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') 6>$null)
        $d2 = Get-ReportData $out2
        @($d2.quality.eventReads).Count | Should -Be 0; @($d2.before.readCounts).Count | Should -Be 0
        @($d2.quality.sources | Where-Object { $_.readFailed -or $_.lookbackRead }).Count | Should -Be 0
    }
    It 'zeigt bei den Zaehlern der Messung nur, was der Abruf waehrend der Messung uebersprang, nie negativ' {   # Messkategorien Task 3
        # EventReadCounts zaehlt Rueckblick und Messung zusammen, LookbackReadCounts nur den Rueckblick
        $cnt = { param($s, $u, $d) [pscustomobject]@{ SkippedRecords = $s; UnformattedMessages = $u; DroppedEvents = $d } }
        $variant = { param([string]$Name, [scriptblock]$Edit)
            $dir = Copy-SimRun $R.Run (Join-Path $TestDrive $Name); $f = Join-Path $dir 'meta.json'
            $m = Get-Content $f -Raw | ConvertFrom-Json; & $Edit $m; [IO.File]::WriteAllText($f, ($m | ConvertTo-Json -Depth 8))
            $out = Join-Path $TestDrive "$Name.html"
            [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $dir -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') 6>$null)
            @((Get-ReportData $out).quality.eventReads | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.log, $_.dropped, $_.skipped, $_.unformatted })
        }
        $both = & $variant 'reads-diff' { param($m)
            $m | Add-Member -Force EventReadCounts ([pscustomobject]@{ application = (& $cnt 9 4 7); system = (& $cnt 2 2 0); defender = (& $cnt 0 0 5); smbclient = (& $cnt 1 0 0) })
            $m | Add-Member -Force LookbackReadCounts ([pscustomobject]@{ application = (& $cnt 5 6 2); system = (& $cnt 2 2 0); applocker = (& $cnt 3 3 3) }) }
        # application: 9-5, 4-6 -> 0, 7-2; system: alles im Rueckblick; applocker: nur im Rueckblick, nie negativ
        $both | Should -Be @('application|5|4|0', 'defender|5|0|0', 'smbclient|0|1|0')
        # ohne LookbackReadCounts bleiben die Zaehler, wie sie sind
        $only = & $variant 'reads-nolb' { param($m)
            $m | Add-Member -Force EventReadCounts ([pscustomobject]@{ application = (& $cnt 9 4 7) }); $m.PSObject.Properties.Remove('LookbackReadCounts') }
        $only | Should -Be @('application|7|9|4')
    }
    It 'nennt das Ende der Aufzeichnung auch unter einem Ausschnitt mit -To' {          # Task 9, fix round 2 (N3)
        $D.before.captureEnd | Should -Be $D.tickT[-1]
        $to = Get-ServerTime $R.Run ($D.tickT[-1] - 10 * 60000)
        $out = Join-Path $TestDrive 'tocut.html'; [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -To $to 6>$null)
        $c = Get-ReportData $out
        $c.before.captureEnd | Should -Be $D.before.captureEnd; $c.before.captureEnd | Should -BeGreaterThan $c.tickT[-1]
    }
}
Describe 'Gefuehrter Bericht: simulierte Stunde' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '../src/WorkerPerf.Events.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Findings.ps1')
        . (Join-Path $PSScriptRoot '../src/WorkerPerf.Guidance.ps1')
        . (Join-Path $PSScriptRoot '../src/WorkerPerf.EventConfig.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Load.ps1')
        . (Join-Path $PSScriptRoot '../src/WorkerPerf.Mask.ps1')
        # the catalogue as the report reads it ($Catalogue, not $G: variable names ignore case)
        $script:AppList = Read-WorkerPerfApps (Join-Path $PSScriptRoot '../src/apps.json')
        $script:Catalogue = Read-WorkerPerfGuidance (Join-Path $PSScriptRoot '../src/guidance.de.json') -Apps $AppList
        function Get-ByKey([string]$Key) { $e = $Exp | Where-Object Key -eq $Key; if ($e.Type -eq 'ereignis') { $D.incidents | Where-Object { $_.type -eq 'ereignis' -and [Math]::Abs($_.start - $e.StartMs) -le 20000 } } else { Get-Hit $Key } }
        $script:Situation = @{ homeoffice = 'chronic.network'; cpu = 'cpu'; memory = 'memory'; disk = 'disk'; share = 'share'; profile = 'profile'; backend = 'delay.many'
            hang = 'delay.single'; 'crash.memory' = 'crash'; 'profile.logon' = 'profileerror'; 'crash.manyusers' = 'crash'; 'print.spooler' = 'print' }
        function Get-LongLines([string]$Text) { @($Text -split "`r`n" | Where-Object { $_.Length -gt 78 }) }
        function Get-CopyTexts($Data) {
            # every copy text of a report: per incident (capture and lookback) both versions, and the summary
            foreach ($i in @($Data.incidents) + @($Data.before.incidents)) { if ($null -ne $i) { $i.copy.named; $i.copy.anonymous } }
            $Data.copyAll.named; $Data.copyAll.anonymous
        }
        function Get-NameEntries([string]$Level) {
            # the names of the capture a report of this level replaces, read from the capture's files as the report does
            $t = Read-WorkerPerfTexts (Join-Path $PSScriptRoot '../src/texts.de.json')
            $labels = @(@(Read-WorkerPerfRoles (Join-Path $TestDrive 'r/roles.sim.json')) | ForEach-Object { [string]$_.label })
            @((New-WorkerPerfMask -Path $R.Run -Level $Level -Texts $t -RoleLabels $labels -EventConfig (Read-WorkerPerfEventConfig (Join-Path $PSScriptRoot '../src/events.json'))).Entries)
        }
        function Get-AllStrings($Value, $List) {
            if ($null -eq $Value) { return }
            if ($Value -is [string]) { $List.Add($Value); return }
            if ($Value -is [ValueType]) { return }
            if ($Value -is [System.Management.Automation.PSCustomObject]) { foreach ($p in $Value.PSObject.Properties) { $List.Add($p.Name); Get-AllStrings $p.Value $List }; return }
            if ($Value -is [System.Collections.IEnumerable]) { foreach ($x in $Value) { Get-AllStrings $x $List } }
        }
        function Get-NamesLeft($Strings, $Entries) {
            # the names found in the strings, without regard to case, also with every white space removed on both sides
            # (a name split by a line break or a space)
            $flat = ($Strings -join "`n"); $squeezed = $flat -replace '\s', ''
            foreach ($e in $Entries) {
                $n = [string]$e.Name
                if ($flat.IndexOf($n, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $squeezed.IndexOf(($n -replace '\s', ''), [StringComparison]::OrdinalIgnoreCase) -ge 0) { '{0}:{1}' -f $e.Kind, $n }
            }
        }
    }
    It 'bestimmt Kennung, Titel, Wirkung und ersten Schritt jedes Vorfalls' {
        foreach ($k in $Situation.Keys) {
            $i = Get-ByKey $k; $s = $Situation[$k]
            $i.guide.situation | Should -Be $s -Because $k; $i.guide.title | Should -Be $Catalogue.situations.$s.title -Because $k
            $i.guide.impact | Should -Not -BeNullOrEmpty -Because $k; @($i.guide.checks).Count | Should -BeGreaterThan 0 -Because $k
        }
        (Get-ByKey 'cpu').guide.checks[0].text | Should -Match 'EXCEL\.EXE'                         # die gestuetzte Variante cause.app steht vorn
        @($D.before.incidents | ForEach-Object { $_.guide.conditions -contains 'before' }) | Should -Not -Contain $false
    }
    It 'ordnet die Vorfaelle' {
        $rank = @{}; foreach ($k in $Situation.Keys) { $rank[$k] = (Get-ByKey $k).rank }
        $rank.backend | Should -Be 1; $rank.cpu | Should -Be 2; $rank.memory | Should -Be 3; $rank['crash.manyusers'] | Should -Be 4
        # the single user's delay of 800 ms is 'pruefen' since the stages of input delay (two readings): it ranks after the spooler
        # Aussage geaendert (Schreibcache 2b): das Cache-Laufwerk steht auf Rang 10, der Spooler danach
        $rank.homeoffice | Should -Be 13; $rank.hang | Should -Be 12; $rank['print.spooler'] | Should -Be 11; ($D.incidents | Where-Object { $_.event -and $_.event.kind -eq 'cache' }).rank | Should -Be 10
        foreach ($k in 'disk', 'share', 'profile', 'crash.memory', 'profile.logon') { $rank[$k] | Should -BeIn (5..10) -Because $k }
        @($D.order).Count | Should -Be 13; @($D.groups | ForEach-Object { $_.ids }).Count | Should -Be 13
    }
    It 'nennt Rangfolge und Gruppen mit denselben Ids' {
        for ($n = 0; $n -lt @($D.order).Count; $n++) { ($D.incidents | Where-Object id -eq $D.order[$n]).rank | Should -Be ($n + 1) }
        # every incident stands in one group; the groups follow the rank of their first incident
        @($D.groups | ForEach-Object { $_.ids } | Sort-Object) | Should -Be @($D.order | Sort-Object)
        @($D.groups | ForEach-Object { $_.ids[0] }) | Should -Be @($D.order | Where-Object { $id = $_; @($D.groups | Where-Object { $_.ids[0] -eq $id }).Count -eq 1 })
        foreach ($m in $D.groups) { $m.label | Should -Not -BeNullOrEmpty; $m.situation | Should -Be ($D.incidents | Where-Object id -eq $m.ids[0]).guide.situation }
        # der Rueckblick in seiner eigenen Liste, nach der Zeit
        $before = @($D.before.incidents | Sort-Object start, id)
        $before.Count | Should -Be 4; @($before | ForEach-Object { $_.rank }) | Should -Be @(1..4)
    }
    It 'nennt im Lagebild die erwarteten Kennzahlen' {
        $D.lagebild.state | Should -Be 'red'; $D.lagebild.kpis.bottlenecks | Should -Be 5; $D.lagebild.kpis.delays | Should -Be 2
        $D.lagebild.kpis.events | Should -Be 4; $D.lagebild.kpis.chronic | Should -Be 1; $D.lagebild.kpis.minutes | Should -BeGreaterThan 12; $D.lagebild.kpis.minutes | Should -BeLessThan 14
        $D.lagebild.top | Should -Be (Get-ByKey 'backend').id
    }
    It 'liefert Kopiertexte mit und ohne Namen' {
        foreach ($k in $Situation.Keys) {
            $c = (Get-ByKey $k).copy
            @($c.named -split "`r`n" | Where-Object { $_.Length -gt 78 }).Count | Should -Be 0 -Because $k
            ($c.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape((Get-ByKey $k).guide.title)) -Because $k
        }
        (Get-ByKey 'cpu').copy.anonymous | Should -Match 'EXCEL\.EXE'                                 # Anwendungsnamen bleiben
        $D.copyAll.named | Should -Match 'SIM-VDA01'; @($D.copyAll.named -split "`r`n" | Where-Object { $_.Length -gt 78 }).Count | Should -Be 0
        (Get-ByKey 'cpu').copy.named | Should -Match 'user003'; $D.copyAll.anonymous | Should -Match 'Server 01'
        # jeder Kopiertext des Berichts, auch des Rueckblicks und die Zusammenfassung ohne Namen, mit Zeilen bis 78 Zeichen
        $all = @(Get-CopyTexts $D); $all.Count | Should -Be (2 * (13 + 4) + 2)  # Aussage geaendert (Schreibcache 2b)
        foreach ($t in $all) { $t | Should -Not -BeNullOrEmpty; Get-LongLines $t | Should -BeNullOrEmpty }
    }
    It 'nimmt in den Kopiertext eines Vorfalls nur die ersten Pruefschritte und Vorschlaege und sagt, wie viele weitere im Bericht stehen' {   # ruling P3-R59
        # the numbers are the catalogue's and stand in the report data (the page folds what exceeds them)
        $maxChecks = [int]$Catalogue.copy.maxChecks; $maxRemedies = [int]$Catalogue.copy.maxRemedies
        $maxChecks | Should -Be 3; $maxRemedies | Should -Be 3; $D.guidance.copy.maxChecks | Should -Be 3; $D.guidance.copy.maxRemedies | Should -Be 3
        function Get-CopySteps([string]$Text) {
            # the numbered checks, the remedies and the lines on left-out steps of one copy text
            $lines = @($Text -split "`r`n")
            $at = [array]::IndexOf($lines, [string]$Catalogue.copy.remedies); $end = [array]::IndexOf($lines, [string]$Catalogue.copy.contact); if ($end -lt 0) { $end = $lines.Count }
            $remedies = @(); if ($at -ge 0) { $remedies = @($lines[($at + 1)..($end - 1)] | Where-Object { $_ -match '^- ' }) }
            @{ Checks = @($lines | Where-Object { $_ -match '^\d+\. ' }); Remedies = $remedies; Lines = $lines }
        }
        function Get-MoreLine([int]$Left, [string]$One, [string]$Many) { if ($Left -eq 1) { [string]$Catalogue.copy.$One } elseif ($Left -gt 1) { ([string]$Catalogue.copy.$Many).Replace('{count}', [string]$Left) } }
        $more = @([string]$Catalogue.copy.moreCheck, [string]$Catalogue.copy.moreRemedy, ([string]$Catalogue.copy.moreChecks).Split('{')[0], ([string]$Catalogue.copy.moreRemedies).Split('{')[0])
        # the print incident: the longest guidance of the hour; the report data keep every step
        $print = Get-ByKey 'print.spooler'
        $checks = @($print.guide.checks).Count; $remedies = @($print.guide.remedies).Count
        $checks | Should -BeGreaterThan 10; $remedies | Should -BeGreaterThan 10
        foreach ($t in $print.copy.named, $print.copy.anonymous) {
            $s = Get-CopySteps $t
            $s.Checks.Count | Should -Be 3; $s.Remedies.Count | Should -Be 3
            @($s.Checks | ForEach-Object { ($_ -split '\. ', 2)[0] }) | Should -Be @('1', '2', '3')
            $s.Lines | Should -Contain (Get-MoreLine ($checks - 3) 'moreCheck' 'moreChecks'); $s.Lines | Should -Contain (Get-MoreLine ($remedies - 3) 'moreRemedy' 'moreRemedies')
            # the first steps of the guide, in its order
            $flat = $t -replace "`r`n\s*", ' '
            $last = -1
            foreach ($c in @($print.guide.checks)[0..2]) { $here = $flat.IndexOf(([string]$c.text).Substring(0, 25)); $here | Should -BeGreaterThan $last; $last = $here }
            # every contact
            foreach ($c in @($print.guide.contacts)) { $flat.Contains(([string]$c.text).Substring(0, 20)) | Should -BeTrue }
            $s.Lines.Count | Should -BeLessThan 110
        }
        # every incident of the report, with and without names: the steps the catalogue allows, the line only where steps are left out
        $short = 0
        foreach ($i in @($D.incidents) + @($D.before.incidents)) {
            $checks = @($i.guide.checks).Count; $remedies = @($i.guide.remedies).Count
            foreach ($t in $i.copy.named, $i.copy.anonymous) {
                $s = Get-CopySteps $t
                $s.Checks.Count | Should -Be ([Math]::Min($checks, $maxChecks)) -Because "Vorfall $($i.id)"; $s.Remedies.Count | Should -Be ([Math]::Min($remedies, $maxRemedies)) -Because "Vorfall $($i.id)"
                $want = @(@((Get-MoreLine ($checks - $maxChecks) 'moreCheck' 'moreChecks'), (Get-MoreLine ($remedies - $maxRemedies) 'moreRemedy' 'moreRemedies')) | Where-Object { $_ })
                @($s.Lines | Where-Object { $line = $_; @($more | Where-Object { $line.StartsWith($_) }).Count -gt 0 }) | Should -Be $want -Because "Vorfall $($i.id)"
            }
            if ($checks -le $maxChecks -and $remedies -le $maxRemedies) { $short++ }
        }
        $short | Should -BeGreaterThan 0                                                            # an incident with fewer steps has no such line
        # the summary of the capture is not shortened and has no such line
        foreach ($t in $D.copyAll.named, $D.copyAll.anonymous) {
            @($t -split "`r`n" | Where-Object { $line = $_; @($more | Where-Object { $line.StartsWith($_) }).Count -gt 0 }) | Should -Be @()
            @($t -split "`r`n" | Where-Object { $_ -match '^- ' }).Count | Should -Be (13 + 4)  # Aussage geaendert (Schreibcache 2b)
        }
        # a masked report alike
        foreach ($f in $R.Masked, $R.MaskedP) {
            $x = Get-ReportData $f; $p = $x.incidents | Where-Object { $_.type -eq 'ereignis' -and $_.event.kind -eq 'print' }
            $s = Get-CopySteps $p.copy.named
            $s.Checks.Count | Should -Be 5 -Because $f; $s.Remedies.Count | Should -Be 3 -Because $f; @($p.guide.checks).Count | Should -Be @($print.guide.checks).Count -Because $f
            $s.Lines | Should -Contain (Get-MoreLine (@($p.guide.checks).Count - 5) 'moreCheck' 'moreChecks') -Because $f
            $x.guidance.copy.maxChecks | Should -Be 3 -Because $f
        }
    }
    It 'maskiert Anleitung und Kopiertexte im maskierten Bericht und laesst die Fassung ohne Namen weg' {
        $m = Get-ReportData $R.Masked
        $m.copyAll.anonymous | Should -BeNullOrEmpty; $m.copyAll.named | Should -Not -Match 'SIM-VDA01'; (($m.incidents | Where-Object lead -eq 'cpu').copy.named) | Should -Not -Match 'user003'
        # beide Stufen: keine Zeile ueber 78 Zeichen, nachdem die Namen ersetzt wurden; kein Name ist zerteilt
        foreach ($f in $R.Masked, $R.MaskedP) {
            $x = Get-ReportData $f
            foreach ($i in @($x.incidents) + @($x.before.incidents)) { $i.copy.anonymous | Should -BeNullOrEmpty }
            $named = @(Get-CopyTexts $x | Where-Object { $null -ne $_ }); $named.Count | Should -Be (13 + 4 + 1)  # Aussage geaendert (Schreibcache 2b)
            foreach ($t in $named) { Get-LongLines $t | Should -BeNullOrEmpty -Because $f }
            ($x.incidents | Where-Object lead -eq 'cpu').copy.named | Should -Match 'Benutzer \d\d'
            @($x.order) | Should -Be @($D.order); $x.lagebild.state | Should -Be $D.lagebild.state
        }
        (Get-ReportData $R.MaskedP).copyAll.named | Should -Match 'SIM-VDA01'                         # Server ersetzt erst Alles
    }
    It 'laesst in Anleitung, Kopiertexten, Lagebild und Gruppen keinen Namen der Aufzeichnung stehen' {          # Review Task 7, Minor 3
        # every kind of name the simulated hour has, taken from its files: the persons' names at Personen, all at Alles
        $alles = Get-NameEntries 'Alles'; $personen = Get-NameEntries 'Personen'
        foreach ($kind in 'user', 'client', 'server', 'share', 'domain', 'printer') { @($alles | Where-Object Kind -eq $kind).Count | Should -BeGreaterThan 0 -Because $kind }
        @($personen | Where-Object { 'user', 'client', 'sid' -notcontains $_.Kind }).Count | Should -Be 0
        foreach ($case in @(@{ File = $R.MaskedP; Names = $personen }, @{ File = $R.Masked; Names = $alles })) {
            $x = Get-ReportData $case.File; $strings = New-Object System.Collections.Generic.List[string]
            foreach ($i in @($x.incidents) + @($x.before.incidents)) { Get-AllStrings $i.guide $strings; Get-AllStrings $i.copy $strings }
            Get-AllStrings $x.copyAll $strings; Get-AllStrings $x.lagebild $strings; Get-AllStrings $x.groups $strings
            $strings.Count | Should -BeGreaterThan 100
            @(Get-NamesLeft $strings $case.Names) | Should -BeNullOrEmpty -Because $case.File
        }
        # the versions without names of an unmasked report: no name of any kind
        $strings = New-Object System.Collections.Generic.List[string]
        foreach ($i in @($D.incidents) + @($D.before.incidents)) { $strings.Add($i.copy.anonymous) }
        $strings.Add($D.copyAll.anonymous)
        @(Get-NamesLeft $strings $alles) | Should -BeNullOrEmpty
    }
    It 'traegt den Katalog wie gelesen in die Berichtsdaten' {
        # the quick run's wording of userView.before (ZB-R65) and of the checks (ZB-R70) is not part of the data of a measurement report
        $asRead = Read-WorkerPerfGuidance (Join-Path $PSScriptRoot '../src/guidance.de.json') -Apps $AppList; [void]$asRead.userView.PSObject.Properties.Remove('beforeQuick'); [void](Remove-WorkerPerfGuidanceQuickFields $asRead)
        ($D.guidance | ConvertTo-Json -Depth 20 -Compress) | Should -BeExactly ($asRead | ConvertTo-Json -Depth 20 -Compress)
    }
    It 'maskiert den Katalog als einen gebildeten Text, auch unter Schluesseln wie Schluesselwortfelder' {   # P3-R10
        $file = Join-Path $TestDrive 'g-named.json'; $j = Get-Content (Join-Path $PSScriptRoot '../src/guidance.de.json') -Raw | ConvertFrom-Json
        $j.copy.measure = 'Auf SIM-VDA01 gemessen: {value} (Soll: {target})'; $j.terms | Add-Member -NotePropertyName 'SIM-VDA01' -NotePropertyValue 'Server von user003'
        # a text of a situation that uses the term: the incident lists it in guide.terms
        $j.situations.cpu.impact = 'Auf SIM-VDA01: ' + $j.situations.cpu.impact
        [IO.File]::WriteAllText($file, ($j | ConvertTo-Json -Depth 10))
        $out = Join-Path $TestDrive 'g-named.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -GuidanceFile $file -Mask Alles 6>$null)
        $x = Get-ReportData $out
        $x.guidance.copy.measure | Should -Be 'Auf Server 01 gemessen: {value} (Soll: {target})'
        # the keys of terms are display words, masked like their texts (P3-R43); every term an incident lists is explained
        @($x.guidance.terms.PSObject.Properties.Name) | Should -Not -Contain 'SIM-VDA01'; $x.guidance.terms.'Server 01' | Should -Be 'Server von Benutzer 03'
        @(($x.incidents | Where-Object lead -eq 'cpu').guide.terms) | Should -Contain 'Server 01'
        $keys = [string[]]@($x.guidance.terms.PSObject.Properties.Name)
        foreach ($i in @($x.incidents) + @($x.before.incidents)) { foreach ($t in @($i.guide.terms)) { $keys -ccontains $t | Should -BeTrue -Because "$($i.id): $t" } }
        # all other keys of the catalogue are identifiers and stay
        @($x.guidance.situations.PSObject.Properties.Name) | Should -Be @($Catalogue.situations.PSObject.Properties.Name)
        ($x.incidents | Where-Object lead -eq 'cpu').copy.named | Should -Match 'Auf Server 01 gemessen: \d+ %'
    }
    It 'behaelt beide Erklaerungen, wenn zwei Begriffe auf denselben Ersatznamen fallen' {                     # Task 7 re-review, Minor
        # two names of one server (the host name and its first label) get the same replacement name
        $file = Join-Path $TestDrive 'g-twice.json'; $j = Get-Content (Join-Path $PSScriptRoot '../src/guidance.de.json') -Raw | ConvertFrom-Json
        $j.terms | Add-Member -NotePropertyName 'ora01.sim.local' -NotePropertyValue 'Erste Erklärung.'
        $j.terms | Add-Member -NotePropertyName 'ora01' -NotePropertyValue 'Zweite Erklärung von user003.'
        [IO.File]::WriteAllText($file, ($j | ConvertTo-Json -Depth 10))
        $out = Join-Path $TestDrive 'g-twice.html'
        [void](& (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile $out -RoleFile (Join-Path $TestDrive 'r/roles.sim.json') -GuidanceFile $file -Mask Alles 6>$null)
        $x = Get-ReportData $out
        $names = @($x.guidance.terms.PSObject.Properties.Name)
        $names | Should -Not -Contain 'ora01'; $names | Should -Not -Contain 'ora01.sim.local'
        @($names | Where-Object { $_ -eq 'Server 02' }).Count | Should -Be 1
        $x.guidance.terms.'Server 02' | Should -Be 'Erste Erklärung. Zweite Erklärung von Benutzer 03.'
        # every other term keeps its one explanation
        @($names).Count | Should -Be (@($Catalogue.terms.PSObject.Properties).Count + 1)
    }
    It 'nennt die Quellen der Treiberspalte' { $D.print.involvedFrom | Should -Be 'both' }
    It 'leitet die Standardanwendung des Hauptverursachers ab und traegt die Anwendungsliste in die Berichtsdaten' {      # ruling P3-R42
        # the CPU bottleneck of the simulated hour is caused by EXCEL.EXE: Microsoft Office in src/apps.json
        $cpu = Get-ByKey 'cpu'
        $cpu.main.app | Should -Be 'EXCEL.EXE'; @($cpu.guide.conditions) | Should -Contain 'app.office'
        @($cpu.guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @('app.office')
        # the memory bottleneck is caused by ms-teams.exe; a crash of OUTLOOK.EXE is an event incident of Microsoft Outlook, which
        # has its own key (Aussage angepasst, fix round 3 of Task 6, ruling P3-R57: before, Outlook was a process of 'office')
        @((Get-ByKey 'memory').guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @('app.teams')
        @((Get-ByKey 'crash.manyusers').guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @('app.outlook')
        @((Get-ByKey 'profile').guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @('app.outlook')
        # the steps for Outlook alone stand in the guidance of the profile bottleneck, the steps for every Office program in the crash's
        @((Get-ByKey 'profile').guide.checks | Where-Object { $_.text -match 'OST-Datei von Outlook' }).Count | Should -Be 1
        @((Get-ByKey 'crash.manyusers').guide.checks | Where-Object { $_.text -match 'Add-ins von OUTLOOK\.EXE' }).Count | Should -Be 1
        @((Get-ByKey 'cpu').guide.checks + (Get-ByKey 'cpu').guide.remedies | Where-Object { ($_.text + $_.where + $_.sign) -match 'Outlook' }) | Should -Be @()
        # no incident of the hour is caused by another standard application; robocopy.exe (disk) is none
        @(@($D.incidents) + @($D.before.incidents) | ForEach-Object { $_.guide.conditions } | Where-Object { $_ -like 'app.*' } | Sort-Object -Unique) | Should -Be @('app.office', 'app.outlook', 'app.teams')
        @((Get-ByKey 'disk').guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @()
        # the list as read, like the catalogue
        ($D.appList | ConvertTo-Json -Depth 20 -Compress) | Should -BeExactly ($AppList | ConvertTo-Json -Depth 20 -Compress)
        @($D.appList.apps | ForEach-Object { $_.key }) | Should -Be @('edge', 'webview2', 'office', 'teams', 'printaurus', 'outlook')
        # a masked report keeps the keys (identifiers) and the condition
        foreach ($f in $R.Masked, $R.MaskedP) {
            $x = Get-ReportData $f
            @($x.appList.apps | ForEach-Object { $_.key }) | Should -Be @($D.appList.apps | ForEach-Object { $_.key }) -Because $f
            @(($x.incidents | Where-Object lead -eq 'cpu').guide.conditions) | Should -Contain 'app.office' -Because $f
        }
    }
    It 'nimmt eine eigene Anwendungsliste und bricht bei einer fehlerhaften vor dem Lesen der Aufzeichnung ab' {
        $report = Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1'; $roles = Join-Path $TestDrive 'r/roles.sim.json'
        # a faulty list: the message names the application and the field; nothing is read, nothing is written
        $bad = Join-Path $TestDrive 'apps-bad.json'; $j = Get-Content (Join-Path $PSScriptRoot '../src/apps.json') -Raw | ConvertFrom-Json
        $j.apps[2].processes = @(); [IO.File]::WriteAllText($bad, ($j | ConvertTo-Json -Depth 6))
        { & $report -Path $R.Run -OutFile (Join-Path $TestDrive 'a.html') -RoleFile $roles -AppsFile $bad 6>$null } | Should -Throw "Anwendungsliste '*apps-bad.json': Anwendung 'office': Feld 'processes' ist keine Liste mit Mustern."
        $said = New-Object System.Collections.Generic.List[string]
        try { & $report -Path $R.Run -OutFile (Join-Path $TestDrive 'a.html') -RoleFile $roles -AppsFile $bad 6>&1 | ForEach-Object { $said.Add([string]$_) } } catch { }
        ($said -join "`n") | Should -Not -Match 'Lese Aufzeichnung'; Test-Path (Join-Path $TestDrive 'a.html') | Should -BeFalse
        { & $report -Path $R.Run -OutFile (Join-Path $TestDrive 'a.html') -RoleFile $roles -AppsFile (Join-Path $TestDrive 'apps-fehlt.json') 6>$null } | Should -Throw '*apps-fehlt.json*'
        # a list of its own: EXCEL.EXE under another key; the catalogue names no application of this list, so it is refused
        $own = Join-Path $TestDrive 'apps-own.json'
        [IO.File]::WriteAllText($own, '{ "version": "1", "apps": [ { "key": "tabellen", "label": "Sim Tabellen", "processes": ["excel*.exe"] } ] }')
        $uses = @(@($Catalogue.situations.PSObject.Properties.Value | ForEach-Object { @($_.checks) + @($_.remedies) + @($_.contacts) }) |
                Where-Object { $_.PSObject.Properties['when'] -and @($_.when | Where-Object { $_ -like 'app.*' }).Count -gt 0 }).Count -gt 0
        if ($uses) {
            { & $report -Path $R.Run -OutFile (Join-Path $TestDrive 'a.html') -RoleFile $roles -AppsFile $own 6>$null } | Should -Throw "*Feld 'when' enthaelt die unbekannte Bedingung 'app.*"
        }
        # with a catalogue that names no application the list of its own decides the condition
        $plain = Join-Path $TestDrive 'g-noapps.json'; $j = Get-Content (Join-Path $PSScriptRoot '../src/guidance.de.json') -Raw | ConvertFrom-Json
        foreach ($s in $j.situations.PSObject.Properties.Value) {
            foreach ($list in 'checks', 'remedies', 'contacts') {
                $s.$list = @($s.$list | Where-Object { -not ($_.PSObject.Properties['when'] -and @($_.when | Where-Object { $_ -like 'app.*' }).Count -gt 0) })
            }
        }
        [IO.File]::WriteAllText($plain, ($j | ConvertTo-Json -Depth 10))
        $out = Join-Path $TestDrive 'a-own.html'
        # Aussage geaendert (Task 16): das Zustandsbild prueft seinen Katalog gegen dieselbe Liste; ein Katalog ohne die Pruefungen
        # der Anwendungen passt zu ihr
        # Korrekturrunde 1 (ZB-R60): die Meldung sagt, was zu tun ist; die Legenden der Proben stehen seitdem im Katalog
        $health = Join-Path $TestDrive 'h-noapps.json'; $h = Get-Content (Join-Path $PSScriptRoot '../src/health.de.json') -Raw | ConvertFrom-Json
        { & $report -Path $R.Run -OutFile $out -RoleFile $roles -AppsFile $own -GuidanceFile $plain 6>$null } |
            Should -Throw "*Legende 'apps.edge.updateDefault' der Anwendung 'edge', die nicht in der Anwendungsliste steht. Eine Anwendung, die auf dem Server fehlt, bleibt in der Anwendungsliste*"
        foreach ($k in @($h.legends.PSObject.Properties.Name | Where-Object { $_ -like 'apps.*' })) { $h.legends.PSObject.Properties.Remove($k) }
        [IO.File]::WriteAllText($health, ($h | ConvertTo-Json -Depth 12))
        { & $report -Path $R.Run -OutFile $out -RoleFile $roles -AppsFile $own -GuidanceFile $plain -HealthFile $health 6>$null } |
            Should -Throw "*Pruefung 'apps.*Anwendung 'edge' steht nicht in der Anwendungsliste*erscheint dann im Zustandsbild als nicht installiert; sonst ihre Pruefungen und Legenden aus dem Katalog nehmen."
        $h.checks = @($h.checks | Where-Object { $_.area -ne 'apps' }); [IO.File]::WriteAllText($health, ($h | ConvertTo-Json -Depth 12))
        [void](& $report -Path $R.Run -OutFile $out -RoleFile $roles -AppsFile $own -GuidanceFile $plain -HealthFile $health 6>$null)
        $x = Get-ReportData $out
        @(($x.incidents | Where-Object lead -eq 'cpu').guide.conditions | Where-Object { $_ -like 'app.*' }) | Should -Be @('app.tabellen')
        @($x.appList.apps | ForEach-Object { $_.label }) | Should -Be @('Sim Tabellen')
    }
    It 'liefert ohne Befund ein gruenes Lagebild, keine Karten und eine Zusammenfassung' {
        $n = Get-ReportData $R.NoneReported
        $n.noFinding | Should -BeTrue; $n.meta.focus.reportedMs | Should -BeGreaterThan $n.meta.start; $n.meta.focus.reportedMs | Should -BeLessThan $n.meta.end
        $n.lagebild.state | Should -Be 'green'; $n.lagebild.top | Should -BeNullOrEmpty
        @($n.order).Count | Should -Be 0; @($n.groups).Count | Should -Be 0
        $n.copyAll.named | Should -Not -BeNullOrEmpty; Get-LongLines $n.copyAll.named | Should -BeNullOrEmpty
    }
    It 'bricht bei einem fehlerhaften Katalog mit Eintrag und Feld ab' {
        $bad = Join-Path $TestDrive 'g.json'; $j = Get-Content (Join-Path $PSScriptRoot '../src/guidance.de.json') -Raw | ConvertFrom-Json
        $j.situations.cpu.PSObject.Properties.Remove('impact'); [IO.File]::WriteAllText($bad, ($j | ConvertTo-Json -Depth 10))
        { & (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile (Join-Path $TestDrive 'g.html') -GuidanceFile $bad 6>$null } | Should -Throw "*Eintrag 'cpu'*Feld 'impact'*"
        # vor dem Lesen der Aufzeichnung
        $said = New-Object System.Collections.Generic.List[string]
        try { & (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1') -Path $R.Run -OutFile (Join-Path $TestDrive 'g.html') -GuidanceFile $bad 6>&1 | ForEach-Object { $said.Add([string]$_) } } catch { }
        ($said -join "`n") | Should -Not -Match 'Lese Aufzeichnung'; Test-Path (Join-Path $TestDrive 'g.html') | Should -BeFalse
    }
}
Describe 'Zustandsbild in den Berichtsdaten' {
    It 'traegt Zustand, Bereiche, Zusammenfassung und Kopfangaben' {
        $h = $D.health; $h.state | Should -Be 'read'; @($h.areas.id) | Should -Be $WorkerPerfHealthAreas
        @($h.areas.grade) | Should -Be @('ok', 'check', 'ok', 'ok', 'act', 'act', 'ok', 'ok', 'check', 'check', 'check')
        $h.summary.text | Should -Be '2 Bereiche zum Handeln, 4 zum Prüfen, 5 in Ordnung'; $h.unknownCount | Should -Be 2; @($h.changed).Count | Should -Be 0; $h.changedText | Should -Be ''
        # Literal angepasst (ZB-R24): der Titel nennt den Server
        $h.readAt | Should -BeLessOrEqual $D.meta.start; $h.durationMs | Should -Be 0; $h.title | Should -Be 'Zustand des Servers'; $h.headline | Should -Match '\d\d\.\d\d\.\d{4}'; $h.unknownText | Should -Match '2'
        $h.environmentText | Should -Match 'nicht persistent'; $h.eventsReachText | Should -Match '\d\d\.\d\d\.\d{4}'; ($h.areas | Where-Object id -eq 'events').intro | Should -Be $h.eventsReachText
        $apps = $h.areas | Where-Object id -eq 'apps'; @($apps.apps.key | Sort-Object) | Should -Be @('edge', 'office', 'teams'); @($apps.apps.state | Select-Object -Unique) | Should -Be @('installed')
        # Literal angepasst (Korrekturrunde 1 von Task 14c, ZB-R57): die Updates der WebView2-Runtime werden auch geprueft
        @($apps.checks | Where-Object grade -eq 'check').id | Should -Be @('apps.edgeWebView2Update', 'apps.edgeBackgroundMode', 'apps.teamsAutoUpdate'); ($apps.checks | Where-Object id -eq 'apps.edgeBackgroundMode').app | Should -Be 'edge'
        ($h.raw | Where-Object id -eq 'apps.office.updateUrl').free | Should -Be '\\fs01\office$\updates'; ($h.raw | Where-Object id -eq 'apps.edge.backgroundMode').label | Should -BeLike 'Microsoft Edge – *'
        ($h.raw | Where-Object id -eq 'maintenance.searchService').stateText | Should -BeLike 'trifft nicht zu*'
        # Literal angepasst (ZB-R54): die Treiberpruefung ist eine Faustregel
        $c = ($h.areas | Where-Object id -eq 'print').checks[0]; $c.id | Should -Be 'print.driversInSpooler'; $c.grade | Should -Be 'act'; $c.kind | Should -Be 'rule'; $c.source.url | Should -Match '^https://'
        foreach ($f in 'title', 'finding', 'meaning', 'kindLabel', 'value') { [string]$c.$f | Should -Not -BeNullOrEmpty -Because $f }; @($c.todo).Count | Should -BeGreaterThan 0
        # Literal angepasst (Task 14s und die Proben aus src/apps.json): 208 Rohwerte
        $h.grades.act.word | Should -Be 'Handeln'; $h.grades.na.word | Should -Be 'Trifft nicht zu'; @($h.raw).Count | Should -Be 209; $h.offsetMin | Should -Be $D.meta.offsetMin
        ($h.areas | Where-Object id -eq 'profile').countsText | Should -Be '1 zum Handeln'; ($h.areas | Where-Object id -eq 'size').countsText | Should -Be ''
        ($h.areas | Where-Object id -eq 'security').statusText | Should -Not -BeNullOrEmpty; ($h.areas | Where-Object id -eq 'size').statusText | Should -Be ''      # Sicherheitsprodukte: teilweise gelesen
    }
    It 'gibt die Legenden des Katalogs mit' {                                                         # Zusatz c (ZB-R49)
        $cat = Get-Content (Join-Path $PSScriptRoot '../src/health.de.json') -Raw | ConvertFrom-Json
        @($D.health.legends.PSObject.Properties.Name) | Should -Be @($cat.legends.PSObject.Properties.Name)
        $D.health.legends.'operation.powerPlan' | Should -Be $cat.legends.'operation.powerPlan'; $D.health.legends.'operation.powerPlan' | Should -Match 'Höchstleistung'
        ($D.health.raw | Where-Object id -eq 'operation.powerPlan').label | Should -Not -Match 'Höchstleistung'      # die Bezeichnung bleibt ein schlichter Name
        (Get-ReportData $R.Masked).health.legends.'operation.powerPlan' | Should -Be $D.health.legends.'operation.powerPlan'
    }
    It 'verweist beim Absturz des Druckdienstes auf die Treiberpruefung' {
        # Korrekturrunde 1 (ZB-R59): das ausgeschaltete Betriebsprotokoll zum Drucken traegt zu keinem Vorfall bei und wird nicht genannt
        $p = $D.incidents | Where-Object { $_.type -eq 'ereignis' -and $_.event.kind -eq 'print' }
        @($p.health) | Should -Be @('print.driversInSpooler')
        (@($D.health.areas.checks) | Where-Object id -eq 'print.operationalLogOff').grade | Should -Be 'check'
        @(($D.incidents | Where-Object lead -eq 'cpu').health) | Should -Be @('maintenance.tasksInWorkHours', 'apps.edgeBackgroundMode', 'apps.teamsAutoUpdate')
        @(($D.incidents | Where-Object lead -eq 'memory').health).Count | Should -Be 0                    # passt keine Pruefung, entfaellt der Abschnitt
        $all = @{}; foreach ($a in $D.health.areas) { foreach ($c in $a.checks) { $all[$c.id] = $c } }
        $order = @($D.health.areas | ForEach-Object { $_.checks } | ForEach-Object { $_.id })
        foreach ($i in @($D.incidents) + @($D.before.incidents)) {
            $i.PSObject.Properties.Name | Should -Contain 'health'
            foreach ($id in @($i.health)) { $all[$id].grade | Should -BeIn 'check', 'act'; ($all[$id].relates -contains $i.guide.situation -or @($i.event.patterns | ForEach-Object { 'pattern.' + $_.id } | Where-Object { $all[$id].relates -contains $_ }).Count -gt 0) | Should -BeTrue }
            # jede auffaellige Pruefung mit passendem Bezug, in der Reihenfolge der Bereiche und ihrer Pruefungen
            $want = @($i.guide.situation) + @($i.event.patterns | ForEach-Object { 'pattern.' + $_.id })
            $expected = @($order | Where-Object { @('check', 'act') -contains $all[$_].grade -and @($all[$_].relates | Where-Object { $want -contains $_ }).Count -gt 0 })
            @($i.health) | Should -Be $expected -Because "Vorfall $($i.id)"
        }
        @(@($D.incidents) + @($D.before.incidents) | Where-Object { @($_.health).Count -gt 0 }).Count | Should -BeGreaterThan 3
        $D.health.incidentNote | Should -Match 'beitragen'; $D.health.incidentNote | Should -Not -Match 'Ursache'
    }
    It 'liefert Kopiertexte je Pruefung und Bereich, mit und ohne Namen' {
        $a = $D.health.areas | Where-Object id -eq 'profile'; $c = $a.checks[0]; $c.id | Should -Be 'profile.containerFull'
        @($c.copy.named -split "`r`n" | Where-Object { $_.Length -gt 78 }).Count | Should -Be 0
        foreach ($part in $c.title, $c.finding, $c.todo[0].text, $c.source.title, 'Handeln') { ($c.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape($part)) }
        $c.copy.named | Should -Match 'SIM-VDA01'; $c.copy.anonymous | Should -Not -Match 'SIM-VDA01|user0\d\d|fs01'; $c.copy.anonymous | Should -Match 'Handeln'
        ($a.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape($c.title)); $a.copy.anonymous | Should -Not -Match 'SIM-VDA01'
        # Korrekturrunde 1: eine Faustregel ist die des Katalogs, die Quelle ihr Beleg (M7); ein teilweise gelesener Bereich sagt es (M3);
        # ohne aufgezaehlte Pruefung heissen alle in Ordnung (M4)
        $ruleCheck = ($D.health.areas | Where-Object id -eq 'print').checks[0]; $ruleCheck.kind | Should -Be 'rule'
        ($ruleCheck.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape("Faustregel des Katalogs; Beleg: $($ruleCheck.source.vendor), $($ruleCheck.source.title) (Stand "))
        $sec = $D.health.areas | Where-Object id -eq 'security'; ($sec.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape($sec.statusText))
        ($sec.copy.named -replace "`r`n\s*", ' ') | Should -Match ('Nicht prüfbare Prüfungen: ' + $sec.counts.unknown)
        $size = $D.health.areas | Where-Object id -eq 'size'; ($size.copy.named -replace "`r`n\s*", ' ') | Should -Match ('Alle zutreffenden Prüfungen in Ordnung: ' + $size.counts.ok)
    }
    It 'bildet jeden Schritt im Kopiertext vollstaendig und keine Zeile ueber 78 Zeichen' {          # Zusatz e
        $n = 0; $step = (Get-Content (Join-Path $PSScriptRoot '../src/health.de.json') -Raw | ConvertFrom-Json).copy.copyStep
        foreach ($a in $D.health.areas) {
            foreach ($text in @($a.copy.named, $a.copy.anonymous) + @($a.checks | ForEach-Object { $_.copy.named; $_.copy.anonymous })) {
                @($text -split "`r`n" | Where-Object { $_.Length -gt 78 }) | Should -BeNullOrEmpty -Because $a.id
            }
            foreach ($c in $a.checks) {
                $flat = $c.copy.named -replace "`r`n\s*", ' '
                for ($k = 0; $k -lt @($c.todo).Count; $k++) {
                    $s = $c.todo[$k]
                    foreach ($f in 'text', 'where', 'sign') { [string]$s.$f | Should -Not -BeNullOrEmpty -Because "$($c.id) Schritt $($k + 1) $f" }
                    $line = $step.Replace('{n}', [string]($k + 1)).Replace('{text}', $s.text).Replace('{where}', $s.where).Replace('{sign}', $s.sign) -replace '\s+', ' '
                    $flat | Should -Match ([regex]::Escape($line)) -Because "$($c.id) Schritt $($k + 1)"
                    $n++
                }
            }
        }
        $n | Should -BeGreaterThan 80; @($D.health.areas.checks).Count | Should -Be 80
    }
    It 'nennt im Kopiertext vor dem Befund einer nicht pruefbaren Pruefung den Wert, der nicht vorliegt' {   # Zusatz d
        $s = $D.health.areas | Where-Object id -eq 'security'; $c = $s.checks | Where-Object id -eq 'security.citrixExclusions'; $c.grade | Should -Be 'unknown'
        # Korrekturrunde 1: genannt wird der Wert, der nicht gelesen ist (die Ausnahmen fuer Prozesse), nicht der abgeleitete Fakt
        $c.cause | Should -Be 'security.defenderExclusionProcesses'; ($D.health.raw | Where-Object id -eq $c.cause).state | Should -Not -Be 'read'
        $label = ($D.health.raw | Where-Object id -eq $c.cause).label; $label | Should -Not -BeNullOrEmpty; $label | Should -Not -Match ' = '
        $label | Should -Not -Be ($D.health.raw | Where-Object id -eq 'security.citrixExclusionsMissing').label
        $c.finding | Should -Match '^Ein Wert, den die Prüfung braucht, liegt nicht vor'
        ($c.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape("$label`: $($c.finding)"))
        ($s.copy.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape("- $($c.title): Nicht prüfbar. $label`: $($c.finding)"))
        ($D.health.areas | Where-Object id -eq 'profile').copy.named -replace "`r`n\s*", ' ' | Should -Match ([regex]::Escape('Handeln. Ein Profilcontainer'))     # ein gelesener Wert steht nicht davor
    }
    It 'maskiert das Zustandsbild und leert freien Servertext' {   # Review Focus 4
        $m = (Get-ReportData $R.Masked).health; $json = $m | ConvertTo-Json -Depth 12
        foreach ($n in 'user0\d\d', 'SIM-VDA01', 'CONTOSO', 'fs01', 'ddc0\d', 'wem01', 'zeit01', 'defsig', 'office\$', '10\.20\.0\.\d\d', 'fd00:20::10', 'Inventarlauf', 'inventar\.exe', 'prn01', 'USERNAME') { $json | Should -Not -Match $n -Because $n }
        ($m.raw | Where-Object id -eq 'apps.office.updateUrl').free | Should -Be ''; ($m.areas | Where-Object id -eq 'apps').apps[0].label | Should -Be ($D.health.areas | Where-Object id -eq 'apps').apps[0].label     # die Bezeichnung einer Anwendung bleibt
        @($m.areas.grade) | Should -Be @($D.health.areas.grade); $m.areas[0].checks[0].copy.anonymous | Should -BeNullOrEmpty; $m.areas[0].checks[0].copy.named | Should -Not -BeNullOrEmpty
        ($m.raw | Where-Object id -eq 'maintenance.tasks').items[0].free | Should -Be ''; (($D.health.raw | Where-Object id -eq 'maintenance.tasks').items.free -join ' ') | Should -Match 'Inventarlauf'
        ($m.raw | Where-Object id -eq 'vda.controllers').items[0].text | Should -Match 'Server \d\d'; ($m.raw | Where-Object id -eq 'network.dnsServers').items[2].text | Should -Match 'Adresse 03'
        # die Kopiertexte des maskierten Berichts: umbrochen, nachdem die Namen ersetzt sind
        foreach ($a in $m.areas) { foreach ($t in @($a.copy.named) + @($a.checks | ForEach-Object { $_.copy.named })) { @($t -split "`r`n" | Where-Object { $_.Length -gt 78 }) | Should -BeNullOrEmpty } }
        (($m.areas | Where-Object id -eq 'profile').checks[0].copy.named -split "`r`n")[0] | Should -Match 'Server 01'
        @((Get-ReportData $R.Masked).incidents | Where-Object { @($_.health).Count -gt 0 }).Count | Should -Be @($D.incidents | Where-Object { @($_.health).Count -gt 0 }).Count
    }
    It 'sagt bei einer Aufzeichnung von vor dem Zustandsbild nicht erfasst' {   # Review Focus 2
        $old = Copy-SimRun $R.Run (Join-Path $TestDrive 'old') @('health.json'); $f = Join-Path $TestDrive 'old.html'
        [void](& $ReportScript -Path $old -OutFile $f -RoleFile $RoleFile 6>$null); $o = Get-ReportData $f
        # Literal angepasst (ZB-R24): der Titel nennt den Server
        $o.health.state | Should -Be 'notRecorded'; $o.health.text | Should -Be 'Zustandsbild nicht erfasst.'; $o.health.title | Should -Be 'Zustand des Servers'; @($o.health.areas).Count | Should -Be 0
        @($o.skipped.id) | Should -Not -Contain 'Zustand'; @($o.incidents | Where-Object { @($_.health).Count -gt 0 }).Count | Should -Be 0; @($o.incidents).Count | Should -Be @($D.incidents).Count
    }
    It 'nennt eine geaenderte Schwelle und bricht bei einem fehlerhaften Katalog mit Pruefung und Feld ab' {
        $j = Get-Content (Join-Path $PSScriptRoot '../src/health.de.json') -Raw | ConvertFrom-Json; $j.thresholds.containerUsedHardPct.value = 99
        $alt = Join-Path $TestDrive 'h.json'; [IO.File]::WriteAllText($alt, ($j | ConvertTo-Json -Depth 12)); $f = Join-Path $TestDrive 'alt.html'
        [void](& $ReportScript -Path $R.Run -OutFile $f -RoleFile $RoleFile -HealthFile $alt 6>$null); $a = (Get-ReportData $f).health
        @($a.changed.id) | Should -Be @('containerUsedHardPct'); $a.changed[0].value | Should -Be 99; $a.changed[0].default | Should -Be 95; $a.changedText | Should -Match '99'
        (($a.areas | Where-Object id -eq 'profile').checks | Where-Object id -eq 'profile.containerFull').grade | Should -Be 'check'           # 96 % liegt unter 99 %
        $j.checks[0].PSObject.Properties.Remove('source'); [IO.File]::WriteAllText($alt, ($j | ConvertTo-Json -Depth 12))
        { & $ReportScript -Path $R.Run -OutFile $f -RoleFile $RoleFile -HealthFile $alt 6>$null } | Should -Throw "*Pruefung 'size.commitHeadroom'*Feld 'source'*"
        # vor dem Lesen der Aufzeichnung
        $said = New-Object System.Collections.Generic.List[string]
        try { & $ReportScript -Path $R.Run -OutFile (Join-Path $TestDrive 'h2.html') -RoleFile $RoleFile -HealthFile $alt 6>&1 | ForEach-Object { $said.Add([string]$_) } } catch { }
        ($said -join "`n") | Should -Not -Match 'Lese Aufzeichnung'; Test-Path (Join-Path $TestDrive 'h2.html') | Should -BeFalse
    }
    It 'liest die Anwendungsliste auch fuer das Zustandsbild und bricht mit der Meldung seines Lesers ab' {
        # eine Probe, die nur der Leser des Zustandsbilds prueft: die Liste des gefuehrten Berichts ist in Ordnung
        $j = Get-Content (Join-Path $PSScriptRoot '../src/apps.json') -Raw | ConvertFrom-Json; $j.apps[0].probes[0].kind = 'xyz'
        $bad = Join-Path $TestDrive 'apps-probe.json'; [IO.File]::WriteAllText($bad, ($j | ConvertTo-Json -Depth 8))
        { & $ReportScript -Path $R.Run -OutFile (Join-Path $TestDrive 'p.html') -RoleFile $RoleFile -AppsFile $bad 6>$null } |
            Should -Throw "Anwendungsliste '*apps-probe.json': Anwendung 'edge': Probe '*': Feld 'kind' nennt die unbekannte Leseart 'xyz'*"
        $said = New-Object System.Collections.Generic.List[string]
        try { & $ReportScript -Path $R.Run -OutFile (Join-Path $TestDrive 'p.html') -RoleFile $RoleFile -AppsFile $bad 6>&1 | ForEach-Object { $said.Add([string]$_) } } catch { }
        ($said -join "`n") | Should -Not -Match 'Lese Aufzeichnung'; Test-Path (Join-Path $TestDrive 'p.html') | Should -BeFalse
        # die Kopie apps.json in der Aufzeichnung wird nicht gelesen
        $run = Copy-SimRun $R.Run (Join-Path $TestDrive 'appscopy'); [IO.File]::WriteAllText((Join-Path $run 'apps.json'), '{ kaputt')
        $f = Join-Path $TestDrive 'appscopy.html'; [void](& $ReportScript -Path $run -OutFile $f -RoleFile $RoleFile 6>$null)
        @((Get-ReportData $f).health.areas.grade) | Should -Be @($D.health.areas.grade)
    }
}
Describe 'Abschlussrunde Teil B' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '../src/WorkerPerf.Events.ps1'); . (Join-Path $PSScriptRoot '../src/WorkerPerf.Findings.ps1')
        $script:ReportScript = Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1'; $script:Roles = Join-Path $TestDrive 'r/roles.sim.json'
        $script:Texts = Read-WorkerPerfTexts (Join-Path $PSScriptRoot '../src/texts.de.json')
        function Set-MetaText([string]$Run, [scriptblock]$Change) { $f = Join-Path $Run 'meta.json'; [IO.File]::WriteAllText($f, (& $Change ([IO.File]::ReadAllText($f)))) }
    }
    It 'zaehlt in einer Aufzeichnung ohne Ereignisprotokolle keine Abstuerze als 0' {                 # final review I2
        # a capture from before the events were recorded: no events files, no source events.<log>
        $old = Copy-SimRun $R.Run (Join-Path $TestDrive 'old') @('events.csv', 'events_before.csv')
        Set-MetaText $old { param($t) $t -replace '"events\.[^"]+"\s*:\s*\{[^{}]*\}\s*,?\s*', '' -replace ',(\s*\})', '$1' }
        $file = Join-Path $TestDrive 'report-old.html'
        [void](& $ReportScript -Path $old -OutFile $file -RoleFile $Roles 6>$null)
        $O = Get-ReportData $file
        @($O.unrecorded).Count | Should -Be 1; $O.unrecorded[0].id | Should -Be 'Ereignisse'; $O.unrecorded[0].text | Should -Be $Texts['unrecorded.text.Ereignisse']
        @($O.unrecorded[0].places) | Should -Be @('events', 'sessions.events', 'incidents.events'); @($O.skipped).Count | Should -Be 0
        $O.lagebild.kpis.events | Should -Be 0
        $O.lagebild.sentence | Should -Not -Match 'Absturz'; $O.lagebild.sentence | Should -Match 'Nicht gemessen: Ereignisse\.$'
        @($O.lagebild.hints | Where-Object { $_ -match 'Skip' }).Count | Should -Be 0
        ($O.copyAll.named -replace "`r`n", ' ') | Should -Match 'Nicht gemessen: Ereignisse\.'
        # the capture with its logs: a measured count, nothing unrecorded
        @($D.unrecorded).Count | Should -Be 0; $D.lagebild.sentence | Should -Match 'Absturz oder Fehler \(4\), Platzmangel auf dem Cache-Laufwerk \(1\)'  # Aussage geaendert (Schreibcache 2b)      # final residuals, item 1: the count in brackets
    }
    It 'nennt unter dem Lagebild ein Ereignisprotokoll, das nicht gelesen werden konnte oder Ereignisse verlor' {   # final review I2
        $run = Copy-SimRun $R.Run (Join-Path $TestDrive 'failedlog')
        Set-MetaText $run { param($t) ($t -replace '("events\.system"\s*:\s*\{)', '$1 "ReadFailed": true,') -replace '"EventReadCounts"\s*:\s*\{\s*\}', '"EventReadCounts": { "application": { "SkippedRecords": 0, "UnformattedMessages": 0, "DroppedEvents": 40 } }' }
        $file = Join-Path $TestDrive 'report-failedlog.html'
        [void](& $ReportScript -Path $run -OutFile $file -RoleFile $Roles 6>$null)
        $F = Get-ReportData $file
        $want = [string]::Format($Texts['hint.eventsIncomplete'], ($Texts['source.events.system'] + ', ' + $Texts['source.events.application']))
        @($F.lagebild.hints) | Should -Contain $want
        ($F.copyAll.named -replace "`r`n\s*", ' ') | Should -Match ([regex]::Escape($want))
        @($D.lagebild.hints).Count | Should -Be 0
    }
    It 'berechnet die Fakten je Vorfall einmal und nennt bei einer Messung ueber Mitternacht beide Tage' {   # final review M3, M7
        # the capture as one that starts at 23:30 server time: every time stamp the same instant in another offset
        $night = Copy-SimRun $R.Run (Join-Path $TestDrive 'night')
        $first = [DateTimeOffset]::Parse((Get-Content (Join-Path $night 'ticks.csv') -TotalCount 2)[1].Split(',')[1], [cultureinfo]::InvariantCulture)
        $minutes = ((23 * 60 + 30) - ($first.UtcDateTime.Hour * 60 + $first.UtcDateTime.Minute) + 2880) % 1440; if ($minutes -ge 720) { $minutes -= 1440 }
        $offset = [TimeSpan]::FromMinutes($minutes)
        $stamp = New-Object System.Text.RegularExpressions.Regex '\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?([+-]\d\d:\d\d|Z)'
        foreach ($f in Get-ChildItem -LiteralPath $night -File) {
            $text = [IO.File]::ReadAllText($f.FullName)
            $text = $stamp.Replace($text, { param($m) [DateTimeOffset]::Parse($m.Value, [cultureinfo]::InvariantCulture).ToOffset($offset).ToString('yyyy-MM-ddTHH:mm:ss.fffffffzzz', [cultureinfo]::InvariantCulture) })
            [IO.File]::WriteAllText($f.FullName, $text)
        }
        $file = Join-Path $TestDrive 'report-night.html'
        $global:WpFactsCalls = 0
        $bp = Set-PSBreakpoint -Command 'Get-WorkerPerfGuidanceFacts' -Action { $global:WpFactsCalls++ }
        try { [void](& $ReportScript -Path $night -OutFile $file -RoleFile $Roles 6>$null) } finally { Remove-PSBreakpoint -Breakpoint $bp }
        $N = Get-ReportData $file
        # once per incident of the capture and of the days before it
        $global:WpFactsCalls | Should -Be (@($N.incidents).Count + @($N.before.incidents).Count)
        $N.meta.offsetMin | Should -Be $minutes
        $day1 = Format-WorkerPerfEventDate ([long]$N.meta.start) $minutes; $day2 = Format-WorkerPerfEventDate ([long]$N.meta.end) $minutes
        $day1 | Should -Not -Be $day2
        $lines = @($N.copyAll.named -split "`r`n")
        ($lines[0..1] -join ' ') | Should -Match ("am {0}, 23:30 bis {1} 00:30 Uhr" -f [regex]::Escape($day1), [regex]::Escape($day2))
        # the incidents after midnight with their date, those before it without
        $after = @($N.incidents | Where-Object { -not $_.chronic -and (Format-WorkerPerfEventDate ([long]$_.start) $minutes) -eq $day2 })
        $before = @($N.incidents | Where-Object { -not $_.chronic -and (Format-WorkerPerfEventDate ([long]$_.start) $minutes) -eq $day1 })
        $after.Count | Should -BeGreaterThan 0; $before.Count | Should -BeGreaterThan 0
        $joined = $N.copyAll.named -replace "`r`n +", ' '
        foreach ($i in $after) { $joined | Should -Match ("(?m)^- {0} {1}" -f [regex]::Escape($day2), (Format-WorkerPerfClock ([long]$i.start) $minutes).Substring(0, 5)) -Because "Vorfall $($i.id)" }
        foreach ($i in $before) { $joined | Should -Match ("(?m)^- {0}" -f (Format-WorkerPerfClock ([long]$i.start) $minutes).Substring(0, 5)) -Because "Vorfall $($i.id)" }
        # the copy texts of the incidents are those of the capture as it is, apart from times and dates
        @($N.incidents).Count | Should -Be @($D.incidents).Count
    }
    It 'beschreibt die Skripte ohne alte Bezeichnungen' {                                              # parked: English synopses
        foreach ($s in 'Start-WorkerPerfCapture.ps1', 'New-WorkerPerfReport.ps1') {
            $help = Get-Help (Join-Path $PSScriptRoot "../src/$s")
            ([string]$help.Synopsis) | Should -Not -Match 'terminal server worker|format 2' -Because $s
        }
        ([string](Get-Help (Join-Path $PSScriptRoot '../src/New-WorkerPerfReport.ps1')).Synopsis) | Should -Match "format $script:WorkerPerfFormatVersion\b"
    }
    It 'nennt im README die Kosten der Fassung ohne Namen und die Grenze eines Zeitraums bei Laufwerken und Freigaben' {   # P3-R81, P3-R73
        $readme = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../README.md')) -replace '\s+', ' '
        $readme | Should -Match 'liest die Auswertung die Namen der ganzen Aufzeichnung ein zweites Mal'
        $readme | Should -Match 'etwa eine Sekunde je Stunde Aufzeichnung'
        $readme | Should -Match 'Bekannte Grenze: Bei Laufwerken und Freigaben zählt ein gewählter Zeitraum auch Messpunkte mit'
    }
    It 'enthaelt in der Seite keine Konstante und keine Funktion, die nirgends benutzt wird' {           # final review M8
        $page = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../src/report-template.html'))
        $script = $page.Substring($page.IndexOf('<script>'))
        $names = @([regex]::Matches($script, '(?m)^(?:const|let|function)\s+([A-Za-z_$][\w$]*)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        $names.Count | Should -BeGreaterThan 100
        @($names | Where-Object { [regex]::Matches($script, '(?<![\w$]|(?<!\.\.)\.)' + [regex]::Escape($_) + '(?![\w$])').Count -lt 2 }) | Should -BeNullOrEmpty
    }
}
Describe 'Einordnung im Bericht' {
    It 'ordnet die Vorfaelle der simulierten Stunde ein' {
        $d = Get-ReportData $R.Report
        $cpu = $d.incidents | Where-Object lead -eq 'cpu'; $cpu.classes[0].id | Should -Be 'app'; $cpu.classLine | Should -Match '^Einordnung: Anwendung'
        ($d.incidents | Where-Object lead -eq 'memory').classes[0].id | Should -Be 'mem.app'
        ($d.incidents | Where-Object { $_.type -eq 'ohne-engpass' } | Select-Object -First 1).classLine | Should -Be ''
        @($d.host.coreMax).Count | Should -Be $d.meta.ticks; $d.sizing.coreBusyPct | Should -Be 90; $d.sizing.measured.coreMax | Should -BeTrue
        @($d.host.coreBusy).Count | Should -Be $d.meta.ticks; @($d.host.pagesOut).Count | Should -Be $d.meta.ticks
        $d.sizing.coreBusyNow | Should -Be 90; $d.sizing.catalogueVersion | Should -Be $Sz.Version; ($d.sizing.signals | Where-Object id -eq 'cpu.perf').label | Should -Be 'Leistungsanteil'
        $ev = $d.incidents | Where-Object type -eq 'ereignis' | Select-Object -First 1; @($ev.classes).Count | Should -Be 0; $ev.classLine | Should -Be ''      # ein Ereignisvorfall hat keine Einordnung
        # nur die Quellen, die eine Klasse der Berichtsdaten oder ein Signal nennt
        @($d.sizing.sources.id) | Should -Contain 'SZ-35'; @($d.sizing.sources.id) | Should -Not -Contain 'SZ-21'; ($d.sizing.sources | Where-Object id -eq 'SZ-35').url | Should -Match '^https://learn.microsoft.com/'
    }
    It 'zeigt dieselben Klassen wie die Auswertung des Groessenberichts' {
        $a = Get-WorkerPerfRunAnalysis -Path $Causes -Thresholds $Th -Roles $SimRoles -Sizing $Sz; $d = Get-ReportData $CausesReport
        @($a.Incidents).Count | Should -BeGreaterThan 6
        foreach ($inc in $a.Incidents) { @(($d.incidents | Where-Object id -eq $inc.Id).classes | ForEach-Object { $_.id }) | Should -Be @($inc.Classes | ForEach-Object { $_.Id }) -Because "Vorfall $($inc.Id)" }
    }
    It 'reiht den Schritt des VMware-Hosts vorne in die Anleitung ein und nennt die Einordnung im Kopiertext' {
        $h = (Get-ReportData $CausesReport).incidents | Where-Object { $_.classes.id -contains 'host' }
        $h.guide.checks[0].text | Should -Match 'VMware-Host'; $h.guide.conditions | Should -Contain 'class.host'
        ($h.copy.named -join "`n") | Should -Match 'Einordnung: VMware-Host'; ($h.copy.anonymous -join "`n") | Should -Match 'Einordnung: VMware-Host'
        $s = (Get-ReportData $CausesReport).incidents | Where-Object { $_.classes.id -contains 'singlecore' }
        $s.guide.checks[0].text | Should -Match 'nur einen Kern'; $s.classes[0].reason | Should -Match 'simcalc\.exe'
    }
    It 'entsteht an einer aelteren Aufzeichnung und sagt, was nicht gemessen ist' {                  # Review Focus 2
        $d = Get-ReportData (New-ReportOf (New-OldCaptureCopy $Causes (Join-Path $TestDrive 'old')))
        $d.sizing.measured.coreMax | Should -BeFalse; $d.sizing.coreBusyPct | Should -BeNullOrEmpty
        $d.cache.measured | Should -BeFalse; $d.cache.totalGB | Should -BeNullOrEmpty; @($d.quality.sources | Where-Object { $_.id -eq 'mcs.cache' }).Count | Should -Be 0
        @($d.incidents | Where-Object { $_.classes.id -contains 'undecidable' })[0].unchecked[0].text | Should -Match 'Stärkster|stärkster'
    }
    It 'lehnt einen fehlerhaften Katalog der Groesse vor dem Lesen ab' { { & $ReportScript -Path $Causes -SizingFile (New-BadSizing) 6>$null } | Should -Throw '*sizing*' }
}
