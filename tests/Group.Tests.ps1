BeforeAll {
    foreach ($f in 'Common', 'EventConfig', 'Events', 'Load', 'Findings', 'Guidance', 'Sizing', 'Health', 'Mask', 'Page', 'Group') { . (Join-Path $PSScriptRoot "../src/WorkerPerf.$f.ps1") }
    . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    $script:Src = Join-Path $PSScriptRoot '../src'
    $script:Set = Read-WorkerPerfGroupSettings (Join-Path $Src 'thresholds.json')
    $script:Texts = Read-WorkerPerfTexts (Join-Path $Src 'texts.de.json'); $own = Read-WorkerPerfTexts (Join-Path $Src 'compare.de.json'); foreach ($k in $own.Keys) { $Texts[$k] = $own[$k] }
    $script:EvCfg = Read-WorkerPerfEventConfig (Join-Path $Src 'events.json')
    $script:T0 = ([DateTimeOffset]'2026-03-02T09:00:00+01:00').ToUnixTimeMilliseconds()
    function Ms([double]$Minutes) { [long]($T0 + $Minutes * 60000) }
    # eine Aufzeichnung nur mit Kopf und Takten: Spannen in Minuten nach 09:00 Uhr (+01:00)
    function New-Run([string]$Dir, [string]$Server, [object[]]$Spans, [string]$Offset = '+01:00', [string]$Folder = '', [string]$Extra = '') {
        $o = [DateTimeOffset]::Parse("2026-01-01T00:00:00$Offset").Offset
        $at = { param($m) [DateTimeOffset]::FromUnixTimeMilliseconds((Ms $m)).ToOffset($o).ToString("yyyy-MM-ddTHH:mm:ss.fffffffzzz") }
        if (-not $Folder) { $Folder = $Server + '_' + [DateTimeOffset]::FromUnixTimeMilliseconds((Ms $Spans[0][0])).ToOffset($o).ToString('yyyyMMdd-HHmmss') }
        $d = Join-Path $Dir $Folder; [void](New-Item -ItemType Directory -Path $d -Force)
        [IO.File]::WriteAllText((Join-Path $d 'meta.json'), '{"SchemaVersion":3,"Computer":"' + $Server + '","StartTime":"' + (& $at $Spans[0][0]) + '"' + $Extra + '}')
        $lines = New-Object System.Collections.Generic.List[string]; $lines.Add('T,Timestamp,ElapsedSec'); $n = 0
        foreach ($s in $Spans) { for ($m = [double]$s[0]; $m -le [double]$s[1]; $m += 0.5) { $lines.Add("$n,$(& $at $m),30"); $n++ } }
        [IO.File]::WriteAllLines((Join-Path $d 'ticks.csv'), $lines); $d
    }
    function Get-Runs([string]$Dir) { @(Find-WorkerPerfGroupRuns -Path $Dir -GapMs $Set.GapMs) }
    function Get-Period([string]$Dir, [hashtable]$X = @{}) { Get-WorkerPerfGroupPeriod -Runs @(Get-Runs $Dir | Where-Object { $_.Reason -eq '' }) -Settings $Set @X }
    function Show-Spans($List) { @($List | ForEach-Object { '{0:0.#}-{1:0.#}' -f (($_.FromMs - $T0) / 60000), (($_.ToMs - $T0) / 60000) }) -join ' ' }
    function New-Dir { $d = Join-Path $TestDrive ([Guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory -Path $d); $d }
}

Describe 'Einstellungen des Vergleichs' {
    It 'liest den Block group und nimmt fuer Fehlendes die Vorgaben' {
        $Set.TogetherMs | Should -Be 30000; $Set.GapMs | Should -Be 60000; $Set.ShortMs | Should -Be 600000; $Set.ClockMs | Should -Be 120000; $Set.DayMs | Should -Be 300000; $Set.DistancePct | Should -Be 10
        $f = Join-Path $TestDrive 'g.json'; [IO.File]::WriteAllText($f, '{"thresholds":[],"group":{"togetherSeconds":45,"gapSeconds":null}}')
        $s = Read-WorkerPerfGroupSettings $f; $s.TogetherMs | Should -Be 45000; $s.GapMs | Should -Be 60000
    }
    It 'bricht bei einem falschen Wert ab und nennt das Feld' -ForEach @(@{ V = '0' }, @{ V = '-1' }, @{ V = '"x"' }, @{ V = '[1]' }) {
        $f = Join-Path $TestDrive 'g.json'; [IO.File]::WriteAllText($f, '{"thresholds":[],"group":{"gapSeconds":' + $V + '}}')
        { Read-WorkerPerfGroupSettings $f } | Should -Throw '*gapSeconds*'
    }
}

Describe 'Aufzeichnungen eines Ordners' {
    It 'findet sie im Ordner und eine Ebene tiefer, nicht darunter, und ordnet sie nach Beginn' {
        $d = New-Dir; [void](New-Run $d 'VDA02' @(, @(30, 60))); [void](New-Run (Join-Path $d 'erster') 'VDA01' @(, @(0, 60))); [void](New-Run (Join-Path $d 'a/b') 'VDA03' @(, @(0, 60)))
        [void](New-Item -ItemType Directory (Join-Path $d 'Notizen')); 'x' | Set-Content (Join-Path $d 'liste.txt')
        (Get-Runs $d | ForEach-Object Server) -join ' ' | Should -Be 'VDA01 VDA02'
    }
    It 'nimmt den Servernamen aus meta.json, nicht den des Ordners, ohne Gross- und Kleinschreibung' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60)) -Folder 'Montag'); [void](New-Run $d 'vda01' @(, @(90, 120)) -Folder 'VDA02_20260302-103000')
        $p = Get-Period $d; $p.Servers.Count | Should -Be 1; $p.Pieces.Count | Should -Be 2
    }
    It 'laesst Schnelllauf, beschaedigten Kopf und fehlende Messung aus und nennt den Grund' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA02' @(, @(0, 60)) -Extra ',"HealthOnly":true')
        $bad = New-Run $d 'VDA03' @(, @(0, 60)); [IO.File]::WriteAllText((Join-Path $bad 'meta.json'), '{"Comp')
        $none = New-Run $d 'VDA04' @(, @(0, 60)); [IO.File]::WriteAllText((Join-Path $none 'ticks.csv'), "T,Timestamp,ElapsedSec`n")
        $nameless = New-Run $d 'VDA05' @(, @(0, 60)); Remove-Item (Join-Path $nameless 'meta.json')
        $r = @{}; Get-Runs $d | ForEach-Object { $r[$_.Folder.Substring(0, 5)] = $_.Reason }
        $r['VDA01'] | Should -Be ''; $r['VDA02'] | Should -Be 'quick'; $r['VDA03'] | Should -Be 'meta'; $r['VDA04'] | Should -Be 'ticks'; $r['VDA05'] | Should -Be 'meta'
    }
    It 'liest den Kopf auch aus der Zwischendatei' {
        $d = New-Dir; $x = New-Run $d 'VDA01' @(, @(0, 60)); Move-Item (Join-Path $x 'meta.json') (Join-Path $x 'meta.json.tmp'); @(Get-Runs $d)[0].Server | Should -Be 'VDA01'
    }
}

Describe 'Der Zeitraum' {
    It 'nimmt von einem Server die ganze gemessene Zeit und laesst Luecken ueber einer Minute aus' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(@(0, 60), @(61, 90), @(95, 120))); [void](New-Run $d 'VDA01' @(, @(200, 260)))
        $p = Get-Period $d; Show-Spans $p.Segments | Should -Be '0-90 95-120 200-260'; @($p.Pieces | ForEach-Object Segment) | Should -Be 0, 1, 2
    }
    It 'nimmt von mehreren Servern nur die Zeit, die auf allen gemessen ist' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 120))); [void](New-Run $d 'VDA02' @(, @(30, 200))); [void](New-Run $d 'VDA03' @(@(10, 50), @(60, 90)))
        $p = Get-Period $d; Show-Spans $p.Segments | Should -Be '30-50 60-90'; $p.Pieces.Count | Should -Be 6
        @($p.Servers | ForEach-Object Name) -join ' ' | Should -Be 'VDA01 VDA02 VDA03'
    }
    It 'fuegt erst die Aufzeichnungen eines Servers zusammen und vergleicht dann' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 40))); [void](New-Run $d 'VDA01' @(, @(41, 90))); [void](New-Run $d 'VDA02' @(, @(20, 60)))
        $p = Get-Period $d; Show-Spans $p.Segments | Should -Be '20-60'; Show-Spans @($p.Pieces | Where-Object { $_.Server -eq 0 }) | Should -Be '20-40 41-60'
    }
    It 'zaehlt doppelt gemessene Zeit eines Servers einmal, eine Kopie gar nicht' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA01' @(, @(30, 90))); [void](New-Run $d 'VDA01' @(, @(0, 60)) -Folder 'Kopie')
        $p = Get-Period $d; $p.Pieces.Count | Should -Be 2; $p.Pieces[1].FromMs | Should -Be ($p.Pieces[0].ToMs + 1); $p.Pieces[1].ToMs | Should -Be (Ms 90)
    }
    It 'vergleicht in UTC: andere Zeitzone, gleiche Zeit' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA02' @(, @(30, 90)) -Offset '-05:00')
        Show-Spans (Get-Period $d).Segments | Should -Be '30-60'
        { Get-Period $d @{ From = [datetime]'2026-03-02 09:40' } } | Should -Throw '*verschiedene Ortszeiten*'
    }
    It 'misst eine Luecke am Takt der Aufzeichnung' {
        $d = New-Dir; $x = New-Run $d 'VDA01' @(, @(0, 60)) -Extra ',"FastIntervalSeconds":60'; $f = Join-Path $x 'ticks.csv'
        $n = 0; $l = @(Get-Content $f | Where-Object { $n++; $n -eq 1 -or ($n % 4) -eq 2 }); [IO.File]::WriteAllLines($f, [string[]]$l)     # ein Takt alle 2 Minuten: einer von zweien fehlt
        Show-Spans (Get-Period $d).Segments | Should -Be '0-60'
    }
    It 'teilt an der Umstellung der Uhr, ohne den Abschnitt zu trennen' {
        $d = New-Dir; $x = New-Run $d 'VDA01' @(, @(0, 60)); $f = Join-Path $x 'ticks.csv'
        $n = 0; $l = @(Get-Content $f | ForEach-Object { if ($n++ -gt 60) { $c = $_.Split(','); $c[1] = [DateTimeOffset]::Parse($c[1]).ToOffset([TimeSpan]::Zero).ToString('yyyy-MM-ddTHH:mm:ss.fffffffzzz'); $c -join ',' } else { $_ } }); [IO.File]::WriteAllLines($f, [string[]]$l)
        $p = Get-Period $d; Show-Spans $p.Segments | Should -Be '0-60'; $p.Pieces.Count | Should -Be 2
        @($p.Pieces | ForEach-Object { Get-WorkerPerfGroupOffset $_.Run $_.FromMs }) | Should -Be 60, 0
    }
    It 'begrenzt mit -From und -To in der Ortszeit' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA02' @(, @(10, 90)))
        Show-Spans (Get-Period $d @{ From = [datetime]'2026-03-02 09:20'; To = [datetime]'2026-03-02 09:45' }).Segments | Should -Be '20-45'
        (Get-Period $d @{ From = [datetime]'2026-03-03 09:20' }).Segments.Count | Should -Be 0
    }
    It 'hat ohne Ueberschneidung keinen Abschnitt, auch nicht bei weniger als einer Minute' {
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA02' @(, @(59.5, 90)))
        $p = Get-Period $d; $p.Segments.Count | Should -Be 0; $p.Servers[1].FromMs | Should -Be (Ms 59.5)
    }
}

Describe 'Merkmale eines Vorfalls' {
    BeforeAll {
        function New-Inc([hashtable]$X) {
            $i = [ordered]@{ signals = @(); endpoints = @(); event = $null; scanActive = $false; security = [ordered]@{ products = @([ordered]@{ label = 'Microsoft Defender' }, [ordered]@{ label = 'AppLocker' }) }; main = $null }
            foreach ($k in $X.Keys) { $i[$k] = $X[$k] }; $i
        }
        function New-Ev([hashtable]$X) {
            $e = [ordered]@{ kind = 'crash'; key = 'A.EXE'; group = 'app'; count = 1; sameModule = $true; modules = @([ordered]@{ name = 'x.dll' }); codes = @([ordered]@{ code = '0xc0000005' }); app = 'A.EXE'; service = ''; driver = ''; cache = $null }
            foreach ($k in $X.Keys) { $e[$k] = $X[$k] }; $e
        }
        $script:Dat = [ordered]@{ volumes = @([ordered]@{ name = 'HV1'; kind = 'profile'; backing = '\\FS01\profile$\S-1_u\p.vhdx' }); probes = @([ordered]@{ name = 'Oracle'; host = 'ora01'; port = 1521 }) }
        function Get-Keys([hashtable]$X) { @(Get-WorkerPerfGroupFeatures -Incident (New-Inc $X) -Data $Dat -ProbeWarn 50 -Texts $Texts -EventConfig $EvCfg | ForEach-Object { $_.Class + ':' + $_.Key + ' ' + $_.Value }) }
    }
    It 'nennt die langsame Freigabe, auch die eines Profilcontainers, mit ihrer Spitze' {
        Get-Keys @{ signals = @([ordered]@{ id = 'smb.latency'; resource = 'share'; instance = '\\fs01\Daten'; peak = 82.4 }, [ordered]@{ id = 'smb.latency'; resource = 'share'; instance = '\\fs01\Daten'; peak = 90 }) } | Should -Be 'target:share|\\fs01\daten 90 ms'
        Get-Keys @{ signals = @([ordered]@{ id = 'disk.latency'; resource = 'profile'; instance = 'HV1'; peak = 46 }) } | Should -Be 'target:share|\\fs01\profile$ 46 ms'
        Get-Keys @{ signals = @([ordered]@{ id = 'disk.latency'; resource = 'disk'; instance = 'D:'; peak = 46 }) } | Should -BeNullOrEmpty
    }
    It 'nennt eine Gegenstelle nur ueber der Schwelle oder bei Verbindungsfehler' {
        Get-Keys @{ endpoints = @([ordered]@{ name = 'Oracle'; maxMs = 49.9; failed = $false }) } | Should -BeNullOrEmpty
        Get-Keys @{ endpoints = @([ordered]@{ name = 'Oracle'; maxMs = 348; failed = $false }) } | Should -Be 'target:endpoint|ora01:1521 348 ms'
        Get-Keys @{ endpoints = @([ordered]@{ name = 'Oracle'; maxMs = $null; failed = $true }) } | Should -Be 'target:endpoint|ora01:1521 Verbindungsfehler'
    }
    It 'nennt entzogene CPU-Zeit, Virenscan und Hauptverursacher' {
        Get-Keys @{ signals = @([ordered]@{ id = 'cpu.steal'; resource = 'cpu'; instance = ''; peak = 18; unit = '%' }) } | Should -Be 'pattern:steal| 18 %'
        Get-Keys @{ scanActive = $true } | Should -Be 'pattern:scan| '
        Get-Keys @{ main = [ordered]@{ app = 'EXCEL.EXE'; resource = 'cpu'; sharePct = 48.3 } } | Should -Be 'program:program|excel.exe|cpu 48 %'
    }
    It 'nennt bei Ereignissen Anwendung, Modul, Dienst, Treiber und Cache-Laufwerk' {
        Get-Keys @{ event = (New-Ev @{ count = 3 }) } | Should -Be ("pattern:crash|a.exe|x.dll 3$([char]0xD7), 0xc0000005", "pattern:module|x.dll 3$([char]0xD7)")
        Get-Keys @{ event = (New-Ev @{ modules = @([ordered]@{ name = 'ntdll.dll' }) }) } | Should -Be 'pattern:crash|a.exe|ntdll.dll 0xc0000005'      # ein Modul von Windows verbindet nichts
        Get-Keys @{ event = (New-Ev @{ kind = 'service'; service = 'Spooler'; modules = @(); sameModule = $false }) } | Should -Be 'pattern:service|spooler '
        Get-Keys @{ event = (New-Ev @{ kind = 'print'; key = 'HP PCL 6'; driver = 'HP PCL 6'; modules = @(); sameModule = $false }) } | Should -Be ('pattern:print|hp pcl 6 ', 'pattern:driver|hp pcl 6 ')
        Get-Keys @{ event = (New-Ev @{ kind = 'system'; key = 'fileserver|fs01'; group = 'fileserver'; modules = @(); sameModule = $false }) } | Should -Be 'pattern:system|fs01|fileserver '
        Get-Keys @{ event = (New-Ev @{ kind = 'cache'; key = ''; modules = @(); sameModule = $false; cache = [ordered]@{ freeMinGB = 1.2 } }) } | Should -Be 'pattern:cache| 1,2 GB frei'
    }
    It 'hat fuer jede Art von Merkmal eine Bezeichnung und einen Pruefschritt' {
        foreach ($k in $WorkerPerfGroupKinds) { $Texts["compare.check.$k"] | Should -Not -BeNullOrEmpty -Because $k; $Texts["compare.feature.$k"] | Should -Not -BeNullOrEmpty -Because $k }
    }
}

Describe 'Zusammenhaenge' {
    BeforeAll {
        $script:N = 0
        # ein Vorfall: Server, Beginn und Dauer in Minuten, Merkmale als 't:x' (Ziel), 'p:x' (Muster), 'g:x' (Programm)
        function Inc([int]$Server, [double]$Start, [double]$Min = 1, [string[]]$F = @(), [hashtable]$X = @{}) {
            $script:N++
            $i = @{ Id = $N; Server = $Server; Segment = 0; OffsetMinutes = 60; StartMs = (Ms $Start); EndMs = (Ms ($Start + $Min)); Chronic = $false; Severity = 2; Title = 'V'; Type = 'engpass'; Check = ''; Follows = 0; Situation = 'cpu'; Resource = 'cpu'
                Features = @($F | Where-Object { $_ } | ForEach-Object { $c = @{ t = 'target'; p = 'pattern'; g = 'program' }[$_.Substring(0, 1)]; @{ Key = $_; Kind = @{ target = 'share'; pattern = 'crash'; program = 'program' }[$c]; Class = $c; Name = $_; Label = $_; Value = '' } }) }
            foreach ($k in $X.Keys) { $i[$k] = $X[$k] }; $i
        }
        function Rel([object[]]$List, [int]$Servers = 3) { @(Get-WorkerPerfGroupRelations -Incidents $List -ServerCount $Servers -Settings $Set) }
        function Show($R) { @($R | ForEach-Object { "$($_.Label) $($_.Grade) s$($_.Servers -join '') #$(@($_.Incidents | ForEach-Object Id) -join ',')" }) }
    }
    BeforeEach { $script:N = 0 }
    It 'A: dasselbe Ziel gleichzeitig ist belegt, ein Muster wahrscheinlich, ein Programm moeglich' {
        Show (Rel @((Inc 0 10 2 't:fs'), (Inc 1 11 2 't:fs'))) | Should -Be 'A1 3 s01 #1,2'
        $script:N = 0; Show (Rel @((Inc 0 10 2 'p:c'), (Inc 1 11 2 'p:c'))) | Should -Be 'A1 2 s01 #1,2'
        $script:N = 0; Show (Rel @((Inc 0 10 2 'g:x'), (Inc 1 11 2 'g:x'))) | Should -Be 'A1 1 s01 #1,2'
    }
    It 'A: ohne gemeinsames Merkmal nur moeglich, und nur bis 30 Sekunden Abstand' {
        Show (Rel @((Inc 0 10 1), (Inc 1 11.5 1))) | Should -Be 'A1 1 s01 #1,2'
        Rel @((Inc 0 10 1), (Inc 1 11.51 1)) | Should -BeNullOrEmpty
        Rel @((Inc 0 10 1), (Inc 0 10 1)) | Should -BeNullOrEmpty                # ein Server allein ist kein Zusammenhang
    }
    It 'A: bildet keine Kette; jeder Vorfall beruehrt den fruehesten' {
        Show (Rel @((Inc 0 0 10), (Inc 1 9 10), (Inc 2 18 10), (Inc 0 27 10))) | Should -Be ('A1 1 s01 #1,2', 'A2 1 s02 #3,4')
    }
    It 'A: nennt, was sonst zur selben Zeit war, und fuehrt es nicht als Beteiligten' {
        $r = @(Rel @((Inc 0 10 2 't:fs'), (Inc 1 11 2 't:fs'), (Inc 2 11 1 'p:c')))
        Show $r | Should -Be 'A1 3 s01 #1,2'; @($r[0].Also | ForEach-Object Id) | Should -Be 3
    }
    It 'B: dasselbe zu verschiedenen Zeiten, auf einem und auf mehreren Servern' {
        Show (Rel @((Inc 0 10 1 'p:c'), (Inc 0 40 1 'p:c')) 1) | Should -Be 'B1 2 s0 #1,2'
        $script:N = 0; Show (Rel @((Inc 0 10 1 't:fs'), (Inc 1 40 1 't:fs'))) | Should -Be 'B1 3 s01 #1,2'
    }
    It 'B: nimmt die gleichzeitigen in sich auf, statt sie doppelt zu nennen' {
        $r = @(Rel @((Inc 0 10 1 't:fs'), (Inc 1 10 1 't:fs'), (Inc 2 40 1 't:fs')))
        Show $r | Should -Be 'B1 3 s012 #1,2,3'; $r[0].Occurrences.Count | Should -Be 2; $r[0].Occurrences[0].Servers | Should -Be 0, 1
    }
    It 'fasst mehrere Merkmale derselben Beteiligten zusammen und laesst Schwaecheres darin weg' {
        $r = @(Rel @((Inc 0 10 1 @('p:c', 't:fs')), (Inc 1 40 1 @('t:fs', 'p:c')), (Inc 2 70 1 't:fs')))
        Show $r | Should -Be 'B1 3 s012 #1,2,3'
        $script:N = 0; $r = @(Rel @((Inc 0 10 1 @('g:x', 't:fs')), (Inc 1 40 1 @('t:fs', 'g:x'))))
        $r.Count | Should -Be 1; @($r[0].Features | ForEach-Object Key) | Should -Be 't:fs', 'g:x'
    }
    It 'laesst Dauerzustaende aus A heraus und nennt sie fuer sich' {
        $c = @{ Chronic = $true }
        Rel @((Inc 0 0 60 @() $c), (Inc 1 10 1)) | Should -BeNullOrEmpty
        $script:N = 0; Show (Rel @((Inc 0 0 60 @() $c), (Inc 1 0 60 @() $c))) | Should -Be 'C1 1 s01 #1,2'
        $script:N = 0; $r = @(Rel @((Inc 0 0 60 't:fs' $c), (Inc 1 0 60 't:fs' $c), (Inc 2 10 1 't:fs'))); Show $r | Should -Be 'A1 3 s012 #1,2,3'      # der kurze mit demselben Ziel gehoert dazu
        $script:N = 0; Rel @((Inc 0 0 60 @() $c), (Inc 1 0 60 @() @{ Chronic = $true; Resource = 'memory' })) | Should -BeNullOrEmpty
        $script:N = 0; Show (Rel @((Inc 0 0 60 @() $c), (Inc 0 100 60 @() $c)) 1) | Should -Be 'C1 1 s0 #1,2'
    }
    It 'zaehlt einen Vorfall, den eine kurze Luecke zerschneidet, einmal' {
        $piece = { param($From, $To, $CutStart, $CutEnd) @{ PieceFromMs = (Ms $From); PieceToMs = (Ms $To); CutStart = $CutStart; CutEnd = $CutEnd } }
        $l = @((Inc 0 38 2 't:fs' (& $piece 0 40 $false $true)), (Inc 0 42 1 't:fs' (& $piece 42 60 $true $false)))
        @(Rel $l 1)[0].Occurrences.Count | Should -Be 2; Set-WorkerPerfGroupFollows $l $Set.ShortMs; $l[1].Follows | Should -Be 1; Rel $l 1 | Should -BeNullOrEmpty
        $script:N = 0; $l = @((Inc 0 38 2 't:fs' (& $piece 0 40 $false $true)), (Inc 0 60 1 't:fs' (& $piece 60 90 $true $false)))
        Set-WorkerPerfGroupFollows $l $Set.ShortMs; $l[1].Follows | Should -Be 0                       # laengere Luecke: zwei Zeitpunkte
        $script:N = 0; $l = @((Inc 0 38 2 't:fs' (& $piece 0 40 $false $false)), (Inc 0 42 1 't:fs' (& $piece 42 60 $true $false)))
        Set-WorkerPerfGroupFollows $l $Set.ShortMs; $l[1].Follows | Should -Be 0                       # vor der Luecke schon vorbei
        # fuellt der Rest hinter der Luecke den ganzen Abschnitt, gehoert er zum Dauerzustand davor
        $script:N = 0; $x = & $piece 0 40 $true $true; $x.Chronic = $true; $x.Title = 'dauerhaft'; $l = @((Inc 0 0 40 @() $x), (Inc 0 42 6 @() (& $piece 42 48 $true $true)), (Inc 1 42 6 @() (& $piece 42 48 $true $true)))
        Set-WorkerPerfGroupFollows $l $Set.ShortMs; @($l | ForEach-Object Chronic) | Should -Be $true, $true, $false; $l[1].Title | Should -Be 'dauerhaft'
    }
    It 'verbindet einen Dauerzustand ueber sein Merkmal, ohne die Zeitpunkte der anderen zu verdecken' {
        $c = @{ Chronic = $true }
        $r = @(Rel @((Inc 2 0 60 't:fs' $c), (Inc 0 10 1 't:fs'), (Inc 1 10 1 't:fs'), (Inc 0 40 1 't:fs')))
        Show $r | Should -Be 'B1 3 s012 #1,2,3,4'; $r[0].Occurrences.Count | Should -Be 2; $r[0].Occurrences[0].StartMs | Should -Be (Ms 10); $r[0].Occurrences[0].EndMs | Should -Be (Ms 11); $r[0].Occurrences[0].Servers | Should -Be 0, 1, 2
        # jedes gemeinsame Merkmal zaehlt, nicht nur das erste
        $script:N = 0; Show (Rel @((Inc 0 0 60 @('t:fs', 't:ora') $c), (Inc 1 0 60 't:ora' $c))) | Should -Be 'C1 3 s01 #1,2'
        $script:N = 0; $r = @(Rel @((Inc 0 0 60 'p:steal' $c), (Inc 1 0 60 'p:steal' $c))); Show $r | Should -Be 'C1 2 s01 #1,2'; $r[0].Features[0].Key | Should -Be 'p:steal'
        # Dauerzustaende zu verschiedenen Zeiten sind auf mehreren Servern kein gemeinsamer
        $script:N = 0; Rel @((Inc 0 0 20 @() $c), (Inc 1 100 20 @() $c)) | Should -BeNullOrEmpty
    }
    It 'verbindet unerklaerte Vorfaelle auch neben einem erklaerten' {
        $r = @(Rel @((Inc 0 10 5 't:fs'), (Inc 0 90 1 't:fs'), (Inc 1 15.2 15), (Inc 2 20 10)))
        Show $r | Should -Be ('B1 3 s0 #1,2', 'A1 1 s12 #3,4'); @($r[0].Also | ForEach-Object Id) | Should -Be 3; @($r[1].Also).Count | Should -Be 1
    }
    It 'nennt einen Server nicht unbeteiligt, der zur selben Zeit einen anderen Vorfall hatte' {
        $r = @(Rel @((Inc 0 10 5), (Inc 1 11 2), (Inc 2 11 1 't:fs'), (Inc 2 80 1 't:fs')))
        $srv = @(0, 1, 2 | ForEach-Object { @{ Name = "S$_"; Targets = @{}; Measured = @{} } })
        $o = ConvertTo-WorkerPerfGroupRelationOut $r[1] $srv $false $Texts
        $o['title'] | Should -Match 'auf 2 Servern'; $o['others'][0].server | Should -Be 2; $o['others'][0].text | Should -Be 'anderer Vorfall zur selben Zeit'; $o['also'] | Should -Be 3
    }
    It 'schafft viele Vorfaelle in wenigen Sekunden' {
        $many = @(for ($i = 0; $i -lt 2000; $i++) { Inc ($i % 10) (($i * 7919) % 9000) 2 @("t:$($i % 3)", "p:$($i % 60)", "g:$($i % 7)") })
        $w = [Diagnostics.Stopwatch]::StartNew(); $r = @(Rel $many 10); $w.Elapsed.TotalSeconds | Should -BeLessThan 20; $r.Count | Should -Be 10       # 3 Ziele, 7 Programme; die 60 Muster liegen je ganz in einem Ziel
    }
    It 'ordnet nach Sicherheit, Schwere, Zahl der Server und Zeit' {
        $low = @{ Severity = 1 }
        $l = @((Inc 0 5 1 'p:a' $low), (Inc 1 5 1 'p:a' $low), (Inc 0 20 1 'p:b'), (Inc 1 20 1 'p:b'), (Inc 0 30 1 'p:c'), (Inc 1 30 1 'p:c'), (Inc 2 30 1 'p:c'), (Inc 0 40 1 't:z' $low), (Inc 2 40 1 't:z' $low))
        @(Rel $l | ForEach-Object { $_.Features[0].Key }) | Should -Be 't:z', 'p:c', 'p:b', 'p:a'
    }
    It 'bleibt bei jeder Reihenfolge der Eingabe gleich' {
        $l = @((Inc 0 10 1 @('p:c', 't:fs')), (Inc 1 40 1 @('t:fs', 'p:c')), (Inc 2 70 1 't:fs'), (Inc 0 70 1), (Inc 1 70.2 1), (Inc 0 90 1 'g:x'), (Inc 1 120 1 'g:x'))
        $a = Show (Rel $l); [array]::Reverse($l); Show (Rel $l) | Should -Be $a
    }
}

Describe 'Rhythmus' {
    BeforeAll {
        function Rhythm([double[]]$Minutes, [int[]]$Servers = @()) {
            $n = 0; $o = @($Minutes | ForEach-Object { $s = 0; if ($Servers.Count) { $s = $Servers[$n] }; $n++; @{ StartMs = (Ms $_); OffsetMinutes = 60; Servers = [int[]]@($s) } })
            $r = Get-WorkerPerfGroupRhythm -Occurrences $o -Settings $Set; if ($null -eq $r) { 'keiner' } else { "$($r.Id) $($r.Value)" }
        }
    }
    It '<Name>' -ForEach @(
        @{ Name = 'zwei Zeitpunkte sind keiner'; M = 0, 60; E = 'keiner' }
        @{ Name = 'volle Stunde'; M = 1, 58.5, 180; E = 'hour 0' }
        @{ Name = 'halbe Stunde'; M = 30, 91, 150; E = 'half 0' }
        @{ Name = 'volle und halbe Stunde'; M = 0, 30, 91; E = 'halves 0' }
        @{ Name = 'Viertelstunden'; M = 15, 31, 75; E = 'quarter 0' }
        @{ Name = 'dreimal um dieselbe volle Stunde'; M = 58, 60, 62; E = 'every 120000' }
        @{ Name = 'taeglich zur selben Zeit, jeden Tag ein anderer Server'; M = 7, 1447, 2887; S = 0, 1, 2; E = 'day 547' }
        @{ Name = 'gleicher Abstand'; M = 5, 27, 49.5, 71; E = 'every 1320000' }
        @{ Name = 'kein Rhythmus'; M = 5, 27, 70, 80; E = 'keiner' }
        @{ Name = 'gleiche Uhrzeit an drei Tagen'; M = 7, 1451, 2885; E = 'day 548' }
        @{ Name = 'gleiche Uhrzeit um Mitternacht'; M = 899, 2341, 3780; E = 'day 0' }
        @{ Name = 'von Server zu Server'; M = 5, 27, 49; S = 0, 1, 2; E = 'wander 1320000' }
    ) { Rhythm $M @($S | Where-Object { $null -ne $_ }) | Should -Be $E }
    It 'hat fuer jeden Rhythmus einen Satz' {
        foreach ($k in 'hour', 'half', 'halves', 'quarter', 'every', 'day', 'wander') { $Texts["compare.rhythm.$k"] | Should -Not -BeNullOrEmpty }
        Get-WorkerPerfGroupRhythmText @{ Id = 'day'; Value = 547 } 3 $Texts | Should -Be 'an 3 Tagen gegen 09:07 Uhr'
    }
}

Describe 'Der Bericht ueber mehrere Aufzeichnungen' {
    BeforeAll {
        $script:G = New-GroupReports (Join-Path $TestDrive 'group')
        $script:D = Get-ReportData $G.Report
        $script:Report = Join-Path $Src 'New-WorkerPerfReport.ps1'
    }
    It 'nennt Server, Zeitraum und Aufzeichnungen, auch die ausgelassenen mit Grund' {
        $D.meta.kind | Should -Be 'servers'; $D.meta.servers | Should -Be 3; $D.meta.recordings | Should -Be 3
        ($D.meta.to - $D.meta.from) / 60000 | Should -BeGreaterThan 49; $D.segments.Count | Should -Be 1
        @($D.servers | ForEach-Object name) -join ' ' | Should -Be 'VDA01 VDA02 VDA03'
        @($D.runs | ForEach-Object droppedText) | Should -Be '10 min', '10 min', '10 min'
        @($D.skipped | ForEach-Object text) -join '|' | Should -Be 'meta.json fehlt oder ist nicht lesbar|Schnelllauf ohne Messung'
        $D.runs[0].command | Should -BeLike ".\New-WorkerPerfReport.ps1 -Path '*VDA01_*' -RoleFile '*'"; $D.sizingCommand | Should -Be ''
        $console = [IO.File]::ReadAllText($G.Console)
        $console | Should -Match '3 Server, 3 Aufzeichnungen, gemeinsam 24\.12\.2026 \d\d:\d\d bis \d\d:\d\d \(50 min\)'; $console | Should -Match 'Ausgelassen: Kundenname \(meta\.json'; $console | Should -Match 'Ausgelassen: VDA08_\S+ \(Schnelllauf'
    }
    It 'hat dieselben Vorfaelle wie der Einzelbericht mit demselben Zeitraum' {
        $run = @($D.runs | Where-Object server -EQ 'VDA01')[0]; $out = Join-Path $TestDrive 'single.html'
        $wall = { param($Ms) [DateTime]::SpecifyKind([DateTimeOffset]::FromUnixTimeMilliseconds($Ms + $run.offsetFrom * 60000).UtcDateTime, 'Unspecified') }
        [void](& $Report -Path (Join-Path $G.Dir $run.folder) -From (& $wall $D.meta.from) -To (& $wall $D.meta.to).AddTicks(9999) -OutFile $out -RoleFile $G.Roles 6>$null)
        $show = { param($List) @($List | ForEach-Object { "$($_.start) $($_.end) $($_.severity) $($_.type)" } | Sort-Object) -join "`n" }
        $s = Get-ReportData $out
        & $show @($D.incidents | Where-Object server -EQ 0) | Should -Be (& $show $s.incidents); @($s.incidents).Count | Should -BeGreaterThan 8
        # auch die Kennzahlen
        $row = @($D.lanes[0].rows | Where-Object id -EQ 'cpu.host')[0]; $soll = @($s.sollIst | Where-Object id -EQ 'cpu.host')[0]
        $row.avg | Should -Be $soll.avg; $row.max | Should -Be $soll.max; $row.severity | Should -Be $soll.status
    }
    It 'verbindet die langsame Freigabe und nennt Zeiten, Werte und Beleg' {
        $r = @($D.relations | Where-Object { $_.common -contains 'Freigabe \\fs01\daten antwortet langsam' })[0]
        $r.certainty | Should -Be 'belegt'; $r.kind | Should -Be 'again'; $r.servers | Should -Be 0, 1, 2; $r.times.Count | Should -Be 2; $r.times[0].servers | Should -Be 0, 1
        @($r.values | ForEach-Object text) | Should -Not -Contain ''; $r.check | Should -Match 'fs01'; $r.copy.named | Should -Match 'VDA01, VDA02'; $r.copy.anonymous | Should -Not -Match 'VDA|fs01'
        @($D.relations | ForEach-Object label | Select-Object -Unique).Count | Should -Be @($D.relations).Count
    }
    It 'weist auf die Uhren, den beendeten Zeitdienst und verschiedene Ortszeiten hin' {
        $n = @($D.notes | ForEach-Object text) -join "`n"
        $n | Should -Match 'Auf VDA02 war der Windows-Zeitdienst beendet'; $n | Should -Match 'verschiedene Ortszeiten.+VDA01 \(UTC\+00:00\)'; $n | Should -Match 'Uhren gleich gehen'
    }
    It 'nennt einen Server, der den Wert nicht gemessen hat, nicht als unbeteiligt' {
        # VDA03 hat keine Laufwerke gemessen
        $m = Get-ReportData $G.Skip
        $r = @($m.relations | Where-Object { $_.common -contains 'Freigabe \\fs01\daten antwortet langsam' })[0]
        $r.servers | Should -Be 0, 1; $r.others[0].server | Should -Be 2; $r.others[0].kind | Should -Be 'unmeasured'; $r.others[0].text | Should -Be 'nicht gemessen'
        @($m.lanes[2].rows | Where-Object id -EQ 'smb.latency')[0].measured | Should -BeFalse
    }
    It 'zeigt einen Server ueber mehrere Tage als Verlauf mit einer Zeile je Tag' {
        $c = Get-ReportData $G.Course
        $c.meta.kind | Should -Be 'course'; $c.meta.server | Should -Be 'VDA01'; $c.segments.Count | Should -Be 2; @($c.lanes | ForEach-Object label) | Should -Be '24.12.2026', '25.12.2026', '26.12.2026'
        $c.sizingCommand | Should -BeLike '.\New-WorkerPerfSizingReport.ps1 -Path *, *'; @($c.notes).Count | Should -Be 0
        $r = @($c.relations | Where-Object { $_.common -contains 'Freigabe \\fs01\daten antwortet langsam' })[0]; $r.kind | Should -Be 'again'; $r.title | Should -Match '2-mal$'
        # die zweite Aufzeichnung geht ueber Mitternacht: die Zeilen beider Tage ergeben zusammen die Aufzeichnung
        $a = @($c.lanes[1].rows | Where-Object id -EQ 'cpu.host')[0]; $b = @($c.lanes[2].rows | Where-Object id -EQ 'cpu.host')[0]
        [Math]::Max($a.max, $b.max) | Should -Be (@($c.lanes[0].rows | Where-Object id -EQ 'cpu.host')[0].max); $a.measured -and $b.measured | Should -BeTrue
    }
    It 'nennt maskiert keinen Namen, auch nicht aus Ordnern, Befehlen und ausgelassenen Aufzeichnungen' {
        $t = [IO.File]::ReadAllText($G.Masked); $a = $t.IndexOf('type="application/json">'); $t = $t.Substring($a, $t.IndexOf('</script>', $a) - $a)
        foreach ($name in 'VDA0', 'fs01', 'ora01', 'sim.local', 'user0', 'Kundenname', 'TestDrive', $TestDrive) { $t.IndexOf($name, [StringComparison]::OrdinalIgnoreCase) | Should -Be -1 -Because $name }
        $m = Get-ReportData $G.Masked; $m.meta.mask | Should -Be 'Alles'; $m.copy.anonymous | Should -BeNullOrEmpty; $m.skipped[0].folder | Should -Be '(Name entfernt)'; $m.runs[0].folder | Should -Match '^Server \d+_\d{8}-\d{6}$'
        $map = Get-Content $G.Map -Raw | ConvertFrom-Json; @($map.entries | ForEach-Object name) | Should -Contain 'VDA03'
        # dieselben Zusammenhaenge wie unmaskiert
        @($m.relations | ForEach-Object { "$($_.label) $($_.grade)" }) | Should -Be @($D.relations | ForEach-Object { "$($_.label) $($_.grade)" })
    }
    It 'gibt bei einer Aufzeichnung im Ordner denselben Bericht wie fuer die Aufzeichnung selbst' {
        $dir = New-Dir; $x = Copy-SimServer $G.Runs[0] $dir 'VDA01' ([DateTimeOffset]'2026-12-24T09:00:00+00:00') -Minutes 12
        $a = & $Report -Path $dir 6>$null; $a.FullName | Should -Be (Join-Path $x 'report.html'); $one = Get-ReportData $a.FullName
        $b = & $Report -Path $x -OutFile (Join-Path $dir 'b.html') 6>$null; $two = Get-ReportData $b.FullName
        $one.meta.generated = 0; $two.meta.generated = 0; ($one | ConvertTo-Json -Depth 30) -ceq ($two | ConvertTo-Json -Depth 30) | Should -BeTrue
    }
    It 'laesst aus, was sich nicht auswerten laesst, und nennt es' {
        $at = [DateTimeOffset]'2026-12-24T09:00:00+00:00'; $dir = New-Dir; $out = Join-Path $dir 'r.html'
        [void](Copy-SimServer $G.Runs[0] $dir 'VDA01' $at -Minutes 14); $two = Copy-SimServer $G.Runs[0] $dir 'VDA02' $at -Minutes 14; $three = Copy-SimServer $G.Runs[0] $dir 'VDA03' $at -Minutes 14
        # VDA03 ohne Schnappschuss; VDA02 mit einem kurzen Teil zwischen zwei Luecken, in dem keiner liegt
        $f = Join-Path $three 'snapshots.csv'; [IO.File]::WriteAllLines($f, [string[]]@(Get-Content $f -TotalCount 1))
        $cut = { param($File, $Hole) $rows = Get-Content $File; [IO.File]::WriteAllLines($File, [string[]]@($rows | Where-Object { $m = [regex]::Match($_, 'T09:(\d\d):(\d\d)'); if (-not $m.Success) { return $true }; $t = [int]$m.Groups[1].Value * 60 + [int]$m.Groups[2].Value; -not (& $Hole $t) })) }
        & $cut (Join-Path $two 'ticks.csv') { param($t) ($t -gt 480 -and $t -lt 570) -or ($t -gt 650 -and $t -lt 740) }; & $cut (Join-Path $two 'snapshots.csv') { param($t) $t -gt 480 -and $t -lt 740 }
        $said = & $Report -Path $dir -OutFile $out 6>&1 | Out-String; $said | Should -Match 'Ausgelassen: VDA03_\S+ \(.+Schnappschuss'; $said | Should -Match 'Ausgelassen: 1 Abschnitt'
        $x = Get-ReportData $out; $x.meta.servers | Should -Be 2; $x.segments.Count | Should -Be 2; $x.skipped[0].text | Should -Be 'ließ sich nicht auswerten'
        @($x.notes | ForEach-Object text) -join ' ' | Should -Match '1 kurzer Abschnitt ist ausgelassen'
    }
    It 'bricht mit einem klaren Satz ab' {
        { & $Report -Path (New-Dir) 6>$null } | Should -Throw '*keine Aufzeichnung*eine Ebene tiefer*'
        foreach ($p in @{ FocusUser = 'x' }, @{ ReportedTime = [datetime]'2026-01-01' }, @{ TopProcesses = 20 }) { { & $Report -Path $G.Dir @p 6>$null } | Should -Throw '*nur fuer eine Aufzeichnung*' }
        $d = New-Dir; [void](New-Run $d 'VDA01' @(, @(0, 60))); [void](New-Run $d 'VDA02' @(, @(100, 160)))
        { & $Report -Path $d 6>$null } | Should -Throw '*keinen Zeitraum*VDA01: 02.03.2026 09:00 bis 02.03.2026 10:00*VDA02: 02.03.2026 10:40*'
        { & $Report -Path $d -From '2026-05-01' 6>$null } | Should -Throw '*keinen Zeitraum*'
        $q = New-Dir; foreach ($n in 'VDA01', 'VDA02') { [void](New-Run $q $n @(, @(0, 60)) -Extra ',"HealthOnly":true') }; { & $Report -Path $q 6>$null } | Should -Throw '*2 Aufzeichnungen, aber keine mit einer lesbaren Messung*'
        { & $Report -Path $G.Dir -Mask Alles -OutFile (Join-Path $TestDrive 'vda02.html') 6>$null } | Should -Throw '*nennt einen Server*'
        { & $Report -Path $G.Dir -MaskMapFile (Join-Path $TestDrive 'm.json') 6>$null } | Should -Throw '*setzt -Mask voraus*'
        { & $Report -Path $G.Dir -Mask Alles -MaskMapFile (Join-Path $G.Runs[0] 'meta.json') 6>$null } | Should -Throw '*nie veraendert*'
    }
}
