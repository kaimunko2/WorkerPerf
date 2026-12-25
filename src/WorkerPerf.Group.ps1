#Requires -Version 5.1
# WorkerPerf comparison of several recordings (definitions only): finds the recordings of a folder, determines the time
# that counts, takes over the incidents of each recording from the report of one recording, relates them and builds the
# data of the page group-template.html. Used by New-WorkerPerfReport.ps1 when -Path holds more than one recording.
# Requires WorkerPerf.Common.ps1, WorkerPerf.EventConfig.ps1, WorkerPerf.Events.ps1, WorkerPerf.Load.ps1,
# WorkerPerf.Findings.ps1, WorkerPerf.Guidance.ps1, WorkerPerf.Sizing.ps1, WorkerPerf.Mask.ps1 and WorkerPerf.Page.ps1.
# Times are epoch milliseconds (UTC) throughout; an offset in minutes turns them into a local time where a text needs one.

$script:WorkerPerfGroupSettingFields = @(
    @{ Field = 'togetherSeconds'; Name = 'TogetherMs'; Default = 30; Factor = 1000 }
    @{ Field = 'gapSeconds'; Name = 'GapMs'; Default = 60; Factor = 1000 }
    @{ Field = 'shortMinutes'; Name = 'ShortMs'; Default = 10; Factor = 60000 }
    @{ Field = 'clockMinutes'; Name = 'ClockMs'; Default = 2; Factor = 60000 }
    @{ Field = 'dayMinutes'; Name = 'DayMs'; Default = 5; Factor = 60000 }
    @{ Field = 'distancePct'; Name = 'DistancePct'; Default = 10; Factor = 1 })
# an incident this close to the limit of a segment may have lasted longer than the part that was evaluated
$script:WorkerPerfGroupEdgeMs = 10000L
# a lasting state fills at least this share of the time that was compared in one piece
$script:WorkerPerfGroupLastingShare = 0.8
$script:WorkerPerfGroupDayMs = 86400000L
# the rows of the comparison: those of the overview of the report (OV_ROWS in report-template.html)
$script:WorkerPerfGroupRowIds = @('cpu.host', 'mem.used', 'disk.latency', 'smb.latency', 'input.session')
# how much a feature says about a common cause: a target was measured itself, a pattern only shows the same picture, a
# program or the same time alone is a hint
# of several features the first of these kinds names the relation
$script:WorkerPerfGroupKinds = @('share', 'endpoint', 'steal', 'crash', 'hang', 'service', 'print', 'profileerror', 'system', 'cache', 'scan', 'driver', 'module', 'program')
$script:WorkerPerfGroupGrades = @{ target = 3; pattern = 2; program = 1; time = 1 }

function Read-WorkerPerfGroupSettings([string]$Path) {
    # Settings of the comparison from the block "group" of a threshold file, read as Read-WorkerPerfCacheSettings reads
    # "cache": a missing block or field (or null) takes the default, a value that is no positive number stops.
    $json = ConvertFrom-WorkerPerfJsonFile $Path
    $block = Get-WorkerPerfField $json 'group'
    if ($null -ne $block -and $block -isnot [pscustomobject]) { throw "Schwellwert 'group': der Block muss ein Objekt sein (Datei '$Path')." }
    $out = @{}
    foreach ($f in $script:WorkerPerfGroupSettingFields) {
        $value = [double]$f.Default
        $prop = $null
        if ($null -ne $block) { $prop = $block.PSObject.Properties[$f.Field] }
        if ($null -ne $prop -and $null -ne $prop.Value) {
            $raw = $prop.Value
            if ($raw -is [System.Collections.IEnumerable] -and $raw -isnot [string]) { throw "Schwellwert 'group': Feld '$($f.Field)' ist keine Zahl ('Liste')." }
            $value = [double](ConvertTo-WorkerPerfThresholdNumber $raw 'group' $f.Field)
            if ($value -le 0) { throw "Schwellwert 'group': Feld '$($f.Field)' muss groesser als 0 sein ('$raw')." }
        }
        $out[$f.Name] = [long]($value * $f.Factor)
    }
    return $out
}

# ---------- recordings of a folder ----------

function Test-WorkerPerfGroupRun([string]$Path) {
    # $true for a folder of a recording: it has the head of one, or its measurements
    foreach ($name in 'meta.json', 'meta.json.tmp', 'ticks.csv') { if (Test-Path -LiteralPath (Join-Path $Path $name) -PathType Leaf) { return $true } }
    return $false
}

function Get-WorkerPerfGroupSpans([string]$Path, [long]$GapMs) {
    # The measured time of a recording from the time stamps of ticks.csv: @{ Spans = @{ FromMs; ToMs }[]; Offsets =
    # @{ FromMs; Minutes }[] }. A gap over GapMs starts a new span, a change of the offset to UTC (summer time) as well: a
    # piece has one local time. A tick that lies before an earlier one (the clock was set back) adds nothing.
    $spans = New-Object System.Collections.Generic.List[object]
    $offsets = New-Object System.Collections.Generic.List[object]
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $dto = [DateTimeOffset]::MinValue
    $cur = $null; $lastOffset = [double]::NaN; $reader = $null
    try {
        $csv = Open-WorkerPerfCsvReader $Path 'ticks.csv' -OwnHeader
        $reader = $csv.Reader
        if ($null -ne $reader -and $csv.Col.ContainsKey('Timestamp')) {
            $ix = [int]$csv.Col['Timestamp']
            while ($null -ne ($line = $reader.ReadLine())) {
                $f = $line.Split([char[]]',', $ix + 2)
                if ($f.Length -le $ix) { continue }
                if (-not [DateTimeOffset]::TryParse($f[$ix].Trim('"'), $inv, [Globalization.DateTimeStyles]::None, [ref]$dto)) { continue }
                $ms = $dto.ToUnixTimeMilliseconds()
                $minutes = $dto.Offset.TotalMinutes
                $turn = ($minutes -ne $lastOffset)
                if ($turn) { $offsets.Add(@{ FromMs = $ms; Minutes = $minutes }); $lastOffset = $minutes }
                if ($null -eq $cur) { $cur = @{ FromMs = $ms; ToMs = $ms }; $spans.Add($cur); continue }
                if ($ms -le $cur.ToMs) { continue }
                if ($turn -or ($ms - $cur.ToMs) -gt $GapMs) { $cur = @{ FromMs = $ms; ToMs = $ms }; $spans.Add($cur); continue }
                $cur.ToMs = $ms
            }
        }
    }
    finally { if ($null -ne $reader) { $reader.Dispose() } }
    return @{ Spans = $spans.ToArray(); Offsets = $offsets.ToArray() }
}

function Get-WorkerPerfGroupOffset($Run, [long]$Ms) {
    # the offset to UTC in minutes that the server had at a time
    $minutes = [double]$Run.OffsetMinutes
    foreach ($o in @($Run.Offsets)) { if ($o.FromMs -le $Ms) { $minutes = [double]$o.Minutes } }
    return $minutes
}

function Find-WorkerPerfGroupRuns {
    # The recordings in a folder and one level below it (a folder per server), in the order of their start: @{ Path;
    # Folder; Server; OffsetMinutes; Spans; Offsets; Reason; TickMs; GapMs }. The server is the name in meta.json, not that of the folder.
    # Reason: '' for a recording that can be compared, else 'quick' (a quick run without measurement), 'meta' (no readable
    # head or no server name) or 'ticks' (no readable measurement).
    # Plain pipeline output: wrap calls in @(...).
    param([string]$Path, [long]$GapMs)
    $folders = New-Object System.Collections.Generic.List[string]
    foreach ($d in @(Get-ChildItem -LiteralPath $Path -Directory | Sort-Object -Property Name)) {
        if (Test-WorkerPerfGroupRun $d.FullName) { $folders.Add($d.FullName); continue }
        foreach ($e in @(Get-ChildItem -LiteralPath $d.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object -Property Name)) {
            if (Test-WorkerPerfGroupRun $e.FullName) { $folders.Add($e.FullName) }
        }
    }
    $runs = foreach ($f in $folders) {
        $run = @{ Path = $f; Folder = (Split-Path -Leaf $f); Server = ''; StartMs = 0L; OffsetMinutes = 0.0; Spans = @(); Offsets = @(); Reason = ''; TickMs = 2000L; GapMs = $GapMs }
        try {
            $head = Get-WorkerPerfRunServer $f
            $run.Server = [string]$head.Server; $run.StartMs = [long]$head.StartMs; $run.OffsetMinutes = [double]$head.OffsetMinutes
            if ([string]::IsNullOrWhiteSpace($run.Server)) { $run.Reason = 'meta' } elseif ($head.HealthOnly) { $run.Reason = 'quick' }
        }
        catch { $run.Reason = 'meta' }
        if ($run.Reason -eq '') {
            # a gap is more than one missed tick, whatever the interval of the ticks
            if ([double]$head.FastSec -gt 0) { $run.TickMs = [long]([double]$head.FastSec * 1000); $run.GapMs = [Math]::Max($GapMs, [long](2.5 * $run.TickMs)) }
            $m = Get-WorkerPerfGroupSpans -Path $f -GapMs $run.GapMs
            $run.Spans = @($m.Spans); $run.Offsets = @($m.Offsets)
            if ($run.Spans.Count -eq 0) { $run.Reason = 'ticks' } else { $run.StartMs = [long]$run.Spans[0].FromMs }
        }
        $run
    }
    @($runs) | Where-Object { $null -ne $_ } | Sort-Object -Property @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [string]$_.Path } }
}

# ---------- the time that counts ----------

function Join-WorkerPerfGroupSpans([object[]]$Spans, [long]$GapMs) {
    # The union of time spans; spans at most GapMs apart become one. Plain pipeline output.
    $cur = $null
    foreach ($s in @(@($Spans) | Where-Object { $null -ne $_ } | Sort-Object -Property @{ Expression = { [long]$_.FromMs } })) {
        if ($null -ne $cur -and ($s.FromMs - $cur.ToMs) -le $GapMs) { if ($s.ToMs -gt $cur.ToMs) { $cur.ToMs = [long]$s.ToMs }; continue }
        if ($null -ne $cur) { $cur }
        $cur = @{ FromMs = [long]$s.FromMs; ToMs = [long]$s.ToMs }
    }
    if ($null -ne $cur) { $cur }
}

function Get-WorkerPerfGroupOverlap([object[]]$A, [object[]]$B) {
    # The time in both lists of spans. Plain pipeline output.
    foreach ($x in @($A)) {
        foreach ($y in @($B)) {
            $from = [Math]::Max([long]$x.FromMs, [long]$y.FromMs); $to = [Math]::Min([long]$x.ToMs, [long]$y.ToMs)
            if ($to -gt $from) { @{ FromMs = $from; ToMs = $to } }
        }
    }
}

function Get-WorkerPerfGroupRest([object[]]$Spans, [object[]]$Taken) {
    # Spans without the time already taken. Plain pipeline output.
    $rest = @($Spans)
    foreach ($t in @($Taken)) {
        $rest = @(foreach ($s in $rest) {
                if ($t.ToMs -lt $s.FromMs -or $t.FromMs -gt $s.ToMs) { $s; continue }
                if ($t.FromMs -gt $s.FromMs) { @{ FromMs = [long]$s.FromMs; ToMs = [long]$t.FromMs - 1 } }
                if ($t.ToMs -lt $s.ToMs) { @{ FromMs = [long]$t.ToMs + 1; ToMs = [long]$s.ToMs } }
            })
    }
    $rest
}

function Get-WorkerPerfGroupLength([object[]]$Spans) {
    $sum = 0L
    foreach ($s in @($Spans)) { if ($null -ne $s) { $sum += [long]$s.ToMs - [long]$s.FromMs } }
    return $sum
}

function Get-WorkerPerfGroupPeriod {
    # The time that is compared. Of one server its whole measured time, of several only the time measured on every one of
    # them (compared in UTC). Runs: the recordings without Reason (Find-WorkerPerfGroupRuns). From and To limit it further,
    # as local time of the servers. Of two recordings of one server that overlap, the earlier one counts for that time.
    # Parts shorter than GapMs are left out. Returns @{ Servers = @{ Key; Name; FromMs; ToMs }[] (by name); Segments =
    # @{ FromMs; ToMs }[]; Pieces = @{ Run; Server (index); Segment (index); FromMs; ToMs }[]: one evaluation each }.
    param([object[]]$Runs, $Settings, [datetime]$From = [datetime]::MinValue, [datetime]$To = [datetime]::MaxValue)
    $gap = [long]$Settings.GapMs; foreach ($r in @($Runs)) { if ([long]$r.GapMs -gt $gap) { $gap = [long]$r.GapMs } }
    $byKey = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in @($Runs)) {
        if (-not $byKey.ContainsKey($r.Server)) { $byKey[$r.Server] = New-Object System.Collections.Generic.List[object] }
        $byKey[$r.Server].Add($r)
    }
    foreach ($k in [string[]]@($byKey.Keys)) { $byKey[$k] = $byKey[$k].ToArray() }
    $names = [string[]]@($byKey.Keys)
    [Array]::Sort($names, [StringComparer]::OrdinalIgnoreCase)
    if ($From -ne [datetime]::MinValue -or $To -ne [datetime]::MaxValue) {
        $minutes = @(@($Runs) | ForEach-Object { [double](@($_.Offsets)[0].Minutes) } | Sort-Object -Unique)
        if ($names.Length -gt 1 -and $minutes.Count -gt 1) { throw 'Die Server haben verschiedene Ortszeiten; -From und -To gelten nur bei gleicher Ortszeit.' }
    }
    $limits = {
        # the spans of a recording inside -From and -To
        param($Run)
        $lo = [long]::MinValue; $hi = [long]::MaxValue
        if ($From -ne [datetime]::MinValue) { $lo = ConvertTo-WorkerPerfGroupMs $From (Get-WorkerPerfGroupOffset $Run ([long]$Run.Spans[0].FromMs)) }
        if ($To -ne [datetime]::MaxValue) { $hi = ConvertTo-WorkerPerfGroupMs $To (Get-WorkerPerfGroupOffset $Run ([long]$Run.Spans[$Run.Spans.Count - 1].ToMs)) }
        foreach ($s in @($Run.Spans)) {
            $a = [Math]::Max($lo, [long]$s.FromMs); $b = [Math]::Min($hi, [long]$s.ToMs)
            if ($b -gt $a) { @{ FromMs = $a; ToMs = $b } }
        }
    }
    $servers = New-Object System.Collections.Generic.List[object]
    $own = New-Object System.Collections.Generic.List[object]
    foreach ($name in $names) {
        $taken = @(); $parts = New-Object System.Collections.Generic.List[object]
        foreach ($r in $byKey[$name]) {
            $mine = @(Get-WorkerPerfGroupRest @(& $limits $r) $taken)
            foreach ($s in $mine) { $parts.Add(@{ Run = $r; FromMs = [long]$s.FromMs; ToMs = [long]$s.ToMs }) }
            $taken = @($taken) + $mine
        }
        $first = @($byKey[$name])[0]
        $all = @(@($byKey[$name]) | ForEach-Object { $_.Spans } | ForEach-Object { $_ })
        $from1 = ($all | ForEach-Object { [long]$_.FromMs } | Measure-Object -Minimum).Minimum
        $to1 = ($all | ForEach-Object { [long]$_.ToMs } | Measure-Object -Maximum).Maximum
        $servers.Add(@{ Key = $name.ToLowerInvariant(); Name = [string]$first.Server; FromMs = [long]$from1; ToMs = [long]$to1; OffsetMinutes = (Get-WorkerPerfGroupOffset $first ([long]$from1)) })
        $own.Add($parts.ToArray())
    }
    $segments = $null
    foreach ($parts in $own) {
        $union = @(Join-WorkerPerfGroupSpans $parts $gap)
        if ($null -eq $segments) { $segments = $union } else { $segments = @(Get-WorkerPerfGroupOverlap $segments $union) }
    }
    $segments = @(@($segments) | Where-Object { $null -ne $_ -and ($_.ToMs - $_.FromMs) -ge $gap } | Sort-Object -Property @{ Expression = { [long]$_.FromMs } })
    $pieces = New-Object System.Collections.Generic.List[object]
    for ($s = 0; $s -lt $own.Count; $s++) {
        for ($g = 0; $g -lt $segments.Count; $g++) {
            foreach ($p in @($own[$s])) {
                $a = [Math]::Max([long]$p.FromMs, [long]$segments[$g].FromMs); $b = [Math]::Min([long]$p.ToMs, [long]$segments[$g].ToMs)
                if (($b - $a) -ge $gap) { $pieces.Add(@{ Run = $p.Run; Server = $s; Segment = $g; FromMs = $a; ToMs = $b }) }
            }
        }
    }
    return @{ Servers = $servers.ToArray(); Segments = $segments; Pieces = $pieces.ToArray() }
}

function ConvertTo-WorkerPerfGroupMs([datetime]$Wall, [double]$OffsetMinutes) {
    # a local time of a server as epoch milliseconds
    $utc = New-Object DateTimeOffset ([DateTime]::SpecifyKind($Wall, [DateTimeKind]::Utc))
    return ($utc.ToUnixTimeMilliseconds() - [long][Math]::Round($OffsetMinutes * 60000.0))
}

function ConvertTo-WorkerPerfGroupWall([long]$Ms, [double]$OffsetMinutes) {
    # the local time of a server at a time
    return [DateTime]::SpecifyKind([DateTimeOffset]::FromUnixTimeMilliseconds($Ms + [long][Math]::Round($OffsetMinutes * 60000.0)).UtcDateTime, [DateTimeKind]::Unspecified)
}

function Format-WorkerPerfGroupTime([long]$Ms, [double]$OffsetMinutes, [string]$Format = 'dd.MM.yyyy HH:mm') {
    return (ConvertTo-WorkerPerfGroupWall $Ms $OffsetMinutes).ToString($Format, [Globalization.CultureInfo]::InvariantCulture)
}

function Format-WorkerPerfGroupDuration([long]$Ms) {
    # '2 h 30 min', '45 min', '3 d 4 h'
    $min = [long][Math]::Round($Ms / 60000.0)
    if ($min -lt 60) { return "$min min" }
    if ($min -lt 2880) {
        $h = [long][Math]::Floor($min / 60); $m = $min - 60 * $h
        if ($m -eq 0) { return "$h h" }
        return "$h h $m min"
    }
    $h = [long][Math]::Round($min / 60.0); $d = [long][Math]::Floor($h / 24); $r = $h - 24 * $d
    if ($r -eq 0) { return "$d d" }
    return "$d d $r h"
}

# ---------- one evaluated piece: incidents with their features, figures ----------

function Get-WorkerPerfGroupFeatures {
    # What an incident of the report data could have in common with another one: @{ Key (lower case); Kind; Class
    # ('target', 'pattern', 'program'); Name; Label; Value (what was measured, as text) }. An incident may have several, or
    # none. Data: the report data of the incident (probes, volumes); Warn: the limit of the response time of an endpoint.
    # Plain pipeline output: wrap calls in @(...).
    param($Incident, $Data, [double]$ProbeWarn, $Texts, $EventConfig)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $make = {
        param([string]$Kind, [string]$Class, [string]$Name, [string]$Label, [string]$Value, [string]$Extra = '')
        $key = ($Kind + '|' + $Name + $Extra).ToLowerInvariant()
        if ($seen.Add($key)) { @{ Key = $key; Kind = $Kind; Class = $Class; Name = $Name; Label = $Label; Value = $Value } }
    }
    $signals = @($Incident['signals'])
    # a slow share, read by the server itself or by a profile container on it
    $shares = [ordered]@{}
    foreach ($s in $signals) {
        $name = ''
        if ($s['id'] -eq 'smb.latency') { $name = [string]$s['instance'] }
        elseif ($s['id'] -eq 'disk.latency' -and $s['resource'] -eq 'profile') {
            foreach ($v in @($Data['volumes'])) { if ($v['name'] -eq $s['instance'] -and $v['kind'] -eq 'profile') { $name = Get-WorkerPerfGroupShare ([string]$v['backing']); break } }
        }
        if (-not $name) { continue }
        $k = $name.ToLowerInvariant()
        if (-not $shares.Contains($k)) { $shares[$k] = @{ Name = $name; Peak = [double]$s['peak'] } } elseif ([double]$s['peak'] -gt $shares[$k].Peak) { $shares[$k].Peak = [double]$s['peak'] }
    }
    foreach ($k in $shares.Keys) { & $make 'share' 'target' $shares[$k].Name ($Texts['compare.feature.share'] -f $shares[$k].Name) ((Format-WorkerPerfTextNumber $shares[$k].Peak) + ' ms') }
    foreach ($e in @($Incident['endpoints'])) {
        $failed = [bool]$e['failed']
        if (-not $failed -and ($null -eq $e['maxMs'] -or [double]$e['maxMs'] -lt $ProbeWarn)) { continue }
        $target = [string]$e['name']; $label = $target
        foreach ($p in @($Data['probes'])) { if ($p['name'] -eq $e['name'] -and $p['host']) { $target = [string]$p['host'] + ':' + [string]$p['port']; $label = [string]$e['name'] + ' (' + $target + ')'; break } }
        $value = [string]$Texts['probe.error']
        if ($null -ne $e['maxMs']) { $value = (Format-WorkerPerfTextNumber ([double]$e['maxMs'])) + ' ms'; if ($failed) { $value += ', ' + [string]$Texts['probe.error'] } }
        & $make 'endpoint' 'target' $target ($Texts['compare.feature.endpoint'] -f $label) $value
    }
    $steal = @($signals | Where-Object { $_['id'] -eq 'cpu.steal' } | Sort-Object -Property @{ Expression = { [double]$_['peak'] }; Descending = $true })
    if ($steal.Count -gt 0) { & $make 'steal' 'pattern' '' ([string]$Texts['compare.feature.steal']) ((Format-WorkerPerfTextNumber ([double]$steal[0]['peak'])) + ' ' + [string]$steal[0]['unit']) }
    $ev = $Incident['event']
    if ($null -ne $ev) {
        $kind = [string]$ev['kind']; $count = ''
        if ([int]$ev['count'] -gt 1) { $count = [string]$ev['count'] + ([string][char]0xD7) }
        $modules = @($ev['modules'])
        $module = ''
        if ([bool]$ev['sameModule'] -and $modules.Count -gt 0) { $module = [string]$modules[0]['name'] }
        if ($kind -eq 'crash' -or $kind -eq 'hang') {
            $app = [string]$ev['app']; if (-not $app) { $app = [string]$ev['key'] }
            $label = $Texts['compare.feature.' + $kind] -f $app
            if ($module) { $label = $Texts['compare.feature.module.of'] -f $label, $module }
            $codes = @($ev['codes']); $code = ''
            if ($codes.Count -eq 1) { $code = [string]$codes[0]['code'] }
            & $make $kind 'pattern' $app $label (@($count, $code | Where-Object { $_ }) -join ', ') ('|' + $module)
        }
        elseif ($kind -eq 'service') { & $make 'service' 'pattern' ([string]$ev['service']) ($Texts['compare.feature.service'] -f [string]$ev['service']) $count }
        elseif ($kind -eq 'cache') {
            $free = Get-WorkerPerfField $ev['cache'] 'freeMinGB'; $value = ''
            if ($null -ne $free) { $value = $Texts['compare.value.free'] -f (Format-WorkerPerfTextNumber ([double]$free)) }
            & $make 'cache' 'pattern' '' ([string]$Texts['compare.feature.cache']) $value
        }
        elseif ($kind -eq 'system') {
            $group = [string]$ev['group']; $object = [string]$ev['key']; $object = $object.Substring($object.IndexOf('|') + 1)
            $label = [string]$Texts['compare.feature.system.' + $group]; if (-not $label) { $label = [string]$Texts['compare.feature.system'] }
            if ($object) { $label += ' (' + $object + ')' }
            & $make 'system' 'pattern' $object $label $count ('|' + $group)
        }
        elseif ($kind -eq 'print' -or $kind -eq 'profileerror') { & $make $kind 'pattern' ([string]$ev['key']) ($Texts['compare.feature.' + $kind] -f [string]$ev['key']) $count }
        if ([string]$ev['driver']) { & $make 'driver' 'pattern' ([string]$ev['driver']) ($Texts['compare.feature.driver'] -f [string]$ev['driver']) $count }
        # one module in crashes of different applications (never a general module of Windows)
        if (Test-WorkerPerfDriverModule $module $EventConfig) { & $make 'module' 'pattern' $module ($Texts['compare.feature.module'] -f $module) $count }
    }
    if ([bool]$Incident['scanActive']) {
        # the scans are read from the log of one product; without its name the label says scan alone
        $products = @(@($Incident['security']['products']) | Where-Object { [string]$_['label'] -like '*Defender*' } | ForEach-Object { [string]$_['label'] })
        $product = ''; if ($products.Count -gt 0) { $product = $products[0] }
        $label = [string]$Texts['compare.feature.scan']; if ($product) { $label += ' (' + $product + ')' }
        & $make 'scan' 'pattern' '' $label ''
    }
    $main = $Incident['main']
    if ($null -ne $main -and [string]$main['app']) {
        $resource = [string]$main['resource']; $value = ''
        if ($null -ne $main['sharePct']) { $value = (Format-WorkerPerfTextNumber ([double]$main['sharePct'])) + ' %' }
        & $make 'program' 'program' ([string]$main['app']) ($Texts['compare.feature.program'] -f [string]$main['app'], [string]$Texts['resource.' + $resource]) $value ('|' + $resource)
    }
}

function Get-WorkerPerfGroupShare([string]$Backing) {
    # the share \\server\name at the start of a path; '' for another path
    $m = [regex]::Match($Backing.Trim(), '^\\\\[^\\/?]+\\[^\\/]+')
    if ($m.Success) { return $m.Value }
    return ''
}

function Get-WorkerPerfGroupRows {
    # The figures of the comparison for one part of an evaluated piece: row id -> @{ Measured; Avg; Max; Status }. FromMs and
    # ToMs cut the series when the part is a day of a longer piece; without a cut the figures are those of the report.
    param($Sink, $Thresholds, [long]$FromMs, [long]$ToMs, [bool]$Cut)
    $rows = @{}
    $source = @($Sink.SollIst)
    if ($Cut) {
        $subset = [ordered]@{}
        foreach ($id in $script:WorkerPerfGroupRowIds) { if ($Thresholds.Contains($id)) { $subset[$id] = $Thresholds[$id] } }
        $series = @(foreach ($s in @($Sink.Series)) {
                if (-not $subset.Contains([string]$s['Id'])) { continue }
                $times = [long[]]$s['TimeMs']
                $a = Get-WorkerPerfFirstAtLeast $times $FromMs; $b = Get-WorkerPerfFirstAtLeast $times ($ToMs + 1)
                if ($b -le $a) { continue }
                $c = $s.Clone(); $c['TimeMs'] = [long[]]$times[$a..($b - 1)]; $c['Value'] = [double[]]$s['Value'][$a..($b - 1)]
                if ($null -ne $s['Ops']) { $c['Ops'] = [double[]]$s['Ops'][$a..($b - 1)] }
                $c
            })
        $findings = @(@($Sink.Findings) | Where-Object { $_.EndMs -ge $FromMs -and $_.StartMs -le $ToMs })
        $source = @(Get-WorkerPerfSollIst -Series $series -Thresholds $subset -Findings $findings)
    }
    foreach ($r in $source) {
        if ($script:WorkerPerfGroupRowIds -notcontains [string]$r.Id) { continue }
        $rows[[string]$r.Id] = @{ Measured = [bool]$r.Measured; Avg = $r.Avg; Max = $r.Max; Status = [int]$r.Status }
    }
    # the sessions: a mean over time, without a rating
    $snap = $Sink.Model.Snap; $sum = 0.0; $weight = 0.0; $max = $null
    for ($i = 0; $i -lt [int]$snap.N; $i++) {
        $t = [long]$snap.TimeMs[$i]
        if ($t -lt $FromMs -or $t -gt $ToMs) { continue }
        $v = [double]$snap.Sessions[$i]
        if ($v -ne $v) { continue }
        $w = [double]$snap.WeightSec[$i]; $sum += $v * $w; $weight += $w
        if ($null -eq $max -or $v -gt $max) { $max = $v }
    }
    $avg = $null; if ($weight -gt 0) { $avg = $sum / $weight } elseif ($null -ne $max) { $avg = $max }
    $rows['sessions'] = @{ Measured = ($null -ne $max); Avg = $avg; Max = $max; Status = 0 }
    return $rows
}

function Join-WorkerPerfGroupRows([object[]]$Parts) {
    # The figures of several parts (@{ Rows; Ms }) as one: the mean weighted by the length of the parts, the highest value,
    # the worst rating. A row no part measured is not measured.
    $out = @{}
    foreach ($id in (@($script:WorkerPerfGroupRowIds) + @('sessions'))) {
        $sum = 0.0; $weight = 0.0; $max = $null; $status = 0
        foreach ($p in @($Parts)) {
            $r = $null; if ($p.Rows.ContainsKey($id)) { $r = $p.Rows[$id] }
            if ($null -eq $r -or -not $r.Measured) { continue }
            $sum += [double]$r.Avg * [double]$p.Ms; $weight += [double]$p.Ms
            if ($null -eq $max -or [double]$r.Max -gt $max) { $max = [double]$r.Max }
            if ([int]$r.Status -gt $status) { $status = [int]$r.Status }
        }
        $avg = $null; if ($weight -gt 0) { $avg = $sum / $weight }
        $out[$id] = @{ Measured = ($null -ne $max); Avg = $avg; Max = $max; Status = $status }
    }
    return $out
}

function ConvertTo-WorkerPerfGroupPiece {
    # What the comparison keeps of one evaluated piece. Sink: @{ Data; SollIst; Series; Findings; Model } from the report of
    # the recording. Returns @{ Incidents; Parts = @{ Day; Rows; Ms }[]; Targets = key -> highest value in ms; Measured = kind
    # of feature -> bool; TimeService; Cores; RamMB; EndReason; Simulated }.
    # ByDay: figures per local day (the course of one server), else one part for the whole piece.
    param($Sink, $Piece, $Thresholds, $Texts, $EventConfig, [bool]$ByDay)
    $data = $Sink.Data; $model = $Sink.Model
    $offset = Get-WorkerPerfGroupOffset $Piece.Run $Piece.FromMs
    $probeWarn = [double]::PositiveInfinity
    if ($Thresholds.Contains('probe.connect')) { $probeWarn = [double]$Thresholds['probe.connect'].warn }
    $incidents = @(foreach ($inc in @($data['incidents'])) {
            $checks = @($inc['guide']['checks']); $resource = [string]$inc['lead']
            if (-not $resource -and @($inc['signals']).Count -gt 0) { $resource = [string]@($inc['signals'])[0]['resource'] }
            # cut by the period: at its start, at its end
            if ([long]$inc['start'] -gt $Piece.ToMs -or [long]$inc['end'] -lt $Piece.FromMs) { continue }    # the other hour of the night the clock is set back
            $event = ([string]$inc['type'] -eq 'ereignis'); $edgeMs = [Math]::Max($script:WorkerPerfGroupEdgeMs, 2 * [long]$Piece.Run.TickMs)
            $cutStart = (-not $event -and ($inc['start'] - $Piece.FromMs) -le $edgeMs); $cutEnd = (-not $event -and ($Piece.ToMs - $inc['end']) -le $edgeMs)
            # the report calls everything over 15 minutes chronic; here only what goes on through the time compared is lasting
            $chronic = ([bool]$inc['chronic'] -and ([long]$inc['end'] - [long]$inc['start']) -ge $script:WorkerPerfGroupLastingShare * ($Piece.ToMs - $Piece.FromMs))
            @{
                Id = 0; Server = [int]$Piece.Server; Segment = [int]$Piece.Segment; Run = $Piece.Run; OffsetMinutes = $offset; ReportId = [int]$inc['id']
                StartMs = [long]$inc['start']; EndMs = [long]$inc['end']; Chronic = $chronic; Severity = [int]$inc['severity']
                Edge = (-not $chronic -and ($cutStart -or $cutEnd)); CutStart = $cutStart; CutEnd = $cutEnd; PieceFromMs = [long]$Piece.FromMs; PieceToMs = [long]$Piece.ToMs; Follows = 0
                Type = [string]$inc['type']; Title = [string]$inc['guide']['title']; Text = [string]$inc['causeText']; Situation = [string]$inc['guide']['situation']; Resource = $resource
                Check = $(if ($checks.Count -gt 0) { [string]$checks[0]['text'] } else { '' })
                Features = @(Get-WorkerPerfGroupFeatures -Incident $inc -Data $data -ProbeWarn $probeWarn -Texts $Texts -EventConfig $EventConfig)
            }
        })
    $parts = New-Object System.Collections.Generic.List[object]
    $shift = [long][Math]::Round($offset * 60000.0)
    $firstDay = [long][Math]::Floor(($Piece.FromMs + $shift) / [double]$script:WorkerPerfGroupDayMs)
    $lastDay = [long][Math]::Floor(($Piece.ToMs + $shift) / [double]$script:WorkerPerfGroupDayMs)
    if (-not $ByDay) { $lastDay = $firstDay }
    for ($d = $firstDay; $d -le $lastDay; $d++) {
        $a = [long]$Piece.FromMs; $b = [long]$Piece.ToMs
        if ($firstDay -ne $lastDay) { $a = [Math]::Max($a, $d * $script:WorkerPerfGroupDayMs - $shift); $b = [Math]::Min($b, ($d + 1) * $script:WorkerPerfGroupDayMs - $shift - 1) }
        $parts.Add(@{ Day = $d; Ms = ($b - $a); Rows = (Get-WorkerPerfGroupRows -Sink $Sink -Thresholds $Thresholds -FromMs $a -ToMs $b -Cut ($firstDay -ne $lastDay)) })
    }
    # the highest response time of every target: for a server that has no incident with it
    $targets = @{}
    foreach ($s in @($Sink.Series)) {
        if ($s['Id'] -ne 'smb.latency') { continue }
        $k = 'share|' + ([string]$s['Instance']).ToLowerInvariant(); $min = 0.0
        if ($Thresholds.Contains('smb.latency')) { $min = [double]$Thresholds['smb.latency'].minOps }
        $values = $s['Value']; $ops = $s['Ops']
        for ($i = 0; $i -lt $values.Length; $i++) {
            $v = [double]$values[$i]
            if ($v -ne $v -or ($null -ne $ops -and [double]$ops[$i] -lt $min)) { continue }
            if (-not $targets.ContainsKey($k) -or $v -gt $targets[$k]) { $targets[$k] = $v }
        }
    }
    foreach ($p in @($model.Probes)) {
        $k = ('endpoint|' + $(if ([string]$p.Host) { [string]$p.Host + ':' + [string]$p.Port } else { [string]$p.Name })).ToLowerInvariant()
        foreach ($v in @($p.Ms)) { if ([double]$v -eq [double]$v -and (-not $targets.ContainsKey($k) -or [double]$v -gt $targets[$k])) { $targets[$k] = [double]$v } }
    }
    $soll = @{}; foreach ($r in @($Sink.SollIst)) { $soll[[string]$r.Id] = [bool]$r.Measured }
    $sourceOk = { param([string]$Id) ($model.Sources.ContainsKey($Id) -and [bool]$model.Sources[$Id].Available) }
    $app = & $sourceOk 'events.application'; $sys = & $sourceOk 'events.system'
    $measured = @{
        steal = [bool]$soll['cpu.steal']; cache = [bool]$model.Measured['mcs.cache']; scan = (& $sourceOk 'events.defender')
        crash = $app; hang = $app; module = $app; service = $sys; system = $sys; driver = ($app -or (& $sourceOk 'events.printservice'))
        print = (& $sourceOk 'events.printservice'); profileerror = $app; program = (@($model.Skip) -notcontains 'Prozesse')
    }
    $service = ''
    if ($null -ne $model.Health) {
        $entry = Get-WorkerPerfField (Get-WorkerPerfField $model.Health.Areas['network'] 'Values') 'network.timeService'
        if ($null -ne $entry) { $service = [string](Get-WorkerPerfField $entry 'Value') }
    }
    return @{ Incidents = $incidents; Parts = $parts.ToArray(); Targets = $targets; Measured = $measured; TimeService = $service
        Cores = [int]$model.Meta.Cores; RamMB = [double]$model.Meta.RamMB; EndReason = [string]$data['meta']['endReason']; Simulated = [bool]$data['meta']['simulated'] }
}

# ---------- relations ----------

function Test-WorkerPerfGroupTouch($A, $B, [long]$Ms) {
    # two incidents overlap or lie at most Ms apart
    return ([long]$B.StartMs -le ([long]$A.EndMs + $Ms) -and [long]$B.EndMs -ge ([long]$A.StartMs - $Ms))
}

function Set-WorkerPerfGroupFollows([object[]]$Incidents, [long]$GapMs) {
    # An incident that a short gap in the measurement cut in two is one point in time: the later part gets the Id of the
    # earlier one as Follows. A filling cache drive goes on over the gap as well: only a restart empties it. An incident that
    # fills a piece too short to call it lasting is lasting when the same one is in another piece of the server.
    foreach ($b in @($Incidents)) {
        if ($b.Chronic -or -not ($b.CutStart -and $b.CutEnd)) { continue }
        $same = @($Incidents | Where-Object { $_.Chronic -and $_.Server -eq $b.Server -and $_.Type -eq $b.Type -and $_.Resource -eq $b.Resource })
        if ($same.Count -gt 0) { $b.Chronic = $true; $b.Edge = $false; foreach ($k in 'Situation', 'Title', 'Check') { $b[$k] = $same[0][$k] } }
    }
    $pieces = [ordered]@{}                                   # server|start of the piece -> its incidents that can go on over a gap
    foreach ($inc in @($Incidents)) {
        $cache = (@($inc.Features | Where-Object { $_.Kind -eq 'cache' }).Count -gt 0)
        if (-not $cache -and -not $inc.CutStart -and -not $inc.CutEnd) { continue }
        $k = [string]$inc.Server + '|' + [string]$inc.PieceFromMs
        if (-not $pieces.Contains($k)) { $pieces[$k] = @{ Server = [int]$inc.Server; FromMs = [long]$inc.PieceFromMs; ToMs = [long]$inc.PieceToMs; List = (New-Object System.Collections.Generic.List[object]) } }
        $pieces[$k].List.Add(@{ Inc = $inc; Cache = $cache })
    }
    $sorted = @($pieces.Values | Sort-Object -Property @{ Expression = { [int]$_.Server } }, @{ Expression = { [long]$_.FromMs } })
    for ($i = 1; $i -lt $sorted.Count; $i++) {
        $p = $sorted[$i - 1]; $q = $sorted[$i]
        if ($p.Server -ne $q.Server -or ($q.FromMs - $p.ToMs) -gt $GapMs) { continue }
        foreach ($b in $q.List) {
            foreach ($a in $p.List) {
                if (($a.Cache -and $b.Cache) -or ($a.Inc.CutEnd -and $b.Inc.CutStart -and $a.Inc.Type -eq $b.Inc.Type -and $a.Inc.Resource -eq $b.Inc.Resource)) { $b.Inc.Follows = [int]$a.Inc.Id }
            }
        }
    }
}

function Group-WorkerPerfGroupTimes([object[]]$Incidents, [long]$Ms) {
    # Incidents of one point in time: every member touches the earliest one of its group, so a long row of incidents that
    # only touch each other does not become one point. A lasting state touches everything: it joins the points in time of the
    # others and is one of its own only where it meets none. Returns a list of lists.
    $groups = New-Object System.Collections.Generic.List[object]; $open = New-Object System.Collections.Generic.List[object]; $groupOf = @{}
    $list = @(@($Incidents) | Sort-Object -Property @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [long]$_.EndMs } }, @{ Expression = { [int]$_.Id } })
    $only = (@($list | Where-Object { -not $_.Chronic }).Count -eq 0)
    foreach ($inc in $list) {
        if ($inc.Chronic -and -not $only) { continue }
        $into = $null; $start = [long]$inc.StartMs
        if ([int]$inc.Follows -gt 0 -and $groupOf.ContainsKey([int]$inc.Follows)) { $into = $groupOf[[int]$inc.Follows] }
        else {
            # sorted by start: a group whose first incident ended before this one began takes no more
            for ($i = $open.Count - 1; $i -ge 0; $i--) { if (([long]$open[$i][0].EndMs + $Ms) -lt $start) { $open.RemoveAt($i) } }
            if ($open.Count -gt 0) { $into = $open[0] }
        }
        if ($null -eq $into) { $into = New-Object System.Collections.Generic.List[object]; $groups.Add($into); $open.Add($into) }
        $into.Add($inc); $groupOf[[int]$inc.Id] = $into
    }
    if (-not $only) {
        $count = $groups.Count
        foreach ($inc in $list) {
            if (-not $inc.Chronic) { continue }
            $into = $null
            for ($i = 0; $i -lt $count; $i++) { if (Test-WorkerPerfGroupTouch $groups[$i][0] $inc $Ms) { $into = $groups[$i]; break } }
            if ($null -eq $into) { $into = New-Object System.Collections.Generic.List[object]; $groups.Add($into) }
            $into.Add($inc)
        }
    }
    return , $groups
}

function Get-WorkerPerfGroupServers([object[]]$Incidents) {
    # the servers of incidents, each once, ascending
    return , [int[]]@(@($Incidents) | ForEach-Object { [int]$_.Server } | Sort-Object -Unique)
}

function Get-WorkerPerfGroupRhythm {
    # The rhythm of at least three points in time, or $null: @{ Id; Value }. Id 'wander' (from server to server at similar
    # distances, Value = distance in ms), 'day' (the same time on different days, Value = minute of the day), 'hour', 'half',
    # 'halves', 'quarter' (at the full hour, always at half past, at the full and half hour, every quarter), 'every' (the
    # same distance, Value = ms). Occurrences: @{ StartMs; OffsetMinutes; Servers }[] in the order of their time.
    param([object[]]$Occurrences, $Settings)
    $list = @($Occurrences)
    if ($list.Count -lt 3) { return $null }
    $local = [long[]]@($list | ForEach-Object { [long]$_.StartMs + [long][Math]::Round([double]$_.OffsetMinutes * 60000.0) })
    $gaps = [long[]]@(for ($i = 1; $i -lt $list.Count; $i++) { [long]$list[$i].StartMs - [long]$list[$i - 1].StartMs })
    $sorted = [long[]]$gaps.Clone(); [Array]::Sort($sorted)
    $mid = [double]$sorted[[int][Math]::Floor($sorted.Length / 2)]
    $even = ($mid -gt 0)
    foreach ($g in $gaps) { if ([Math]::Abs($g - $mid) -gt ($mid * [double]$Settings.DistancePct / 100.0)) { $even = $false } }
    $names = @($list | ForEach-Object { @($_.Servers) }); $single = (@($list | Where-Object { @($_.Servers).Count -ne 1 }).Count -eq 0)
    # the distance of a time of day to the first one, around midnight as well
    $day = $script:WorkerPerfGroupDayMs
    $days = @($local | ForEach-Object { [long][Math]::Floor($_ / [double]$day) } | Sort-Object -Unique)
    if ($days.Count -eq $list.Count) {
        $delta = [long[]]@($local | ForEach-Object { $x = ($_ - $local[0]) % $day; if ($x -gt $day / 2) { $x -= $day }; if ($x -lt - $day / 2) { $x += $day }; $x })
        $lo = ($delta | Measure-Object -Minimum).Minimum; $hi = ($delta | Measure-Object -Maximum).Maximum
        if (($hi - $lo) -le 2 * [long]$Settings.DayMs) {
            $at = ($local[0] + [long](($hi + $lo) / 2)) % $day; if ($at -lt 0) { $at += $day }
            return @{ Id = 'day'; Value = [long][Math]::Round($at / 60000.0) }
        }
    }
    if ($even -and $single -and @($names | Sort-Object -Unique).Count -eq $list.Count) { return @{ Id = 'wander'; Value = [long]$mid } }
    # at the marks of the clock, at three different ones at least: three incidents around one full hour are no rhythm
    foreach ($try in @(@('hour', 60, 0), @('half', 60, 30), @('halves', 30, 0), @('quarter', 15, 0))) {
        $unit = [long]$try[1] * 60000; $fits = $true; $marks = @{}
        foreach ($t in $local) {
            $x = ($t - [long]$try[2] * 60000) % $unit; if ($x -lt 0) { $x += $unit }
            if ([Math]::Min($x, $unit - $x) -gt [long]$Settings.ClockMs) { $fits = $false; break }
            $marks[[string][Math]::Round(($t - [long]$try[2] * 60000) / [double]$unit)] = $true
        }
        if ($fits -and $marks.Count -ge 3) { return @{ Id = $try[0]; Value = 0L } }
    }
    if ($even) { return @{ Id = 'every'; Value = [long]$mid } }
    return $null
}

function New-WorkerPerfGroupIds([object[]]$Incidents) {
    # the Ids of incidents as a set
    $set = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($inc in @($Incidents)) { [void]$set.Add([int]$inc.Id) }
    return , $set
}

function New-WorkerPerfGroupRelation([string]$Kind, [object[]]$Incidents, [object[]]$Features, [string]$Class, $Settings) {
    # Kind: 'together' (at the same time on several servers), 'again' (the same at different times), 'lasting' (a lasting
    # state). Occurrences: the points in time, each with its incidents and servers.
    $list = @(@($Incidents) | Sort-Object -Property @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [int]$_.Id } })
    $times = @(@(foreach ($g in (Group-WorkerPerfGroupTimes $list ([long]$Settings.TogetherMs))) {
            # a lasting state that joined the point in time does not stretch it
            $end = ($g | Where-Object { $_.Chronic -eq $g[0].Chronic } | ForEach-Object { [long]$_.EndMs } | Measure-Object -Maximum).Maximum
            @{ StartMs = [long]$g[0].StartMs; EndMs = [long]$end; OffsetMinutes = [double]$g[0].OffsetMinutes; Servers = (Get-WorkerPerfGroupServers $g.ToArray()); Incidents = $g.ToArray() }
        }) | Sort-Object -Property @{ Expression = { [long]$_.StartMs } })
    $rhythm = $null
    if ($Kind -eq 'again') { $rhythm = Get-WorkerPerfGroupRhythm -Occurrences $times -Settings $Settings }
    return @{
        Kind = $Kind; Label = ''; Incidents = $list; Features = @($Features); Class = $Class; Grade = [int]$script:WorkerPerfGroupGrades[$Class]
        Ids = (New-WorkerPerfGroupIds $list); Occurrences = $times; Servers = (Get-WorkerPerfGroupServers $list); Rhythm = $rhythm; Also = @(); Others = @()
        Severity = [int]($list | ForEach-Object { [int]$_.Severity } | Measure-Object -Maximum).Maximum; StartMs = [long]$list[0].StartMs
    }
}

function Get-WorkerPerfGroupRelations {
    # What the incidents have in common. Incidents: with Id, Server (index), Features (ConvertTo-WorkerPerfGroupPiece);
    # ServerCount: number of servers compared. A relation needs a feature that its incidents share, except incidents at the
    # same time on several servers: they are related by the time alone, with the lowest certainty. Returns the relations in
    # the order of the page (certainty, severity, number of servers, time), labelled A1, B1, C1 by their kind.
    # Plain pipeline output: wrap calls in @(...).
    param([object[]]$Incidents, [int]$ServerCount, $Settings)
    $together = [long]$Settings.TogetherMs
    $list = @(@($Incidents) | Where-Object { $null -ne $_ } | Sort-Object -Property @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [int]$_.Id } })
    $acute = @($list | Where-Object { -not $_.Chronic })
    $relations = New-Object System.Collections.Generic.List[object]

    # the same feature: at different times, once on several servers, or as a lasting state
    $features = [ordered]@{}                                 # key -> @{ Feature; Incidents }, in the order of the first incident
    foreach ($inc in $list) {
        foreach ($f in @($inc.Features)) {
            if (-not $features.Contains($f.Key)) { $features[$f.Key] = @{ Feature = $f; Incidents = (New-Object System.Collections.Generic.List[object]) } }
            $features[$f.Key].Incidents.Add($inc)
        }
    }
    foreach ($k in $features.Keys) {
        $e = $features[$k]; $same = $e.Incidents.ToArray()
        if ($same.Count -lt 2) { continue }
        $many = ((Get-WorkerPerfGroupServers $same).Length -ge 2); $kind = ''
        if (@($same | Where-Object { -not $_.Chronic }).Count -eq 0) { if ($many -or $ServerCount -eq 1) { $kind = 'lasting' } }
        elseif ((Group-WorkerPerfGroupTimes $same $together).Count -ge 2) { $kind = 'again' }
        elseif ($many) { $kind = 'together' }
        if ($kind) { $relations.Add((New-WorkerPerfGroupRelation $kind $same @($e.Feature) $e.Feature.Class $Settings)) }
    }
    # the same lasting state without a common feature: on several servers at the same time, or of one server in several parts
    # of its course. It would overlap everything, so it takes part in no relation by time alone.
    $states = [ordered]@{}
    foreach ($inc in $list) {
        if (-not $inc.Chronic) { continue }
        $key = $inc.Situation + '|' + $inc.Resource
        if (-not $states.Contains($key)) { $states[$key] = New-Object System.Collections.Generic.List[object] }
        $states[$key].Add($inc)
    }
    foreach ($k in $states.Keys) {
        $same = $states[$k].ToArray()
        if ($ServerCount -gt 1) { $same = @(foreach ($g in (Group-WorkerPerfGroupTimes $same $together)) { if ((Get-WorkerPerfGroupServers $g.ToArray()).Length -ge 2) { $g.ToArray() } }) }
        if ($same.Count -ge 2) { $relations.Add((New-WorkerPerfGroupRelation 'lasting' $same @() 'time' $Settings)) }
    }

    # one relation for the same participants: equal ones are joined, a weaker one inside a stronger one is left out
    $kindRank = { if (@($_.Features).Count -gt 0) { [array]::IndexOf($script:WorkerPerfGroupKinds, [string]@($_.Features)[0].Kind) } else { 99 } }
    $order = @(@{ Expression = { [int]$_.Grade }; Descending = $true }, @{ Expression = { @($_.Incidents).Count }; Descending = $true }, @{ Expression = { [long]$_.StartMs } },
        @{ Expression = $kindRank }, @{ Expression = { if (@($_.Features).Count -gt 0) { [string]@($_.Features)[0].Key } else { '' } } })
    $kept = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($relations.ToArray() | Sort-Object -Property $order)) {
        $drop = $false
        foreach ($k in $kept) {
            if (-not $r.Ids.IsSubsetOf($k.Ids)) { continue }
            if ($k.Ids.Count -eq $r.Ids.Count) { $k.Features = @($k.Features) + @($r.Features); $drop = $true; break }
            if ($r.Grade -lt $k.Grade) { $drop = $true; break }
        }
        if (-not $drop) { $kept.Add($r) }
    }

    # at the same time on several servers without a common feature: only incidents no better relation explains
    $explained = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($r in $kept) { if ($r.Grade -ge 2) { $explained.UnionWith($r.Ids) } }
    $rest = @($acute | Where-Object { -not $explained.Contains([int]$_.Id) })
    if ($rest.Count -gt 0) {
        foreach ($g in (Group-WorkerPerfGroupTimes $rest $together)) {
            $some = $g.ToArray()
            if ((Get-WorkerPerfGroupServers $some).Length -lt 2) { continue }
            $ids = New-WorkerPerfGroupIds $some; $known = $false
            foreach ($k in $kept) { if ($ids.IsSubsetOf($k.Ids)) { $known = $true; break } }
            if (-not $known) { $kept.Add((New-WorkerPerfGroupRelation 'together' $some @() 'time' $Settings)) }
        }
    }
    # what else happened at the times of a relation, on another server or the same one; acute is sorted by start, longest
    # bounds how far back an incident can begin that still touches
    $starts = [long[]]@($acute | ForEach-Object { [long]$_.StartMs }); $longest = 0L
    foreach ($inc in $acute) { $l = [long]$inc.EndMs - [long]$inc.StartMs; if ($l -gt $longest) { $longest = $l } }
    foreach ($r in $kept) {
        if ($r.Kind -eq 'lasting') { continue }
        $also = [ordered]@{}
        foreach ($t in $r.Occurrences) {
            $at = [Array]::BinarySearch($starts, [long]($t.StartMs - $together - $longest)); if ($at -lt 0) { $at = -bnot $at }
            while ($at -gt 0 -and $starts[$at - 1] -eq ($t.StartMs - $together - $longest)) { $at-- }
            for (; $at -lt $starts.Length -and $starts[$at] -le ($t.EndMs + $together); $at++) {
                $inc = $acute[$at]
                if ([long]$inc.EndMs -ge ($t.StartMs - $together) -and -not $r.Ids.Contains([int]$inc.Id)) { $also[[string]$inc.Id] = $inc }
            }
        }
        $r.Also = @($also.Values)
    }
    $letters = @{ together = 'A'; again = 'B'; lasting = 'C' }; $count = @{ together = 0; again = 0; lasting = 0 }
    foreach ($r in @($kept.ToArray() | Sort-Object -Property @{ Expression = { [int]$_.Grade }; Descending = $true }, @{ Expression = { [int]$_.Severity }; Descending = $true },
                @{ Expression = { @($_.Servers).Count }; Descending = $true }, @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [int]@($_.Incidents)[0].Id } })) {
        $count[$r.Kind]++; $r.Label = $letters[$r.Kind] + [string]$count[$r.Kind]
        $r
    }
}

# ---------- report data ----------

function Get-WorkerPerfGroupWord($Texts, [string]$Key, [long]$Count, [object[]]$More = @()) {
    # A text with a number: the key with '.one' for one, else with '.many' ({0} the number, {1} ... More)
    $k = $Key + '.many'; if ($Count -eq 1) { $k = $Key + '.one' }
    return ([string]$Texts[$k] -f (@([string]$Count) + @($More)))
}

function Get-WorkerPerfGroupRhythmText($Rhythm, [int]$Times, $Texts) {
    if ($null -eq $Rhythm) { return '' }
    $value = ''
    if ($Rhythm.Id -eq 'day') { $value = '{0:00}:{1:00}' -f [Math]::Floor($Rhythm.Value / 60), ($Rhythm.Value % 60) }
    elseif ($Rhythm.Value -gt 0) { $value = Format-WorkerPerfGroupDuration $Rhythm.Value }
    return ([string]$Texts['compare.rhythm.' + $Rhythm.Id] -f $value, $Times)
}

function ConvertTo-WorkerPerfGroupRelationOut {
    # A relation for the page: its title, what is common, the certainty with its reason, the points in time, the servers it
    # does not concern (or whose value was not measured) and the first step.
    param($Relation, [object[]]$Servers, [bool]$Course, $Texts)
    $r = $Relation
    $n = @($r.Servers).Count; $times = @($r.Occurrences).Count
    $feature = $null; if (@($r.Features).Count -gt 0) { $feature = @($r.Features)[0] }
    $what = [string]@($r.Incidents)[0].Title; if ($null -ne $feature) { $what = [string]$feature.Label }
    $alike = (@(@($r.Incidents) | Where-Object { [string]$_.Title -ne $what }).Count -eq 0)
    if ($r.Kind -eq 'lasting') {
        if ($Course) { $title = [string]$Texts['compare.title.lasting.course'] -f $what, @($r.Incidents).Count } else { $title = [string]$Texts['compare.title.lasting'] -f $what, $n }
    }
    elseif ($r.Kind -eq 'again') { if ($n -gt 1) { $title = [string]$Texts['compare.title.again.servers'] -f $what, $times, $n } else { $title = [string]$Texts['compare.title.again'] -f $what, $times } }
    elseif ($null -ne $feature -or $alike) { $title = [string]$Texts['compare.title.together'] -f $what, $n }
    else { $title = [string]$Texts['compare.title.time'] -f $n }
    $reasonKey = $r.Class
    if ($r.Class -eq 'target') { $reasonKey = 'target.times'; if ($times -lt 2 -or $r.Kind -eq 'lasting') { $reasonKey = 'target.servers' }; if ($r.Kind -eq 'lasting' -and $Course) { $reasonKey = 'target.lasting' } }
    elseif ($r.Kind -eq 'lasting') { $reasonKey = 'lasting' }
    $reason = [string]$Texts['compare.reason.' + $reasonKey] -f $(if ($reasonKey -eq 'target.times') { $times } else { $n })
    $rhythm = Get-WorkerPerfGroupRhythmText $r.Rhythm $times $Texts
    # the first step: by what is common; a fixed rhythm points to something planned
    $checkKey = 'time'; $name = ''
    if ($null -ne $feature) { $checkKey = [string]$feature.Kind; $name = [string]$feature.Name; if ($feature.Kind -eq 'endpoint') { $name = [string]$feature.Name } } elseif ($r.Kind -eq 'lasting') { $checkKey = 'lasting' }
    $check = [string]$Texts['compare.check.' + $checkKey] -f $name
    if ($rhythm -and $r.Rhythm.Id -ne 'wander') { $check += ' ' + [string]$Texts['compare.check.rhythm'] }
    $others = @(for ($i = 0; $i -lt $Servers.Count; $i++) {
            if (@($r.Servers) -contains $i) { continue }
            $srv = $Servers[$i]; $kind = 'ok'; $text = [string]$Texts['compare.other.ok']
            if ($null -eq $feature) {
                $text = [string]$Texts['compare.other.time']
                if ($r.Kind -eq 'lasting') { $text = [string]$Texts['compare.other.lasting'] }
                elseif (@($r.Also | Where-Object { $_.Server -eq $i }).Count -gt 0) { $kind = 'other'; $text = [string]$Texts['compare.other.also'] }
            }
            elseif ($feature.Class -eq 'target') {
                if ($srv.Targets.ContainsKey($feature.Key)) { $text = [string]$Texts['compare.other.max'] -f (Format-WorkerPerfTextNumber ([double]$srv.Targets[$feature.Key])) } else { $kind = 'unmeasured' }
            }
            elseif (-not $srv.Measured.ContainsKey($feature.Kind) -or -not $srv.Measured[$feature.Kind]) { $kind = 'unmeasured' }
            if ($kind -eq 'unmeasured') { $text = [string]$Texts['compare.other.unmeasured'] }
            [ordered]@{ server = $i; kind = $kind; text = $text }
        })
    $values = [ordered]@{}
    foreach ($inc in $r.Incidents) {
        $v = ''; if ($null -ne $feature) { foreach ($f in @($inc.Features)) { if ($f.Key -eq $feature.Key) { $v = [string]$f.Value } } }
        $values[[string]$inc.Id] = $v
    }
    return [ordered]@{
        label = [string]$r.Label; kind = [string]$r.Kind; grade = [int]$r.Grade; certainty = [string]$Texts['compare.grade.' + [string]$r.Grade]; reason = $reason
        title = $title; common = [string[]]@(@($r.Features) | ForEach-Object { [string]$_.Label }); severity = [int]$r.Severity; servers = [int[]]@($r.Servers); rhythm = $rhythm
        times = @(@($r.Occurrences) | ForEach-Object { [ordered]@{ start = [long]$_.StartMs; end = [long]$_.EndMs; offsetMin = [double]$_.OffsetMinutes; servers = [int[]]@($_.Servers); ids = [int[]]@(@($_.Incidents) | ForEach-Object { [int]$_.Id }) } })
        values = @($values.Keys | ForEach-Object { [ordered]@{ incident = [int]$_; text = [string]$values[$_] } })
        others = $others; also = [int[]]@(@($r.Also) | ForEach-Object { [int]$_.Id }); check = $check; copy = $null
    }
}

function Get-WorkerPerfGroupTimesText($Relation, [object[]]$Servers, [bool]$Course, [bool]$WithDate, $Texts) {
    # the points in time of a relation of the page as one text: '10:00 VDA01, VDA02; 10:30 VDA03'
    $parts = @(foreach ($t in @($Relation['times'])) {
            $format = 'HH:mm'; if ($WithDate) { $format = 'dd.MM. HH:mm' }
            $text = Format-WorkerPerfGroupTime ([long]$t['start']) ([double]$t['offsetMin']) $format
            if (-not $Course) { $text += ' ' + [string]::Join(', ', [string[]]@(@($t['servers']) | ForEach-Object { [string]$Servers[$_].Name })) }
            $text
        })
    $limit = 12
    if ($parts.Count -gt $limit) { $more = $parts.Count - $limit; $parts = @($parts[0..($limit - 1)]) + @([string]$Texts['compare.copy.more'] -f $more) }
    return [string]::Join('; ', [string[]]$parts)
}

function Get-WorkerPerfGroupRelationParagraphs($Relation, [object[]]$Servers, [bool]$Course, [bool]$WithDate, $Texts) {
    # the copy text of a relation as unwrapped paragraphs. Plain pipeline output.
    $r = $Relation
    '{0} ({1}): {2}' -f $r['label'], $r['certainty'], $r['title']
    $line = [string]$Texts['compare.copy.times'] -f (Get-WorkerPerfGroupTimesText $r $Servers $Course $WithDate $Texts)
    if ($r['rhythm']) { $line += ' ' + ([string]$Texts['compare.copy.rhythm'] -f $r['rhythm']) }
    $line
    [string]$Texts['compare.copy.reason'] -f $r['reason']
    if (@($r['others']).Count -gt 0) { [string]$Texts['compare.copy.others'] -f [string]::Join('; ', [string[]]@(@($r['others']) | ForEach-Object { [string]$Servers[$_['server']].Name + ' (' + $_['text'] + ')' })) }
    [string]$Texts['compare.copy.check'] -f $r['check']
}

function New-WorkerPerfGroupData {
    # The data of the page. Period: Get-WorkerPerfGroupPeriod; Pieces: ConvertTo-WorkerPerfGroupPiece of every piece of it, in
    # its order; Runs: every recording found (also the ones left out); Folders: path -> text that names the folder;
    # Commands: path -> command of the single report; SizingCommand: for the course of one server.
    # Returns @{ Data; Paragraphs (copy text of the page); RelationParagraphs (one list per relation) }, both unwrapped.
    param($Period, [object[]]$Pieces, [object[]]$Runs, [hashtable]$Folders, [hashtable]$Commands, [string]$SizingCommand, [int]$Lost, $Thresholds, $Settings, $Texts)
    $course = ($Period.Servers.Count -eq 1)
    # one local time for the page: that of the first server (of the recording, in the course of one server)
    $segOffset = New-Object double[] $Period.Segments.Count
    for ($i = $Period.Pieces.Count - 1; $i -ge 0; $i--) { $p = $Period.Pieces[$i]; if ($p.Server -eq 0) { $segOffset[$p.Segment] = Get-WorkerPerfGroupOffset $p.Run $p.FromMs } }
    $incidents = New-Object System.Collections.Generic.List[object]
    $servers = @(foreach ($s in $Period.Servers) { @{ Name = $s.Name; Targets = @{}; Measured = @{}; Cores = 0; RamMB = 0.0; TimeService = '' } })
    $lanes = [ordered]@{}
    for ($i = 0; $i -lt $Period.Pieces.Count; $i++) {
        $p = $Period.Pieces[$i]; $x = $Pieces[$i]; $srv = $servers[$p.Server]
        foreach ($inc in $x.Incidents) { if (-not $course) { $inc.OffsetMinutes = $segOffset[$p.Segment] }; $incidents.Add($inc) }
        foreach ($k in $x.Targets.Keys) { if (-not $srv.Targets.ContainsKey($k) -or $x.Targets[$k] -gt $srv.Targets[$k]) { $srv.Targets[$k] = $x.Targets[$k] } }
        foreach ($k in $x.Measured.Keys) { if ($x.Measured[$k]) { $srv.Measured[$k] = $true } elseif (-not $srv.Measured.ContainsKey($k)) { $srv.Measured[$k] = $false } }
        $srv.Cores = $x.Cores; $srv.RamMB = $x.RamMB; if ($x.TimeService -and $srv.TimeService -ne 'Stopped') { $srv.TimeService = $x.TimeService }
        foreach ($part in $x.Parts) {
            $key = 's' + [string]$p.Server; if ($course) { $key = 'd' + [string]$part.Day }
            if (-not $lanes.Contains($key)) { $lanes[$key] = @{ Server = $p.Server; Day = [long]$part.Day; Parts = (New-Object System.Collections.Generic.List[object]) } }
            $lanes[$key].Parts.Add($part)
        }
    }
    # numbered by time, so that a number does not depend on the order of the servers
    $ordered = @($incidents.ToArray() | Sort-Object -Property @{ Expression = { [long]$_.StartMs } }, @{ Expression = { [int]$_.Server } }, @{ Expression = { [int]$_.ReportId } })
    for ($i = 0; $i -lt $ordered.Count; $i++) { $ordered[$i].Id = $i + 1 }
    Set-WorkerPerfGroupFollows $ordered $Settings.ShortMs
    $relations = @(Get-WorkerPerfGroupRelations -Incidents $ordered -ServerCount $servers.Count -Settings $Settings)
    $relationsOut = @($relations | ForEach-Object { ConvertTo-WorkerPerfGroupRelationOut -Relation $_ -Servers $servers -Course $course -Texts $Texts })
    $related = @{}; foreach ($r in $relations) { foreach ($inc in $r.Incidents) { $related[[int]$inc.Id] = $true } }
    $singles = [int[]]@($ordered | Where-Object { -not $related.ContainsKey([int]$_.Id) } | ForEach-Object { [int]$_.Id })

    $from = [long]$Period.Segments[0].FromMs; $to = [long]$Period.Segments[$Period.Segments.Count - 1].ToMs
    $length = Get-WorkerPerfGroupLength $Period.Segments
    $offFrom = $segOffset[0]; $offTo = $segOffset[$segOffset.Length - 1]
    $used = @(@($Runs) | Where-Object { $_.Reason -eq '' }); $left = @(@($Runs) | Where-Object { $_.Reason -ne '' })

    # situation: the worst incident gives the state, the relations give the sentence
    $worst = 0; foreach ($inc in $ordered) { if ($inc.Severity -gt $worst) { $worst = [int]$inc.Severity } }
    $state = @('green', 'yellow', 'red')[$worst]
    if ($ordered.Count -eq 0) { $sentence = [string]$Texts['compare.situation.none' + $(if ($course) { '.course' } else { '' })] }
    elseif ($relations.Count -eq 0) { $sentence = Get-WorkerPerfGroupWord $Texts ('compare.situation.singles' + $(if ($course) { '.course' } else { '' })) $singles.Length }
    else {
        $counts = @(foreach ($g in 3, 2, 1) { $c = @($relations | Where-Object { $_.Grade -eq $g }).Count; if ($c -gt 0) { [string]$c + ' ' + [string]$Texts['compare.grade.' + $g] } })
        $sentence = (Get-WorkerPerfGroupWord $Texts 'compare.situation.relations' $relations.Count @([string]::Join(', ', [string[]]$counts))) + ' ' + ([string]$Texts['compare.situation.first'] -f $relationsOut[0]['title'])
        if ($singles.Length -gt 0) { $sentence += ' ' + (Get-WorkerPerfGroupWord $Texts 'compare.situation.rest' $singles.Length) }
    }

    $notes = New-Object System.Collections.Generic.List[object]
    if ($length -lt [long]$Settings.ShortMs) { $notes.Add([ordered]@{ kind = 'warn'; text = ([string]$Texts['compare.note.short'] -f [string][long][Math]::Round($Settings.ShortMs / 60000.0)) }) }
    if (-not $course) {
        foreach ($s in $servers) { if ($s.TimeService -eq 'Stopped') { $notes.Add([ordered]@{ kind = 'warn'; text = ([string]$Texts['compare.note.timeservice'] -f $s.Name) }) } }
        $offsets = @(@($Period.Pieces) | Where-Object { $_.Segment -eq 0 } | ForEach-Object { Get-WorkerPerfGroupOffset $_.Run $_.FromMs } | Sort-Object -Unique)
        if ($offsets.Count -gt 1) {
            $sign = '+'; if ($offFrom -lt 0) { $sign = '-' }; $abs = [Math]::Abs($offFrom)
            $notes.Add([ordered]@{ kind = 'info'; text = ([string]$Texts['compare.note.offsets'] -f $servers[0].Name, ('UTC{0}{1:00}:{2:00}' -f $sign, [Math]::Floor($abs / 60), ($abs % 60))) })
        }
        $notes.Add([ordered]@{ kind = 'info'; text = [string]$Texts['compare.note.clock'] })
    }
    if ($Lost -gt 0) { $notes.Add([ordered]@{ kind = 'warn'; text = (Get-WorkerPerfGroupWord $Texts 'compare.note.lost' $Lost) }) }
    if ($left.Count -gt 0) { $notes.Add([ordered]@{ kind = 'warn'; text = (Get-WorkerPerfGroupWord $Texts 'compare.note.skipped' $left.Count) }) }

    $rowIds = @($script:WorkerPerfGroupRowIds) + @('sessions')
    $lanesOut = @(foreach ($k in @($lanes.Keys | Sort-Object -Property @{ Expression = { [long]$lanes[$_].Day * $(if ($course) { 1 } else { 0 }) } }, @{ Expression = { [int]$lanes[$_].Server } })) {
            $lane = $lanes[$k]; $rows = Join-WorkerPerfGroupRows $lane.Parts.ToArray()
            $label = [string]$servers[$lane.Server].Name; $dayMs = $null
            if ($course) { $dayMs = [long]$lane.Day * $script:WorkerPerfGroupDayMs; $label = Format-WorkerPerfGroupTime $dayMs 0 'dd.MM.yyyy' }
            [ordered]@{ label = $label; server = [int]$lane.Server; day = $dayMs
                rows = @($rowIds | ForEach-Object { $r = $rows[$_]
                        [ordered]@{ id = $_; measured = [bool]$r.Measured; avg = $(if ($null -ne $r.Avg) { [Math]::Round([double]$r.Avg, 2) } else { $null }); max = $(if ($null -ne $r.Max) { [Math]::Round([double]$r.Max, 2) } else { $null }); severity = [int]$r.Status } }) }
        })
    $rowsOut = @(foreach ($id in $rowIds) {
            $unit = ''; $goal = ''; if ($Thresholds.Contains($id)) { $unit = [string]$Thresholds[$id].unit; $goal = [string]$Thresholds[$id].ideal }
            [ordered]@{ id = $id; label = [string]$Texts['compare.row.' + $id]; unit = $unit; goal = $goal }
        })
    $runsOut = @(foreach ($r in $used) {
            $mine = @(@($Period.Pieces) | Where-Object { [object]::ReferenceEquals($_.Run, $r) }); $all = Get-WorkerPerfGroupLength $r.Spans; $kept = Get-WorkerPerfGroupLength $mine
            $last = [long]$r.Spans[$r.Spans.Count - 1].ToMs
            [ordered]@{ server = [string]$r.Server; folder = [string]$Folders[$r.Path]; from = [long]$r.Spans[0].FromMs; to = $last
                offsetFrom = (Get-WorkerPerfGroupOffset $r ([long]$r.Spans[0].FromMs)); offsetTo = (Get-WorkerPerfGroupOffset $r $last)
                usedText = (Format-WorkerPerfGroupDuration $kept); droppedText = $(if (($all - $kept) -ge 30000) { Format-WorkerPerfGroupDuration ($all - $kept) } else { '' }); command = [string]$Commands[$r.Path] }
        })
    $data = [ordered]@{
        meta = [ordered]@{
            kind = $(if ($course) { 'course' } else { 'servers' }); server = $(if ($course) { [string]$servers[0].Name } else { '' }); servers = $servers.Count; recordings = $used.Count; from = $from; to = $to; offsetFrom = $offFrom; offsetTo = $offTo
            lengthText = (Format-WorkerPerfGroupDuration $length); togetherMs = [long]$Settings.TogetherMs; generated = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); mask = $null
            simulated = (@($Pieces | Where-Object { $_.Simulated }).Count -gt 0)
        }
        lagebild = [ordered]@{ state = $state; symbol = [string]$Texts['state.' + $state + '.symbol']; word = [string]$Texts['state.' + $state + '.word']; text = $sentence }
        notes = $notes.ToArray()
        segments = @(for ($i = 0; $i -lt $Period.Segments.Count; $i++) { [ordered]@{ from = [long]$Period.Segments[$i].FromMs; to = [long]$Period.Segments[$i].ToMs; offsetMin = $segOffset[$i] } })
        servers = @($servers | ForEach-Object { [ordered]@{ name = [string]$_.Name; cores = [int]$_.Cores; ramGB = [Math]::Round([double]$_.RamMB / 1024.0, 1) } })
        rows = $rowsOut; lanes = $lanesOut
        incidents = @($ordered | ForEach-Object { [ordered]@{ id = [int]$_.Id; server = [int]$_.Server; start = [long]$_.StartMs; end = [long]$_.EndMs; offsetMin = [double]$_.OffsetMinutes
                    chronic = [bool]$_.Chronic; severity = [int]$_.Severity; edge = [bool]$_.Edge; type = [string]$_.Type; resource = [string]$_.Resource; title = [string]$_.Title; text = [string]$_.Text; check = [string]$_.Check } })
        relations = $relationsOut; singles = $singles
        runs = $runsOut
        skipped = @($left | ForEach-Object { [ordered]@{ folder = [string]$Folders[$_.Path]; text = [string]$Texts['compare.skipped.' + $_.Reason] } })
        sizingCommand = $SizingCommand; copy = [ordered]@{ named = $null; anonymous = $null }
    }

    # copy texts, as unwrapped paragraphs
    $withDate = ((Format-WorkerPerfGroupTime $from $offFrom 'dd.MM.yyyy') -ne (Format-WorkerPerfGroupTime $to $offTo 'dd.MM.yyyy'))
    $relationParagraphs = New-Object System.Collections.Generic.List[object]
    foreach ($r in $relationsOut) { $relationParagraphs.Add([string[]]@(Get-WorkerPerfGroupRelationParagraphs $r $servers $course $withDate $Texts)) }
    $lines = New-Object System.Collections.Generic.List[string]
    $toFormat = 'HH:mm'; if ($withDate) { $toFormat = 'dd.MM.yyyy HH:mm' }
    $names = [string]::Join(', ', [string[]]@($servers | ForEach-Object { [string]$_.Name }))
    $lines.Add(([string]$Texts['compare.copy.head' + $(if ($course) { '.course' } else { '' })] -f $names, (Format-WorkerPerfGroupTime $from $offFrom), (Format-WorkerPerfGroupTime $to $offTo $toFormat), $data['meta']['lengthText']))
    $lines.Add($data['lagebild']['word'] + ': ' + $sentence)
    foreach ($p in $relationParagraphs) { foreach ($l in $p) { $lines.Add($l) } }
    foreach ($n in $notes) { $lines.Add([string]$Texts['compare.copy.note'] -f $n['text']) }
    return @{ Data = $data; Paragraphs = $lines.ToArray(); RelationParagraphs = $relationParagraphs.ToArray() }
}

# ---------- the report ----------

function Get-WorkerPerfGroupCommand([string]$Script, [string]$Paths, $Files, [bool]$LeafOnly) {
    # the command of another report, with the files the caller gave
    $cmd = '.\' + $Script + ' -Path ' + $Paths
    foreach ($name in @($Files.Keys)) { $f = [string]$Files[$name]; if ($LeafOnly) { $f = Split-Path -Leaf $f }; $cmd += ' -' + $name + ' ' + "'" + $f.Replace("'", "''") + "'" }
    return $cmd
}

function New-WorkerPerfGroupReport {
    # The report over several recordings: checks, evaluates every piece with the report script itself (-GroupSink, so the
    # incidents are those of the single report), relates the incidents, masks and writes the page. Runs: all recordings of
    # the folder (Find-WorkerPerfGroupRuns). Files: the catalogue files the caller gave, by parameter name. Returns the
    # written file.
    param([string]$ScriptPath, [object[]]$Runs, [string]$OutFile, [datetime]$From = [datetime]::MinValue, [datetime]$To = [datetime]::MaxValue, $Files, [string]$ThresholdFile, [string]$RoleFile,
        $Settings, [string]$Mask, [string]$MaskMapFile)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $root = Split-Path -Parent $ScriptPath
    $template = Join-Path $root 'group-template.html'
    if (-not (Test-Path -LiteralPath $template)) { throw "Vorlage nicht gefunden: $template" }
    $used = @(@($Runs) | Where-Object { $_.Reason -eq '' })

    # the files to write, checked before the evaluation; a recording is never changed
    $outDir = Split-Path -Parent $OutFile
    if ($outDir -and -not (Test-Path -LiteralPath $outDir -PathType Container)) { throw "Ausgabeordner '$outDir' nicht gefunden." }
    if ($Mask -eq 'Alles') {
        foreach ($r in $used) { if ((Split-Path -Leaf $OutFile).IndexOf($r.Server, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw 'Der Dateiname des Berichts nennt einen Server; bei -Mask Alles bitte einen anderen Namen waehlen.' } }
    }
    if ($MaskMapFile) {
        if (-not $Mask) { throw '-MaskMapFile setzt -Mask voraus.' }
        $mapFull = [IO.Path]::GetFullPath($MaskMapFile)
        if ([string]::Equals($mapFull, [IO.Path]::GetFullPath($OutFile), [StringComparison]::OrdinalIgnoreCase)) { throw '-MaskMapFile darf nicht die Berichtsdatei sein.' }
        $mapDir = Split-Path -Parent $mapFull
        if ($mapDir -and -not (Test-Path -LiteralPath $mapDir -PathType Container)) { throw "Ordner der Zuordnungsdatei '$mapDir' nicht gefunden." }
        foreach ($r in @($Runs)) {
            $inside = [IO.Path]::GetFullPath($r.Path).TrimEnd([char[]]@('\', '/')) + [IO.Path]::DirectorySeparatorChar
            if ([IO.File]::Exists($mapFull) -and $mapFull.StartsWith($inside, [StringComparison]::OrdinalIgnoreCase)) { throw "-MaskMapFile nennt die Datei '$mapFull' einer Aufzeichnung; die Aufzeichnung wird nie veraendert: bitte eine Datei ausserhalb waehlen." }
        }
    }
    $thresholds = Read-WorkerPerfThresholds $ThresholdFile
    $roles = @(Read-WorkerPerfRoles $RoleFile)
    $texts = Read-WorkerPerfTexts (Join-Path $root 'texts.de.json')
    $own = Read-WorkerPerfTexts (Join-Path $root 'compare.de.json')
    foreach ($k in $own.Keys) { $texts[$k] = $own[$k] }
    $eventConfig = Read-WorkerPerfEventConfig (Join-Path $root 'events.json')

    # evaluated piece by piece; a recording that gives nothing is left out and the time determined again without it, a part that
    # cannot be evaluated is left out on every server
    $done = @{}; $failed = @{}; $call = @{}; foreach ($name in $Files.Keys) { $call[$name] = $Files[$name] }
    $pieceKey = { param($Piece) '{0}|{1}|{2}' -f $Piece.Run.Path, $Piece.FromMs, $Piece.ToMs }
    while ($true) {
        $period = Get-WorkerPerfGroupPeriod -Runs $used -Settings $Settings -From $From -To $To
        if ($period.Segments.Count -eq 0) {
            $lines = @($period.Servers | ForEach-Object { '  {0}: {1} bis {2}' -f $_.Name, (Format-WorkerPerfGroupTime $_.FromMs $_.OffsetMinutes), (Format-WorkerPerfGroupTime $_.ToMs $_.OffsetMinutes) })
            $what = 'Es gibt keinen Zeitraum, der auf allen Servern gemessen ist:'; if ($period.Servers.Count -eq 1) { $what = 'Im gewaehlten Zeitraum liegt keine Messung:' }
            throw ($what + [Environment]::NewLine + [string]::Join([Environment]::NewLine, [string[]]$lines))
        }
        $course = ($period.Servers.Count -eq 1)
        $first = $period.Segments[0]; $last = $period.Segments[$period.Segments.Count - 1]
        $offset = Get-WorkerPerfGroupOffset $period.Pieces[0].Run $first.FromMs
        # the end with its date only when it is another day
        $until = Format-WorkerPerfGroupTime $last.ToMs $offset
        if ($until.Substring(0, 10) -eq (Format-WorkerPerfGroupTime $first.FromMs $offset 'dd.MM.yyyy')) { $until = $until.Substring(11) }
        Write-Host ('{0} Server, {1} Aufzeichnungen, {2} {3} bis {4} ({5})' -f $period.Servers.Count, $used.Count, $(if ($course) { 'gemessen' } else { 'gemeinsam' }),
            (Format-WorkerPerfGroupTime $first.FromMs $offset), $until, (Format-WorkerPerfGroupDuration (Get-WorkerPerfGroupLength $period.Segments)))

        for ($i = 0; $i -lt $period.Pieces.Count; $i++) {
            $p = $period.Pieces[$i]; $key = & $pieceKey $p
            if ($done.ContainsKey($key) -or $failed.ContainsKey($key)) { continue }
            Write-Host ('Werte {0} von {1} aus: {2}, {3} bis {4}' -f ($i + 1), $period.Pieces.Count, $p.Run.Server, (Format-WorkerPerfGroupTime $p.FromMs $offset), (Format-WorkerPerfGroupTime $p.ToMs $offset 'HH:mm'))
            $sink = New-Object System.Collections.Generic.List[object]
            # -To includes the whole millisecond of the last tick
            $call['Path'] = $p.Run.Path; $call['GroupSink'] = $sink
            $call['From'] = ConvertTo-WorkerPerfGroupWall $p.FromMs (Get-WorkerPerfGroupOffset $p.Run $p.FromMs)
            $call['To'] = (ConvertTo-WorkerPerfGroupWall $p.ToMs (Get-WorkerPerfGroupOffset $p.Run $p.ToMs)).AddTicks(9999)
            try {
                [void](& $ScriptPath @call 6>$null)
                $done[$key] = ConvertTo-WorkerPerfGroupPiece -Sink $sink[0] -Piece $p -Thresholds $thresholds -Texts $texts -EventConfig $eventConfig -ByDay $course
            }
            catch { $failed[$key] = $_.Exception.Message }
            $sink.Clear()
        }
        $bad = @($period.Pieces | Where-Object { $failed.ContainsKey((& $pieceKey $_)) })
        if ($bad.Count -eq 0) { break }
        $broken = @(foreach ($r in $used) {
                $mine = @($period.Pieces | Where-Object { [object]::ReferenceEquals($_.Run, $r) })
                if ($mine.Count -gt 0 -and @($mine | Where-Object { $done.ContainsKey((& $pieceKey $_)) }).Count -eq 0) { $r }
            })
        if ($broken.Count -eq 0) { break }
        foreach ($r in $broken) {
            $r.Reason = 'failed'; $p = @($bad | Where-Object { [object]::ReferenceEquals($_.Run, $r) })[0]
            Write-Host ('Ausgelassen: {0} ({1})' -f $r.Folder, $failed[(& $pieceKey $p)])
        }
        $used = @($used | Where-Object { $_.Reason -eq '' })
        if ($used.Count -lt 2) { throw ("Es bleiben weniger als zwei Aufzeichnungen, die sich auswerten lassen. Die Aufzeichnung '{0}': {1}" -f $p.Run.Path, $failed[(& $pieceKey $p)]) }
    }
    $lost = 0
    if ($bad.Count -gt 0) {
        $gone = @($bad | ForEach-Object { [int]$_.Segment } | Sort-Object -Unique); $lost = $gone.Count
        $left = @(for ($g = 0; $g -lt $period.Segments.Count; $g++) { if ($gone -notcontains $g) { $g } })
        if ($left.Count -eq 0) { throw ("Kein Abschnitt laesst sich auf allen Servern auswerten: {0}" -f $failed[(& $pieceKey $bad[0])]) }
        $period.Segments = @($left | ForEach-Object { $period.Segments[$_] })
        $period.Pieces = @(foreach ($p in $period.Pieces) { $g = [array]::IndexOf($left, [int]$p.Segment); if ($g -ge 0) { $p.Segment = $g; $p } })
        Write-Host ('Ausgelassen: {0} Abschnitt(e), nicht auf jedem Server auswertbar' -f $lost)
    }
    $pieces = New-Object System.Collections.Generic.List[object]
    foreach ($p in $period.Pieces) { $x = $done[(& $pieceKey $p)]; foreach ($inc in $x.Incidents) { $inc.Server = [int]$p.Server; $inc.Segment = [int]$p.Segment }; $pieces.Add($x) }

    # A masked report names a folder only by the name the collector gave it: another name may hold what no replacement covers.
    $folders = @{}; $commands = @{}
    $quote = { param([string]$Text) "'" + $Text.Replace("'", "''") + "'" }
    foreach ($r in @($Runs)) {
        $shown = [string]$r.Folder; $path = [string]$r.Path
        if ($Mask) {
            $m = [regex]::Match($r.Folder, '^(.+)_\d{8}-\d{6}$')
            if ($r.Reason -eq 'meta' -or -not $m.Success -or -not [string]::Equals($m.Groups[1].Value, $r.Server, [StringComparison]::OrdinalIgnoreCase)) { $shown = [string]$texts['mask.other'] }
            $path = $shown
        }
        $folders[$r.Path] = $shown
        $commands[$r.Path] = Get-WorkerPerfGroupCommand 'New-WorkerPerfReport.ps1' (& $quote $path) $Files ([bool]$Mask)
        $r['Shown'] = $path
    }
    $sizingCommand = ''
    if ($course) {
        # the sizing report knows all files but those of the health picture
        $sizingFiles = [ordered]@{}; foreach ($name in $Files.Keys) { if ($name -ne 'HealthFile') { $sizingFiles[$name] = $Files[$name] } }
        $sizingCommand = Get-WorkerPerfGroupCommand 'New-WorkerPerfSizingReport.ps1' ([string]::Join(', ', [string[]]@($used | ForEach-Object { & $quote $_.Shown }))) $sizingFiles ([bool]$Mask)
    }
    $built = New-WorkerPerfGroupData -Period $period -Pieces $pieces.ToArray() -Runs $Runs -Folders $folders -Commands $commands -SizingCommand $sizingCommand -Lost $lost -Thresholds $thresholds -Settings $Settings -Texts $texts
    $data = $built.Data

    # the names of all recordings with a readable head, also of those left out
    $named = [string[]]@(@($Runs) | Where-Object { $_.Reason -ne 'meta' } | ForEach-Object { [string]$_.Path })
    $labels = @($roles | ForEach-Object { [string]$_.label })
    $maskObj = $null; $relationCount = @($data['relations']).Count
    if ($Mask) {
        $maskObj = New-WorkerPerfMask -Path $named -Level $Mask -Texts $texts -RoleLabels $labels -EventConfig $eventConfig
        $data['copy']['named'] = $built.Paragraphs
        for ($i = 0; $i -lt $relationCount; $i++) { $data['relations'][$i]['copy'] = [ordered]@{ named = $built.RelationParagraphs[$i]; anonymous = $null } }
        $data = Protect-WorkerPerfReportData $data $maskObj
        foreach ($c in @(, $data['copy']) + @(@($data['relations']) | ForEach-Object { $_['copy'] })) { $c['named'] = Format-WorkerPerfCopyLines ([string[]]@($c['named'])) }
        $data['meta']['mask'] = $Mask
    }
    else {
        $anonymous = New-WorkerPerfMask -Path $named -Level 'Alles' -Texts $texts -RoleLabels $labels -EventConfig $eventConfig
        $both = { param([string[]]$Lines) [ordered]@{ named = Format-WorkerPerfCopyLines $Lines; anonymous = Format-WorkerPerfCopyLines ([string[]]@($Lines | ForEach-Object { ConvertTo-WorkerPerfAnonymousText $_ $anonymous })) } }
        $data['copy'] = & $both $built.Paragraphs
        for ($i = 0; $i -lt $relationCount; $i++) { $data['relations'][$i]['copy'] = & $both $built.RelationParagraphs[$i] }
    }
    Write-Host 'Schreibe Bericht ...'
    Write-WorkerPerfPage $template $data $OutFile
    if ($MaskMapFile) {
        try { Save-WorkerPerfMaskMap -Mask $maskObj -Path $MaskMapFile }
        catch { throw ("Bericht geschrieben ({0}), die Zuordnungsdatei '{1}' aber nicht: {2}" -f $OutFile, $MaskMapFile, $_.Exception.Message) }
    }
    $timer.Stop()
    Write-Host ('Bericht erstellt in {0} s: {1}' -f $timer.Elapsed.TotalSeconds.ToString('0.0', $inv), $OutFile)
    Write-Host ('  {0} Vorfaelle, {1} Zusammenhaenge' -f @($data['incidents']).Count, $relationCount)
    if ($Mask) {
        Write-Host ('  maskiert (Stufe {0}): {1} Namen ersetzt' -f $Mask, @($maskObj.Entries).Count)
        $words = @(Get-WorkerPerfMaskVocabularyHits -Mask $maskObj -Texts $texts -Units @($thresholds.Values | ForEach-Object { [string]$_.unit }))
        if ($words.Count -gt 0) { Write-Host ('  Hinweis: Namen gleichen Woertern des Berichts ({0}); Saetze mit diesen Woertern sind entstellt und koennen den Namen verraten.' -f [string]::Join(', ', [string[]]$words)) }
        if ($MaskMapFile) { Write-Host ('  Zuordnung der Ersatznamen: {0}' -f $MaskMapFile) }
    }
    Get-Item -LiteralPath $OutFile
}
