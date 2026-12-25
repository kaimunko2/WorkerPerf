#Requires -Version 5.1

<#
.SYNOPSIS
    Builds a self-contained, offline HTML report from a WorkerPerf capture folder (format 3, as
    Start-WorkerPerfCapture.ps1 writes it; captures of the older format are read as well).

.DESCRIPTION
    Reads the capture with Import-WorkerPerfRun, rates every measurement series against the
    thresholds, groups the findings into incidents, attributes them to sessions, applications
    and processes and writes one HTML file that embeds all data as JSON.

    A capture of a quick run (Start-WorkerPerfCapture -HealthOnly) has no measurement: it gets a health report with the
    health picture, the lookback and the print driver list. -From, -To, -FocusUser, -ReportedTime and -TopProcesses
    are refused for it; every other parameter applies (-OutFile, -ThresholdFile for the event settings and the labels of
    the sources, -RoleFile, -GuidanceFile, -AppsFile, -HealthFile, -Mask, -MaskMapFile).

    The health picture of the server (health.json, read once at the start of the capture; none when the capture
    left it out with -Skip Zustand or predates it) is rated against the catalogue health.de.json (-HealthFile) and
    shown as the row "Zustand des Servers" with an area view, as the section "Dazu im Zustandsbild" of an incident
    and as the tab "Zustand" of the expert view.

    Every incident with a CPU or memory finding, and every input delay without a bottleneck, gets the class of its
    cause from the catalogue sizing.de.json (-SizingFile): the VMware host, the performance per core, one
    application, a one-off run, capacity, or one of the memory classes. The incident view shows it as the line
    "Einordnung", the copy text carries it, and the expert view has the tiles of the strongest core, the busy cores
    and the performance share. Several recordings of one server are compared by New-WorkerPerfSizingReport.ps1.

    A folder with several recordings (directly or one level deeper) gets one report that compares them: the time all
    servers have measured, or the whole course when the recordings are of one server, and what the incidents have in
    common. -FocusUser, -ReportedTime and -TopProcesses apply to a single recording only. With one recording in the
    folder the report is the one of that recording.

    Thresholds and roles are read at analysis time: a capture can be re-evaluated with changed
    files. Runs on Windows PowerShell 5.1 and PowerShell 7 (any platform).

.PARAMETER Path
    Capture folder (contains meta.json, ticks.csv, snapshots.csv, ...), or a folder with several of them.

.PARAMETER OutFile
    Target file. Default: <Path>\report.html

.PARAMETER From
    Only analyse measurements at or after this time, as local time of the measured server
    (like -ReportedTime and every time the report shows).

.PARAMETER To
    Only analyse measurements at or before this time, as local time of the measured server.

.PARAMETER ThresholdFile
    Threshold file. Default: thresholds.json next to this script.

.PARAMETER RoleFile
    Role file. Default: roles.json next to this script.

.PARAMETER GuidanceFile
    Guidance catalogue (situations, checks, remedies, texts of the guided report). Default: guidance.de.json next to
    this script. It is checked before the capture is read; an error names the entry and the field.

.PARAMETER SizingFile
    Catalogue of the size of the server (the classes of a CPU or memory bottleneck, their limits and sources). Default:
    sizing.de.json next to this script. It is checked before the capture is read; an error names part and field.

.PARAMETER AppsFile
    Application list (standard applications and the name patterns of their processes; the guidance catalogue has steps
    for them under the conditions app.<key>; the health picture rates the applications with installed and probes by the
    checks of its area apps). Default: apps.json next to this script. Like the catalogues it is checked before the capture
    is read; an error names the application and the field. The copy apps.json in the capture is not read.

.PARAMETER HealthFile
    Catalogue of the health picture (areas, thresholds, checks and texts of the state of the server read at the start of
    the capture). Default: health.de.json next to this script. It is checked against the application list before the
    capture is read; an error names the check and the field.

.PARAMETER FocusUser
    User who reported the problem (User or Domain\User, case-insensitive).

.PARAMETER ReportedTime
    Reported time of the problem, as local time of the measured server. Before the capture it selects the events of
    the days before within 15 minutes (each at the local time of its own day).

.PARAMETER TopProcesses
    Number of individual processes (by CPU time and by peak memory each) kept in the report.

.PARAMETER Mask
    Replaces names in the report (the capture itself is never changed). Personen: users, clients and account SIDs.
    Alles: also servers (the worker included), shares, domains, addresses and printers. In both levels the message
    texts of events and the command lines are left out. The replacement names are taken from the whole capture, so
    every report of one capture, with or without -From/-To, uses the same ones. With Alles the file name of -OutFile
    must not name the worker. A -FocusUser that the capture does not name is shown as "(Name entfernt)". The console
    names the replacement names of names that equal a word of the report (their sentences are garbled).

.PARAMETER MaskMapFile
    Only with -Mask: writes the real names and their replacement names to this JSON file (UTF-8), after the report was
    written. The file holds the real names: keep it with you and do not pass it on with the report. Its folder must
    exist, and it must not name an existing file in the capture folder (both checked before the run).

.EXAMPLE
    .\New-WorkerPerfReport.ps1 -Path D:\WorkerPerf\VDA01_20260101-080000

.EXAMPLE
    .\New-WorkerPerfReport.ps1 -Path .\run -OutFile .\bericht.html -Mask Alles -MaskMapFile .\bericht.maskmap.json

.EXAMPLE
    .\New-WorkerPerfReport.ps1 -Path .\run -FocusUser 'CONTOSO\mmuster' -ReportedTime '2026-01-01 10:15'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)][string]$Path,
    [string]$OutFile,
    [datetime]$From = [datetime]::MinValue,
    [datetime]$To = [datetime]::MaxValue,
    [string]$ThresholdFile,
    [string]$RoleFile,
    [string]$GuidanceFile,
    [string]$SizingFile,
    [string]$AppsFile,
    [string]$HealthFile,
    [string]$FocusUser,
    [datetime]$ReportedTime,
    [ValidateRange(10, 2000)][int]$TopProcesses = 150,
    [ValidateSet('Personen', 'Alles')][string]$Mask,
    [string]$MaskMapFile,
    # only for the comparison of several recordings (WorkerPerf.Group.ps1), which calls this script for each of them: the
    # evaluated recording goes into this list and no report is written
    [Parameter(DontShow = $true)][object]$GroupSink
)

# Where AppLocker or WDAC puts the console into ConstrainedLanguage, .NET types fail with errors that do not name
# the cause. This check uses nothing that the restricted mode forbids.
$languageMode = "$($ExecutionContext.SessionState.LanguageMode)"
if ($languageMode -ne 'FullLanguage') {
    throw "WorkerPerf benoetigt den PowerShell-Sprachmodus FullLanguage; aktiv ist $languageMode. AppLocker oder WDAC schraenkt diese Konsole ein: bitte eine uneingeschraenkte administrative Konsole verwenden."
}

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$nan = [double]::NaN

. (Join-Path $PSScriptRoot 'WorkerPerf.Common.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.EventConfig.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Events.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Load.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Findings.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Guidance.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Sizing.ps1')
. (Join-Path $PSScriptRoot 'WorkerPerf.Health.ps1')
# the masking: a masked run masks the report data; without -Mask the report uses it only for the copy texts without names
# (one mask of level Alles and its replacing, never Protect-WorkerPerfReportData or Clear-WorkerPerfReportFreeText).
. (Join-Path $PSScriptRoot 'WorkerPerf.Mask.ps1')
# the JSON writer of the report data and the writing of the page (shared with the sizing report)
. (Join-Path $PSScriptRoot 'WorkerPerf.Page.ps1')
# the comparison of several recordings of a folder
. (Join-Path $PSScriptRoot 'WorkerPerf.Group.ps1')
# The level in the spelling of the set (ValidateSet takes any case), as the report data carries it.
if ($Mask) {
    if ($Mask -eq 'Alles') { $Mask = 'Alles' } else { $Mask = 'Personen' }
}

#region ---------- helpers ----------------------------------------------------------------

function New-JsonSeries([double[]]$Values, [int]$Decimals, [int]$Start = 0, [int]$End = -1) {
    # JSON array of $Values[$Start..$End], rounded; NaN and infinity become null.
    if ($End -lt 0) { $End = $Values.Length - 1 }
    $sb = New-Object System.Text.StringBuilder (($End - $Start + 1) * 6 + 2)
    [void]$sb.Append('[')
    $pinf = [double]::PositiveInfinity; $ninf = [double]::NegativeInfinity
    for ($i = $Start; $i -le $End; $i++) {
        if ($i -gt $Start) { [void]$sb.Append(',') }
        $v = $Values[$i]
        if ($v -eq 0) { [void]$sb.Append('0') }
        elseif ($v -ne $v -or $v -eq $pinf -or $v -eq $ninf) { [void]$sb.Append('null') }
        else { [void]$sb.Append([Math]::Round($v, $Decimals).ToString($inv)) }
    }
    [void]$sb.Append(']')
    return $sb
}

function New-JsonIntegers($Values) {
    # JSON array of integer values (int[] or long[]).
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('[')
    $first = $true
    foreach ($v in $Values) {
        if (-not $first) { [void]$sb.Append(',') }
        $first = $false
        [void]$sb.Append(([long]$v).ToString($inv))
    }
    [void]$sb.Append(']')
    return $sb
}

function Get-Round($Value, [int]$Decimals) {
    # Rounded number, or $null for $null, NaN and infinity.
    if ($null -eq $Value) { return $null }
    $d = [double]$Value
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { return $null }
    return [Math]::Round($d, $Decimals)
}

function Get-Stats([double[]]$Values) {
    # avg / 95th percentile / max of the given values (NaN values must be removed by the caller)
    if ($Values.Length -eq 0) { return @{ Avg = $nan; P95 = $nan; Max = $nan } }
    $sorted = [double[]]$Values.Clone()
    [Array]::Sort($sorted)
    $sum = 0.0
    foreach ($v in $sorted) { $sum += $v }
    $idx = [int][Math]::Ceiling(0.95 * $sorted.Length) - 1
    if ($idx -lt 0) { $idx = 0 }
    return @{ Avg = $sum / $sorted.Length; P95 = $sorted[$idx]; Max = $sorted[$sorted.Length - 1] }
}

function Get-CleanStats([double[]]$Values) {
    $l = New-Object System.Collections.Generic.List[double]
    foreach ($v in $Values) { if ($v -eq $v -and -not [double]::IsInfinity($v)) { $l.Add($v) } }
    return Get-Stats $l.ToArray()
}

function Get-MetaValue([string]$Name) {
    # Optional meta.json field: $null when missing.
    return (Get-WorkerPerfField $model.Meta $Name)
}

function ConvertTo-ReportGuardMs($Time) {
    # A time of meta.json (text or, with newer PowerShell, a date) in Unix milliseconds; $null when it is neither.
    if ($Time -is [datetime]) { return ([DateTimeOffset]$Time).ToUnixTimeMilliseconds() }
    $at = ConvertTo-WorkerPerfTimestamp ([string]$Time)
    if ($null -eq $at) { return $null }
    return $at.ToUnixTimeMilliseconds()
}

function Get-TimeMean([double[]]$Values) {
    # Mean over time of a snapshot series (NaN = no value): every snapshot weighs the seconds it stands for, see
    # $snapWeight. Without a value NaN; where the snapshots with a value stand for no time, their plain mean.
    $sum = 0.0; $sec = 0.0; $plain = 0.0; $n = 0
    for ($i = 0; $i -lt $Values.Length; $i++) {
        $v = $Values[$i]
        if ($v -ne $v -or [double]::IsInfinity($v)) { continue }
        $sum += $v * $snapWeight[$i]; $sec += $snapWeight[$i]; $plain += $v; $n++
    }
    if ($sec -gt 0) { return $sum / $sec }
    if ($n -gt 0) { return $plain / $n }
    return $nan
}

function Get-EntitySummary($Entity) {
    # Statistics and snapshot-grid series of a group of processes (a session or an application), taken over the
    # snapshots in which the group had at least one living process. The means (CPU, working set, private bytes, number
    # of processes) are means over time, see $snapWeight; the percentile and the maximum are those of the snapshots.
    $cpuPct = New-WorkerPerfNanArray $nP; $wsMB = New-WorkerPerfNanArray $nP; $ioKBs = New-WorkerPerfNanArray $nP
    $present = 0; $cpuMs = 0.0; $io = 0.0; $nSum = 0; $nMax = 0
    $sec = 0.0; $cpuSec = 0.0; $cpuW = 0.0; $wsW = 0.0; $privW = 0.0; $nW = 0.0
    $cpuL = New-Object System.Collections.Generic.List[double]
    $wsL = New-Object System.Collections.Generic.List[double]
    $privL = New-Object System.Collections.Generic.List[double]
    $n = $Entity.N; $cpuA = $Entity.CpuMs; $wsA = $Entity.Ws; $privA = $Entity.Priv; $ioA = $Entity.Io
    for ($i = 0; $i -lt $nP; $i++) {
        $cpuMs += $cpuA[$i]; $io += $ioA[$i]
        $c = $n[$i]
        if ($c -le 0) { continue }
        $present++; $nSum += $c
        if ($c -gt $nMax) { $nMax = $c }
        $sw = $snapWeight[$i]; $sec += $sw
        $pct = $cpuA[$i] * $capFactor[$i]
        $cpuPct[$i] = $pct; if ($pct -eq $pct) { $cpuL.Add($pct); $cpuW += $pct * $sw; $cpuSec += $sw }
        $wsMB[$i] = $wsA[$i] / 1024.0; $wsL.Add($wsMB[$i]); $wsW += $wsMB[$i] * $sw
        $privL.Add($privA[$i] / 1024.0); $privW += $privA[$i] / 1024.0 * $sw
        $nW += $c * $sw
        if ($snapSecArr[$i] -gt 0) { $ioKBs[$i] = $ioA[$i] / 1024.0 / $snapSecArr[$i] }
    }
    $c = Get-Stats $cpuL.ToArray(); $w = Get-Stats $wsL.ToArray(); $p = Get-Stats $privL.ToArray()
    # (snapshots that stand for no time: the plain means)
    $cpuAvg = $c.Avg; $wsAvg = $w.Avg; $privAvg = $p.Avg; $nAvg = 0.0
    if ($present -gt 0) { $nAvg = $nSum / $present }
    if ($cpuSec -gt 0) { $cpuAvg = $cpuW / $cpuSec }
    if ($sec -gt 0) { $wsAvg = $wsW / $sec; $privAvg = $privW / $sec; $nAvg = $nW / $sec }
    return @{
        Present = $present; CpuMs = $cpuMs; IoBytes = $io
        CpuAvg = $cpuAvg; CpuP95 = $c.P95; CpuMax = $c.Max
        WsAvg = $wsAvg; WsMax = $w.Max; PrivAvg = $privAvg; PrivMax = $p.Max
        NAvg = $nAvg; NMax = $nMax
        Cpu = $cpuPct; Ws = $wsMB; Io = $ioKBs
    }
}

function ConvertTo-PlainData($Value, $Mask = $null) {
    # A JSON object as read (custom objects, lists, values) as ordered dictionaries and arrays with the same content and
    # order, which the report's JSON writer can write. With Mask every string value has the names of the mask replaced
    # (keys stay): the whole tree counts as composed text, whatever its keys are called.
    if ($Value -is [string]) { if ($null -ne $Mask) { return (Hide-WorkerPerfReportText $Value $Mask) }; return $Value }
    if ($null -eq $Value -or $Value -is [ValueType]) { return $Value }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $o = [ordered]@{}
        foreach ($p in $Value.PSObject.Properties) { $o[$p.Name] = ConvertTo-PlainData $p.Value $Mask }
        return $o
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($x in $Value) { $list.Add((ConvertTo-PlainData $x $Mask)) }
        return , $list.ToArray()
    }
    return $Value
}

function Get-PlainDataStrings($Value) {
    # Every string value of a JSON object as read (custom objects, dictionaries, lists), in order; keys are left out.
    if ($null -eq $Value) { return }
    if ($Value -is [string]) { $Value; return }
    if ($Value -is [ValueType]) { return }
    if ($Value -is [System.Management.Automation.PSCustomObject]) { foreach ($p in $Value.PSObject.Properties) { Get-PlainDataStrings $p.Value }; return }
    if ($Value -is [System.Collections.IDictionary]) { foreach ($k in $Value.Keys) { Get-PlainDataStrings $Value[$k] }; return }
    if ($Value -is [System.Collections.IEnumerable]) { foreach ($x in $Value) { Get-PlainDataStrings $x } }
}

function Get-TopIndices([double[]]$Keys, [int[]]$Items, [int]$Count) {
    # The $Count items with the largest keys.
    $k = [double[]]$Keys.Clone(); $it = [int[]]$Items.Clone()
    [Array]::Sort($k, $it)
    $out = New-Object System.Collections.Generic.List[int]
    for ($i = $it.Length - 1; $i -ge 0 -and $out.Count -lt $Count; $i--) { $out.Add($it[$i]) }
    return , $out.ToArray()
}

function Get-ReportMetaFacts {
    # The fields of meta.json both ways of the report carry in meta as they are: simulated, endReason, endMessage, and the
    # memory in GB. Reads the script value $model (also through Get-MetaValue).
    $simulated = Get-MetaValue 'Simulated'
    if ($null -ne $simulated) { $simulated = [bool]$simulated }
    $endReason = Get-MetaValue 'EndReason'
    if ($null -ne $endReason) { $endReason = [string]$endReason }
    $endMessage = Get-MetaValue 'EndMessage'
    if ($null -ne $endMessage) { $endMessage = [string]$endMessage }
    $ramGB = $null
    if ([double]$model.Meta.RamMB -gt 0) { $ramGB = [Math]::Round([double]$model.Meta.RamMB / 1024.0, 1) }
    return @{ Simulated = $simulated; EndReason = $endReason; EndMessage = $endMessage; RamGB = $ramGB }
}

function Test-FocusUser([string]$User) {
    # An event's account is the reported user when the reported user was found in a session and the account names the
    # same user: as User (events name no domain), or as Domain\User equal to -FocusUser. Reads the script values $focusNames
    # and $FocusUser (the short way of a quick run sets $focusNames empty).
    if ($focusNames.Count -eq 0 -or [string]::IsNullOrEmpty($User)) { return $false }
    $i = $User.LastIndexOf([char]'\')
    if ($i -ge 0) { return ($User -ieq $FocusUser) }
    return $focusNames.ContainsKey($User.ToLowerInvariant())
}

function ConvertTo-EventIncidentEntry($Incident) {
    # focus: with sessions, a session of the incident is a focus session (as for performance incidents); without
    # sessions (no session matched, the lookback), a person of the incident is the reported user. Near: the reported
    # clock time within 15 minutes of the incident's span in local time. Reads the script values $focusSessions,
    # $reportedWallMs, $eventOffset, $model, $texts and $eventConfig (and those of Test-FocusUser); the short way of a
    # quick run sets $focusSessions empty and $reportedWallMs $null.
    $focus = $false
    $own = @($Incident.Sessions)
    if ($own.Count -gt 0) { foreach ($si in $own) { if ($focusSessions.Contains([int]$si)) { $focus = $true } } }
    else { foreach ($u in @($Incident.Users)) { if (Test-FocusUser ([string]$u)) { $focus = $true } } }
    $near = $false
    if ($null -ne $reportedWallMs) { $near = Test-WorkerPerfIncidentNearWall $Incident $reportedWallMs $eventOffset }
    $text = [string](Get-WorkerPerfEventIncidentText -Incident $Incident -Model $model -Texts $texts -Config $eventConfig -OffsetMinutes $eventOffset)
    $causeText = [string](Get-WorkerPerfEventIncidentDetailText -Incident $Incident -Model $model -Texts $texts -Config $eventConfig -OffsetMinutes $eventOffset)
    return (ConvertTo-WorkerPerfEventIncidentOut -Incident $Incident -Text $text -Focus $focus -Near $near -Texts $texts -OffsetMinutes $eventOffset -CauseText $causeText)
}

# the counters of the event reads per log (I5): only logs with a number above zero, numbers and the log's label (reads
# the script value $texts)
function ConvertTo-ReadCountsOut($Counts, [switch]$WithDropped) {
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($id in @($Counts.Keys)) {
        $c = $Counts[$id]
        $dropped = $(if ($WithDropped) { [long]$c.Dropped } else { [long]0 })
        if ($dropped -le 0 -and [long]$c.Skipped -le 0 -and [long]$c.Unformatted -le 0) { continue }
        $label = [string]$id
        if ($texts.ContainsKey('source.events.' + $id)) { $label = [string]$texts['source.events.' + $id] }
        $row = [ordered]@{ log = [string]$id; label = $label }
        if ($WithDropped) { $row['dropped'] = $dropped }
        $row['skipped'] = [long]$c.Skipped; $row['unformatted'] = [long]$c.Unformatted
        $list.Add($row)
    }
    return , $list.ToArray()
}

function ConvertTo-ReportSources {
    # quality.sources and quality.sourceErrors of both ways: the sources of the capture (meta.json Sources) and its failed
    # source calls (SourceErrors). Returns @{ Sources; Errors }. Reads the script values $model, $thresholds and $texts.
    $thOrder = @($thresholds.Keys)
    $sourceIds = @($model.Sources.Keys | Sort-Object -Property @{ Expression = { $ix = [array]::IndexOf($thOrder, $_); if ($ix -lt 0) { 1000 } else { $ix } } }, @{ Expression = { $_ } })
    $sourcesOut = New-Object System.Collections.Generic.List[object]
    foreach ($id in $sourceIds) {
        $src = $model.Sources[$id]
        # signals take the threshold's label, other sources their text; an unknown id stays as it is
        $label = [string]$id
        if ($thresholds.Contains($id)) { $label = [string]$thresholds[$id].label }
        elseif ($texts.ContainsKey('source.' + $id)) { $label = $texts['source.' + $id] }
        $sourcesOut.Add([ordered]@{ id = [string]$id; label = $label; available = [bool]$src.Available; detail = [string]$src.Detail
                readFailed = [bool](Get-WorkerPerfField $src 'ReadFailed'); lookbackRead = [bool](Get-WorkerPerfField $src 'LookbackRead') })
    }
    # failed source calls of the capture: the source's text, else its key; a log booked on its own ('events.<log id>',
    # 'eventsbefore.<log id>', M13) by the call's text and the log's
    $sourceErrorsOut = New-Object System.Collections.Generic.List[object]
    foreach ($e in @($model.SourceErrors | Sort-Object -Property @{ Expression = { $_.Source } })) {
        $label = [string]$e.Source
        $cut = $label.IndexOf([char]'.')
        if ($texts.ContainsKey('sourcecall.' + $label)) { $label = $texts['sourcecall.' + $label] }
        elseif ($cut -gt 0 -and $texts.ContainsKey('source.events.' + $label.Substring($cut + 1))) {
            $call = $label.Substring(0, $cut); $log = $texts['source.events.' + $label.Substring($cut + 1)]
            if ($call -eq 'events') { $label = $log }
            elseif ($texts.ContainsKey('sourcecall.' + $call)) { $label = $texts['sourcecall.' + $call] + ' ' + [char]0x2013 + ' ' + $log }
        }
        $sourceErrorsOut.Add([ordered]@{ source = [string]$e.Source; label = $label; count = [int]$e.Count; firstMs = $e.FirstMs; firstMessage = [string]$e.FirstMessage })
    }
    return @{ Sources = $sourcesOut.ToArray(); Errors = $sourceErrorsOut.ToArray() }
}

function New-ReportMask([string]$Level) {
    # The names of the whole capture and their replacements: the same arguments for the masked report and for the copy
    # texts without names of an unmasked one (ruling P3-R8). Reads the script values $Path, $texts, $roles and $eventConfig.
    return (New-WorkerPerfMask -Path $Path -Level $Level -Texts $texts -RoleLabels @($roles | ForEach-Object { [string]$_.label }) -EventConfig $eventConfig)
}

function New-ReportBefore {
    # The section before of the report data (both ways): the lookback, its incidents (ConvertTo-EventIncidentEntry), the
    # events near a reported time and what the page may say about the lookback. Reads the values of the script: $lookback,
    # $beforeIncidents, $tick, $events, $eventsOut, $reportedWallMs, $eventOffset, $eventConfig, $texts, $model and $Path.
    $beforeIncOut = New-Object System.Collections.Generic.List[object]
    foreach ($inc in $beforeIncidents) { $beforeIncOut.Add((ConvertTo-EventIncidentEntry $inc)) }
    # near: the lookback events within 15 minutes of a reported time before the capture, then the events of the capture
    # within the same radius (nearCapture: their positions in events)
    $nearOut = New-Object System.Collections.Generic.List[object]
    foreach ($e in @($lookback.Near)) { $nearOut.Add((ConvertTo-WorkerPerfEventOut $e $eventOffset)) }
    $nearCapture = New-Object System.Collections.Generic.List[int]
    $captureStartMs = [long]$tick.TimeMs[0]
    if ($null -ne $model.CaptureStartMs) { $captureStartMs = [long]$model.CaptureStartMs }
    if ($null -ne $reportedWallMs -and $reportedWallMs -lt $captureStartMs + [long]$eventOffset * 60000L) {
        for ($i = 0; $i -lt $events.Count; $i++) {
            if (Test-WorkerPerfEventNearWall $events[$i] $reportedWallMs $eventOffset) { $nearOut.Add($eventsOut[$i]); $nearCapture.Add($i) }
        }
    }
    $perDayOut = New-Object System.Collections.Generic.List[object]
    $incidentEventCount = 0
    foreach ($d in @($lookback.PerDay)) { $perDayOut.Add([ordered]@{ day = [string]$d.Day; count = [int]$d.Count; partial = [bool]$d.Partial }); $incidentEventCount += [int]$d.Count }
    # per log the oldest event read (M5), and what the lookback skipped per log (I5, LookbackReadCounts of newer captures)
    $oldestOut = @(@($lookback.Oldest) | Where-Object { $null -ne $_ } | ForEach-Object { [ordered]@{ log = [string]$_.Log; t = [long]$_.TimeMs } })
    $lookbackReadsOut = @()
    if (@($model.Skip) -notcontains 'Rueckblick') { $lookbackReadsOut = ConvertTo-ReadCountsOut $model.Meta['LookbackReadCounts'] }
    # What the page may say about the lookback (status):
    #   notRecorded  the capture has no lookback setting (format 2)
    #   off          -EventLookbackDays 0 or -Skip Rueckblick
    #   missingFile  events_before.csv is missing
    #   unavailable  nothing was read: the lookback read failed (SourceErrors 'eventsbefore'), the capture's Sources do not
    #                list every log of events.json that has a lookback (the source does not read the lookback; the Windows
    #                source of today lists only Defender and AppLocker), or list none of them as available
    #   partial      every lookback log is listed, some as not available: only the available ones were read
    #   read         every lookback log is listed and available; the lookback may hold no events
    # A lookback that holds events is partial or read, by the same per-log rule (read when the Sources say nothing more).
    # logs: every log of events.json with a lookback, in its order, with the label of its source and whether it was read.
    $lookbackLogs = @(@(Get-WorkerPerfEventReadLogs $eventConfig) | Where-Object { $_.Lookback })
    $logsOut = New-Object System.Collections.Generic.List[object]
    $listedCount = 0
    foreach ($l in $lookbackLogs) {
        $sid = 'events.' + $l.Id
        $avail = $false
        # a switched-off log is not available for the capture, but its events were read for the lookback (M14)
        if ($model.Sources.ContainsKey($sid)) { $listedCount++; $avail = ([bool]$model.Sources[$sid].Available -or [bool](Get-WorkerPerfField $model.Sources[$sid] 'LookbackRead')) }
        $label = [string]$l.Id
        if ($texts.ContainsKey('source.' + $sid)) { $label = [string]$texts['source.' + $sid] }
        $logsOut.Add([ordered]@{ id = [string]$l.Id; label = $label; available = $avail })
    }
    $usableCount = @($logsOut | Where-Object { $_.available }).Count
    $allListed = ($listedCount -eq $lookbackLogs.Count)
    $lookbackStatus = 'read'
    $metaDays = Get-WorkerPerfField $model.Meta 'EventLookbackDays'
    if ($null -eq $metaDays) { $lookbackStatus = 'notRecorded' }
    elseif ([int]$metaDays -le 0 -or @($model.Skip) -contains 'Rueckblick') { $lookbackStatus = 'off' }
    elseif ([int]$lookback.EventCount -gt 0) {
        if ($allListed -and $usableCount -gt 0 -and $usableCount -lt $lookbackLogs.Count) { $lookbackStatus = 'partial' }
    }
    elseif (-not (Test-Path -LiteralPath (Join-Path $Path 'events_before.csv'))) { $lookbackStatus = 'missingFile' }
    else {
        $failed = @($model.SourceErrors | Where-Object { $_.Source -eq 'eventsbefore' -or $_.Source -like 'eventsbefore.*' })
        if ($failed.Count -gt 0 -or -not $allListed -or $usableCount -eq 0) { $lookbackStatus = 'unavailable' }
        elseif ($usableCount -lt $lookbackLogs.Count) { $lookbackStatus = 'partial' }
    }
    $captureEndMs = [long]$tick.TimeMs[$tick.TimeMs.Count - 1]
    if ($null -ne $model.CaptureEndMs) { $captureEndMs = [long]$model.CaptureEndMs }
    $beforeOut = [ordered]@{
        days = [int]$lookback.Days; from = [long]$lookback.FromMs; capped = [string[]]@($lookback.Capped)
        eventCount = [int]$lookback.EventCount; incidentEventCount = $incidentEventCount; perDay = $perDayOut.ToArray()
        incidents = $beforeIncOut.ToArray(); near = $nearOut.ToArray(); nearCapture = $nearCapture.ToArray()
        captureStart = $captureStartMs; status = $lookbackStatus; logs = $logsOut.ToArray(); captureEnd = $captureEndMs
        oldest = $oldestOut; readCounts = $lookbackReadsOut
    }
    return $beforeOut
}

function ConvertTo-ReportDrivers($PrintState) {
    # print.drivers of the report data (both ways): the driver list with what the incidents say about each driver. Reads no
    # script value.
    $driversOut = New-Object System.Collections.Generic.List[object]
    foreach ($d in @($PrintState.Drivers)) {
        $driversOut.Add([ordered]@{
                name = [string]$d.Name; manufacturer = [string]$d.Manufacturer; version = [string]$d.Version; type = [int]$d.Type; isolation = [string]$d.Isolation
                isolated = [bool]$d.Isolated; files = [string[]]@($d.Files); involved = [bool]$d.Involved; possiblyInvolved = [bool]$d.PossiblyInvolved
            })
    }
    return , $driversOut.ToArray()
}

function Add-ReportIncidentGuide([object[]]$Incidents, $Data) {
    # The fields of the guided report of each incident of the report data (both ways: the incidents of the capture and of
    # the lookback): guide; concerned, who was affected, once for the incident view and the copy text; and health, the
    # checks of the health picture that may contribute to it. Returns the facts of each incident, computed once: for its
    # guidance, its copy text and its line in the summary (keyed by the incident's record). Reads the script values
    # $guidance, $thresholds, $eventOffset, $texts and $appList.
    $guideContext = @{ Data = $Data; Thresholds = $thresholds; OffsetMinutes = $eventOffset; Texts = $texts; Apps = $appList }
    $factsOf = New-Object 'System.Collections.Generic.Dictionary[object,object]'
    foreach ($inc in $Incidents) {
        $facts = Get-WorkerPerfGuidanceFacts -Incident $inc -Context $guideContext -Catalogue $guidance
        $factsOf.Add($inc, $facts)
        $inc['guide'] = New-WorkerPerfGuidance -Catalogue $guidance -Facts $facts -Incident $inc -Texts $texts -Health $Data['health']
        $inc['concerned'] = Get-WorkerPerfConcerned $inc $Data $texts
        # the checks of the health picture that may contribute to it: by its situation and the patterns of its events
        $patternIds = [string[]]@(foreach ($pattern in @(Get-WorkerPerfField (Get-WorkerPerfField $inc 'event') 'patterns')) {
                if ($null -ne $pattern) { [string](Get-WorkerPerfField $pattern 'id') } })
        $situation = [string](Get-WorkerPerfField $inc['guide'] 'situation')
        $inc['health'] = [string[]]@(Get-WorkerPerfHealthIncidentChecks -Result $Data['health'] -Situation $situation -Patterns $patternIds)
    }
    return , $factsOf
}

function Set-ReportBeforeRank([object[]]$BeforeInc) {
    # rank of the incidents of the lookback: 1-based, by time (reads no script value)
    $beforeByTime = @($BeforeInc | Sort-Object -Property @{ Expression = { [double]$_['start'] } }, @{ Expression = { [int]$_['id'] } })
    for ($n = 0; $n -lt $beforeByTime.Count; $n++) { $beforeByTime[$n]['rank'] = $n + 1 }
}

function Get-ReportCopyParagraphs([object[]]$Incidents, $Data, $FactsOf) {
    # the copy texts of the incidents as unwrapped paragraphs, one list per incident; $FactsOf: the facts of each incident
    # (Add-ReportIncidentGuide) (reads the script values $guidance and $texts)
    $copyParagraphs = New-Object System.Collections.Generic.List[object]
    foreach ($inc in $Incidents) {
        $copyParagraphs.Add([string[]]@(Get-WorkerPerfCopyParagraphs -Incident $inc -Guide $inc['guide'] -Data $Data -Catalogue $guidance -Texts $texts -Facts $FactsOf))
    }
    return , $copyParagraphs.ToArray()
}

function Add-ReportCopyTexts([object[]]$Incidents, [object[]]$Paragraphs, $Data, $AnonymousMask) {
    # The copy texts of the incidents and of the health picture (both ways). In a masked run ($AnonymousMask $null) the
    # paragraphs go into the data as they are and are masked with it; Complete-Report wraps them after that. The version
    # without names is not needed: the named version has none. Without -Mask the named version and the version without
    # names (the replacements of a masked report of level Alles, in the paragraphs before wrapping) are wrapped here. Reads
    # the script value $healthCatalogue.
    if ($null -eq $AnonymousMask) {
        for ($n = 0; $n -lt $Incidents.Count; $n++) { $Incidents[$n]['copy'] = [ordered]@{ named = $Paragraphs[$n]; anonymous = $null } }
        Add-WorkerPerfHealthReportTexts -Result $Data['health'] -Catalogue $healthCatalogue -Server ([string]$Data['meta']['computer']) -Unwrapped
        return
    }
    for ($n = 0; $n -lt $Incidents.Count; $n++) {
        $p = $Paragraphs[$n]
        $Incidents[$n]['copy'] = [ordered]@{ named = Format-WorkerPerfCopyLines $p
            anonymous = Format-WorkerPerfCopyLines ([string[]]@($p | ForEach-Object { ConvertTo-WorkerPerfAnonymousText $_ $AnonymousMask })) }
    }
    Add-WorkerPerfHealthReportTexts -Result $Data['health'] -Catalogue $healthCatalogue -Server ([string]$Data['meta']['computer']) -AnonymousMask $AnonymousMask
}

function Complete-Report($Data, [string]$Done, [string[]]$Details = @()) {
    # The finish of both ways. With -Mask: the names of the whole capture (not the cut) are replaced in the report data,
    # once; a reported user typed by the caller that is no name of the capture is removed (P2-R11), one the capture names
    # (a session in the cut or anywhere in the capture) is replaced like every name; the catalogue the data carry
    # (guidance) is masked as one composed text; the copy texts are wrapped after the replacing; the level is set on the
    # masked result, so that no replacement can touch it. Then the report is written through a temporary file, the map of
    # the replacement names follows, and the console names the report: $Done (format: {0} the seconds, {1} the file),
    # the lines $Details, and the lines of the masking. Returns the written file. Reads the script values $Mask,
    # $MaskMapFile, $OutFile, $templateFile, $timer, $inv, $texts, $guidance, $healthCatalogue and $thresholds (and those
    # of New-ReportMask).
    $maskObj = $null
    if ($Mask) {
        $maskObj = New-ReportMask $Mask
        $focusOut = Get-WorkerPerfField $Data['meta'] 'focus'
        if ($null -ne $focusOut -and $null -ne $focusOut.user -and -not $focusOut.found -and -not (Test-WorkerPerfMaskKnownAccount $maskObj ([string]$focusOut.user))) {
            $focusOut.user = [string]$texts['mask.other']
        }
        $Data = Protect-WorkerPerfReportData $Data $maskObj
        if ($Data.Contains('guidance')) {
            # the catalogue is composed text throughout: a key of it named like a keyword field (copy.measure) is no keyword
            $Data['guidance'] = ConvertTo-PlainData $guidance $maskObj
            # the keys of terms are display words, not identifiers (ruling P3-R43): masked like the texts, so that guide.terms
            # (composed text, masked with the data) still finds its explanation; all other keys of the catalogue stay. Two keys
            # that get the same replacement name (two names of one server) keep both explanations, joined in their order.
            $plainTerms = $Data['guidance']['terms']
            if ($plainTerms -is [System.Collections.IDictionary]) {
                $maskedTerms = [ordered]@{}
                foreach ($k in @($plainTerms.Keys)) {
                    $maskedKey = Hide-WorkerPerfReportText ([string]$k) $maskObj
                    if ($maskedTerms.Contains($maskedKey)) { $maskedTerms[$maskedKey] = [string]$maskedTerms[$maskedKey] + ' ' + [string]$plainTerms[$k] }
                    else { $maskedTerms[$maskedKey] = $plainTerms[$k] }
                }
                $Data['guidance']['terms'] = $maskedTerms
            }
        }
        # the incidents of the capture (a quick run has none) and of the lookback
        $captureList = Get-WorkerPerfGuidanceList $Data 'incidents'
        $beforeList = Get-WorkerPerfGuidanceList $Data['before'] 'incidents'
        foreach ($inc in @($captureList) + @($beforeList)) {
            $inc['copy']['named'] = Format-WorkerPerfCopyLines ([string[]]@($inc['copy']['named']))
        }
        if ($Data.Contains('copyAll')) { $Data['copyAll']['named'] = Format-WorkerPerfCopyLines ([string[]]@($Data['copyAll']['named'])) }
        foreach ($area in @(Get-WorkerPerfField $Data['health'] 'areas')) {
            foreach ($record in @($area) + @($area['checks'])) { $record['copy']['named'] = Format-WorkerPerfCopyLines ([string[]]@($record['copy']['named'])) }
        }
        $Data['meta']['mask'] = $Mask
        # names equal to a word of the report garble its sentences and can be guessed from them (P2-R12): named by their
        # replacement, never by the real name. The report's words are those of texts.de.json, every text of the guidance
        # catalogue as read, with the keys of its terms (they are masked too), and every text of the health catalogue as read
        # (findings, meanings, steps, labels, copy texts, legends; with the labels of the application list it carries).
        $vocabulary = @{}
        foreach ($k in $texts.Keys) { $vocabulary[$k] = $texts[$k] }
        $catalogueWords = New-Object System.Collections.Generic.List[string]
        foreach ($t in @(Get-PlainDataStrings $guidance)) { $catalogueWords.Add([string]$t) }
        foreach ($t in @(Get-PlainDataStrings $healthCatalogue)) { $catalogueWords.Add([string]$t) }
        $catalogueTerms = Get-WorkerPerfField $guidance 'terms'
        if ($catalogueTerms -is [System.Management.Automation.PSCustomObject]) { foreach ($p in $catalogueTerms.PSObject.Properties) { $catalogueWords.Add([string]$p.Name) } }
        elseif ($catalogueTerms -is [System.Collections.IDictionary]) { foreach ($k in $catalogueTerms.Keys) { $catalogueWords.Add([string]$k) } }
        for ($w = 0; $w -lt $catalogueWords.Count; $w++) { $vocabulary['guidance#' + $w] = $catalogueWords[$w] }
        $maskWords = @(Get-WorkerPerfMaskVocabularyHits -Mask $maskObj -Texts $vocabulary -Units @($thresholds.Values | ForEach-Object { [string]$_.unit }))
    }

    Write-Host 'Schreibe Bericht ...'
    Write-WorkerPerfPage $templateFile $Data $OutFile
    # the map only once the report is complete; a failure here leaves the report as written
    if ($MaskMapFile) {
        try { Save-WorkerPerfMaskMap -Mask $maskObj -Path $MaskMapFile }
        catch { throw ("Bericht geschrieben ({0}), die Zuordnungsdatei '{1}' aber nicht: {2}" -f $OutFile, $MaskMapFile, $_.Exception.Message) }
    }

    $timer.Stop()
    Write-Host ($Done -f $timer.Elapsed.TotalSeconds.ToString('0.0', $inv), $OutFile)
    foreach ($line in $Details) { Write-Host $line }
    if ($Mask) {
        Write-Host ("  maskiert (Stufe {0}): {1} Namen ersetzt" -f $Mask, @($maskObj.Entries).Count)
        if ($maskWords.Count -eq 1) {
            Write-Host ("  Hinweis: 1 Name gleicht einem Wort des Berichts ({0}); Saetze mit diesem Wort sind im maskierten Bericht entstellt und koennen den Namen verraten." -f $maskWords[0])
        }
        elseif ($maskWords.Count -gt 1) {
            Write-Host ("  Hinweis: {0} Namen gleichen Woertern des Berichts ({1}); Saetze mit diesen Woertern sind im maskierten Bericht entstellt und koennen den Namen verraten." -f $maskWords.Count, [string]::Join(', ', [string[]]$maskWords))
        }
        if ($MaskMapFile) { Write-Host ("  Zuordnung der Ersatznamen: {0}" -f $MaskMapFile) }
    }
    Get-Item -LiteralPath $OutFile
}

#endregion

#region ---------- inputs -----------------------------------------------------------------

$timer = [Diagnostics.Stopwatch]::StartNew()
if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Aufzeichnungsordner '$Path' nicht gefunden." }
$Path = (Resolve-Path -LiteralPath $Path).Path
if (-not (Test-WorkerPerfGroupRun $Path)) {
    # a folder with recordings: one of them gives its report as always, several are compared
    $groupThresholds = $ThresholdFile
    if (-not $groupThresholds) { $groupThresholds = Join-Path $PSScriptRoot 'thresholds.json' }
    $groupSettings = Read-WorkerPerfGroupSettings $groupThresholds
    $groupRuns = @(Find-WorkerPerfGroupRuns -Path $Path -GapMs $groupSettings.GapMs)
    if ($groupRuns.Count -eq 0) { throw "Ordner '$Path' enthaelt keine Aufzeichnung (meta.json fehlt), auch nicht eine Ebene tiefer." }
    $groupUsed = @($groupRuns | Where-Object { $_.Reason -eq '' })
    # without a measurement: a single quick run gives its health report, a single damaged recording its own message
    if ($groupUsed.Count -eq 0 -and $groupRuns.Count -gt 1) { throw "Ordner '$Path' enthaelt $($groupRuns.Count) Aufzeichnungen, aber keine mit einer lesbaren Messung." }
    $groupReasons = @{ quick = 'Schnelllauf ohne Messung'; meta = 'meta.json fehlt oder ist nicht lesbar'; ticks = 'keine lesbare Messung (ticks.csv)' }
    if ($groupRuns.Count -gt 1) { foreach ($r in $groupRuns) { if ($r.Reason) { Write-Host ('Ausgelassen: {0} ({1})' -f $r.Folder, $groupReasons[$r.Reason]) } } }
    if ($groupUsed.Count -gt 1) {
        $refused = New-Object System.Collections.Generic.List[string]
        foreach ($name in 'FocusUser', 'ReportedTime', 'TopProcesses') { if ($PSBoundParameters.ContainsKey($name)) { $refused.Add('-' + $name) } }
        if ($refused.Count -gt 0) { throw ('{0} gilt nur fuer eine Aufzeichnung; im Ordner liegen {1}. Bitte -Path auf eine von ihnen setzen.' -f [string]::Join(', ', $refused.ToArray()), $groupUsed.Count) }
        $groupFiles = [ordered]@{}
        foreach ($name in 'ThresholdFile', 'RoleFile', 'GuidanceFile', 'SizingFile', 'AppsFile', 'HealthFile') {
            if ($PSBoundParameters.ContainsKey($name) -and $PSBoundParameters[$name]) { $groupFiles[$name] = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath([string]$PSBoundParameters[$name]) }
        }
        if (-not $OutFile) { $OutFile = Join-Path $Path 'report.html' }
        if (-not $RoleFile) { $RoleFile = Join-Path $PSScriptRoot 'roles.json' }
        if ($MaskMapFile) { $MaskMapFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($MaskMapFile) }
        New-WorkerPerfGroupReport -ScriptPath $PSCommandPath -Runs $groupRuns -OutFile $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile) `
            -From $From -To $To -Files $groupFiles -ThresholdFile $groupThresholds -RoleFile $RoleFile -Settings $groupSettings -Mask $Mask -MaskMapFile $MaskMapFile
        return
    }
    if ($groupUsed.Count -eq 1) { $Path = [string]$groupUsed[0].Path } else { $Path = [string]$groupRuns[0].Path }
    Write-Host ('Aufzeichnung: {0}' -f $Path)
}
if (-not $OutFile) { $OutFile = Join-Path $Path 'report.html' }
if (-not $ThresholdFile) { $ThresholdFile = Join-Path $PSScriptRoot 'thresholds.json' }
if (-not $RoleFile) { $RoleFile = Join-Path $PSScriptRoot 'roles.json' }
if (-not $GuidanceFile) { $GuidanceFile = Join-Path $PSScriptRoot 'guidance.de.json' }
if (-not $SizingFile) { $SizingFile = Join-Path $PSScriptRoot 'sizing.de.json' }
if (-not $AppsFile) { $AppsFile = Join-Path $PSScriptRoot 'apps.json' }
if (-not $HealthFile) { $HealthFile = Join-Path $PSScriptRoot 'health.de.json' }
$templateFile = Join-Path $PSScriptRoot 'report-template.html'
if (-not (Test-Path -LiteralPath $templateFile)) { throw "Vorlage nicht gefunden: $templateFile" }
$OutFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
$outDir = Split-Path -Parent $OutFile
if ($outDir -and -not (Test-Path -LiteralPath $outDir -PathType Container)) { throw "Ausgabeordner '$outDir' nicht gefunden." }
if ($MaskMapFile) {
    if (-not $Mask) { throw '-MaskMapFile setzt -Mask voraus.' }
    $MaskMapFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($MaskMapFile)
    if ([string]::Equals([IO.Path]::GetFullPath($MaskMapFile), [IO.Path]::GetFullPath($OutFile), [StringComparison]::OrdinalIgnoreCase)) {
        throw '-MaskMapFile darf nicht die Berichtsdatei sein.'
    }
    # checked before the run, which writes the map only at its end; the capture is never changed, so the map must not
    # overwrite one of its files
    $maskMapDir = Split-Path -Parent $MaskMapFile
    if ($maskMapDir -and -not (Test-Path -LiteralPath $maskMapDir -PathType Container)) { throw "Ordner der Zuordnungsdatei '$maskMapDir' nicht gefunden." }
    $maskMapFull = [IO.Path]::GetFullPath($MaskMapFile)
    $maskCapture = [IO.Path]::GetFullPath($Path).TrimEnd([char[]]@('\', '/')) + [IO.Path]::DirectorySeparatorChar
    if ([IO.File]::Exists($maskMapFull) -and $maskMapFull.StartsWith($maskCapture, [StringComparison]::OrdinalIgnoreCase)) {
        throw "-MaskMapFile nennt die Datei '$maskMapFull' der Aufzeichnung; die Aufzeichnung wird nie veraendert: bitte eine Datei ausserhalb des Aufzeichnungsordners waehlen."
    }
}
if ($Mask -eq 'Alles') {
    # the worker's name as meta.json gives it (as the reader takes it: meta.json, else the temporary file of the collector)
    $maskMetaPath = Join-Path $Path 'meta.json'
    if (-not (Test-Path -LiteralPath $maskMetaPath) -and (Test-Path -LiteralPath ($maskMetaPath + '.tmp'))) { $maskMetaPath = $maskMetaPath + '.tmp' }
    if (Test-Path -LiteralPath $maskMetaPath) {
        $maskWorker = [string](Get-WorkerPerfField (ConvertFrom-WorkerPerfJsonFile $maskMetaPath) 'Computer')
        if ($maskWorker -and (Split-Path -Leaf $OutFile).IndexOf($maskWorker, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            throw "Der Dateiname des Berichts nennt den Server; bei -Mask Alles bitte einen anderen Namen waehlen."
        }
    }
}

$thresholds = Read-WorkerPerfThresholds $ThresholdFile
# the catalogue of the size of the server: an error stops here, before the capture is read
$sizing = Read-WorkerPerfSizing $SizingFile $thresholds
$roles = @(Read-WorkerPerfRoles $RoleFile)
$texts = Read-WorkerPerfTexts (Join-Path $PSScriptRoot 'texts.de.json')
# an error in the application list or in a catalogue stops before the capture is read; the guidance catalogue's
# conditions app.<key> are the keys of the list; the health picture reads the same list for its applications (installed
# and probes), and its catalogue is checked against them
$appList = Read-WorkerPerfApps $AppsFile
$healthApps = @(Read-WorkerPerfHealthApps $AppsFile)
$guidance = Read-WorkerPerfGuidance $GuidanceFile -Apps $appList
# the quick run's wording of userView.before (the days before the reading, no measurement): taken out of the catalogue here, so
# that the catalogue in the data of a measurement report stays as it was; the quick path puts it in place of userView.before
$beforeQuickView = $null
$guidanceViews = Get-WorkerPerfField $guidance 'userView'
if ($null -ne (Get-WorkerPerfField $guidanceViews 'beforeQuick')) {
    $beforeQuickView = [string](Get-WorkerPerfField $guidanceViews 'beforeQuick')
    [void]$guidanceViews.PSObject.Properties.Remove('beforeQuick')
}
# the same for the steps of the catalogue that carry a quick run wording (textQuick, whereQuick, signQuick: ZB-R70): taken out
# here, put in place by the quick path
$quickSteps = @(Remove-WorkerPerfGuidanceQuickFields $guidance)
$healthCatalogue = Read-WorkerPerfHealthCatalogue $HealthFile $healthApps

Write-Host 'Lese Aufzeichnung ...'
$model = Import-WorkerPerfRun -Path $Path -From $From -To $To -Thresholds $thresholds -Roles $roles
$loadSec = $timer.Elapsed.TotalSeconds

if ($model.Meta.HealthOnly) {
    # The health report of a quick run (-HealthOnly, decision B4): a quick run has no measurement, so its report data hold
    # only meta, quality, health, before, print and skipped; findings, incidents, series, Lagebild and noFinding do not
    # arise. -From and -To are refused by the reader.
    $refused = New-Object System.Collections.Generic.List[string]
    foreach ($name in 'FocusUser', 'ReportedTime', 'TopProcesses') { if ($PSBoundParameters.ContainsKey($name)) { $refused.Add('-' + $name) } }
    if ($refused.Count -gt 0) { throw ('Die Aufzeichnung ist ein Schnelllauf ohne Messung; nicht zusammen mit: {0}.' -f [string]::Join(', ', $refused.ToArray())) }
    # the script values the helpers read that the measurement way sets further down, set here for a quick run: no reported
    # user ($focusSessions, $focusNames: Test-FocusUser, ConvertTo-EventIncidentEntry), no reported time ($reportedWallMs),
    # no ticks and no events of a measurement ($tick, $events, $eventsOut: New-ReportBefore), the event settings and the
    # lookback ($eventConfig also for New-ReportMask; $eventOffset, $lookback, $beforeIncidents)
    $focusSessions = New-Object System.Collections.Generic.List[int]
    $focusNames = @{}
    $reportedWallMs = $null
    $tick = $model.Tick
    $events = @()
    $eventsOut = New-Object System.Collections.Generic.List[object]
    $eventConfig = Read-WorkerPerfEventConfig (Join-Path $PSScriptRoot 'events.json')
    $eventSettings = Read-WorkerPerfEventSettings $ThresholdFile
    $eventOffset = [int][Math]::Round([double]$model.Meta.OffsetMinutes)
    $lookback = Get-WorkerPerfLookback -Model $model -Config $eventConfig -Settings $eventSettings -Roles $roles -FirstId 1 -ReportedWallMs $null
    if ($null -ne $beforeQuickView) { $guidanceViews.before = $beforeQuickView }
    Set-WorkerPerfGuidanceQuickFields $quickSteps
    $beforeIncidents = @($lookback.Incidents)
    $printState = Get-WorkerPerfPrintState -Model $model -EventIncidents @($beforeIncidents)
    $beforeOut = New-ReportBefore
    # whether a driver took part in an incident is known only from the lookback: there is no measurement whose incidents
    # could name one (the rule of the measurement would say both)
    $involvedFrom = 'none'
    if ($beforeOut['status'] -eq 'read' -or $beforeOut['status'] -eq 'partial') { $involvedFrom = 'lookback' }
    $metaFacts = Get-ReportMetaFacts
    $readMs = $null
    if ($null -ne $model.CaptureStartMs) { $readMs = [long]$model.CaptureStartMs }
    $sourceLists = ConvertTo-ReportSources
    # ZB-R72: the report data of a quick run are assembled here, and the measurement path assembles its own further down (the second
    # `$data = [ordered]@{ ... }`, with the same guide, copy text and mask steps); a field added in one place must be considered in the other
    $data = [ordered]@{
        meta = [ordered]@{
            computer = (Get-MetaValue 'Computer'); os = (Get-MetaValue 'OS'); cores = [int]$model.Meta.Cores; ramGB = $metaFacts.RamGB
            start = $readMs; end = $readMs; offsetMin = [double]$model.Meta.OffsetMinutes; durationMin = 0; ticks = 0; snapshots = 0
            simulated = $metaFacts.Simulated; endReason = $metaFacts.EndReason; endMessage = $metaFacts.EndMessage
            healthOnly = $true; reportKind = (Get-WorkerPerfHealthCopyText $healthCatalogue 'healthOnlyHead')
            generated = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        }
        quality = [ordered]@{
            unreadable = [ordered]@{ eventsBefore = [int]$model.Unreadable.EventsBefore; printDrivers = [int]$model.Unreadable.PrintDrivers }
            sourceErrors = $sourceLists.Errors; sources = $sourceLists.Sources
        }
        health = (Get-WorkerPerfHealthResult -Model $model -Catalogue $healthCatalogue -EventConfig $eventConfig -Roles $roles -Texts $texts)
        before = $beforeOut
        print = [ordered]@{ drivers = (ConvertTo-ReportDrivers $printState); queues = [object[]]@(); processes = [object[]]@(); involvedFrom = $involvedFrom }
        skipped = @(Get-WorkerPerfSkippedOut -Skip $model.Skip -Texts $texts)
    }
    # the fields of the guided report of the lookback's incidents, as in the report of a measurement
    if ($Mask) {
        Write-Host 'Maskiere Namen ...'
        Clear-WorkerPerfReportFreeText $data
    }
    $beforeInc = @($data['before']['incidents'])
    $factsOf = Add-ReportIncidentGuide -Incidents $beforeInc -Data $data
    Set-ReportBeforeRank $beforeInc
    $copyParagraphs = Get-ReportCopyParagraphs -Incidents $beforeInc -Data $data -FactsOf $factsOf
    $anonymousMask = $null
    if (-not $Mask) { $anonymousMask = New-ReportMask 'Alles' }
    Add-ReportCopyTexts -Incidents $beforeInc -Paragraphs $copyParagraphs -Data $data -AnonymousMask $anonymousMask
    # the console names the summary of the health picture, or why there is none
    $summaryLine = [string](Get-WorkerPerfField (Get-WorkerPerfField $data['health'] 'summary') 'text')
    if (-not $summaryLine) { $summaryLine = [string](Get-WorkerPerfField $data['health'] 'text') }
    Complete-Report -Data $data -Done 'Zustandsbericht erstellt in {0} s: {1}' -Details @('  ' + $summaryLine)
    return
}

Write-Host 'Bewerte Messwerte ...'
$series = @(Get-WorkerPerfSeries $model $thresholds)
$findings = @(Get-WorkerPerfFindings -Series $series -Thresholds $thresholds)
$incidents = @(Join-WorkerPerfIncidents -Findings $findings)
Add-WorkerPerfIncidentDetail -Incidents $incidents -Model $model -Thresholds $thresholds
# the class of every incident: the cause of a CPU or memory bottleneck (size of the server)
Add-WorkerPerfIncidentClasses -Incidents $incidents -Model $model -Thresholds $thresholds -Sizing $sizing
# one result for the status of tiles and table rows (from the findings) and for what the texts call "nicht gemessen"
$sollIst = @(Get-WorkerPerfSollIst -Series $series -Thresholds $thresholds -Sources $model.Sources -Findings $findings)
$unmeasured = Get-WorkerPerfUnmeasured -SollIst $sollIst

#endregion

#region ---------- common values ----------------------------------------------------------

$tick = $model.Tick; $snap = $model.Snap
$nT = [int]$tick.N; $nP = [int]$snap.N
$cores = [int]$model.Meta.Cores
$offsetMin = [double]$model.Meta.OffsetMinutes
$fastSec = [double]$model.Meta.FastSec
$snapSecArr = [double[]]$snap.ElapsedSec
# The seconds each snapshot stands for in a mean over time. The rule is stated once, in Import-WorkerPerfRun
# (WorkerPerf.Load.ps1, "Means over time"): every mean of the report data for sessions, applications, processes and
# pairs follows it, and so do the means the report page computes for a time range.
$snapWeight = [double[]]$snap.WeightSec
$capFactor = New-Object double[] $nP          # CPU ms -> % of the host capacity in the snapshot
for ($i = 0; $i -lt $nP; $i++) {
    $capMs = $snapSecArr[$i] * 1000.0 * $cores
    if ($capMs -gt 0) { $capFactor[$i] = 100.0 / $capMs } else { $capFactor[$i] = $nan }
}
$totalCpuMs = [double]$model.TotalCpuMs
$cpuShareBase = $totalCpuMs
if ($cpuShareBase -le 0) { $cpuShareBase = 1.0 }
$sessions = @($model.Sessions)
$procAll = @($model.Proc)
$validK = New-Object System.Collections.Generic.List[int]
for ($k = 0; $k -lt $procAll.Count; $k++) { if ($null -ne $procAll[$k]) { $validK.Add($k) } }

# focus: sessions of the reported user, reported time as epoch milliseconds
$focusSessions = New-Object System.Collections.Generic.List[int]
$focusUserOut = $null
if ($FocusUser) {
    $focusUserOut = $FocusUser
    foreach ($s in $sessions) {
        $u = [string]$s.User
        if ($u -eq '') { continue }
        if ($u -ieq $FocusUser -or ([string]$s.Domain + '\' + $u) -ieq $FocusUser) { $focusSessions.Add([int]$s.Index) }
    }
}
$reportedMs = $null
$reportedWallMs = $null
if ($PSBoundParameters.ContainsKey('ReportedTime')) {
    # wall-clock fields are the server's local time: read them as UTC and shift by the server's offset
    $wall = [DateTime]::SpecifyKind($ReportedTime, [DateTimeKind]::Utc)
    $reportedWallMs = (New-Object DateTimeOffset ($wall)).ToUnixTimeMilliseconds()
    $reportedMs = $reportedWallMs - [long][Math]::Round($offsetMin * 60000.0)
}
$focusRadiusMs = 15L * 60000L

# the user names of the focus sessions (found as User or Domain\User like above), for event records without a session
$focusNames = @{}
foreach ($s in $sessions) { if ($focusSessions.Contains([int]$s.Index)) { $focusNames[([string]$s.User).ToLowerInvariant()] = $true } }

#endregion

#region ---------- events: incidents, lookback, print state -------------------------------

# Event incidents of the capture are numbered after the performance incidents, those of the lookback after them.
# Every record is matched against the reported time in UTC with the offset of its own day, that is against its own
# local time (Test-WorkerPerfEventNearWall); an ambiguous clock time at the end of daylight saving time meets the
# records of both readings, and without a daylight-saving change this is the reported time of the focus.
$eventConfig = Read-WorkerPerfEventConfig (Join-Path $PSScriptRoot 'events.json')
$eventSettings = Read-WorkerPerfEventSettings $ThresholdFile
$eventOffset = [int][Math]::Round($offsetMin)
$events = @($model.Events)
$printDrivers = @(@($model.PrintDrivers) | Where-Object { $null -ne $_ })
Set-WorkerPerfEventSessions -Events $events -Model $model -Config $eventConfig
$eventIncidents = @(New-WorkerPerfEventIncidents -Events $events -Config $eventConfig -Settings $eventSettings -Drivers $printDrivers -FirstId ($incidents.Count + 1))
Add-WorkerPerfEventPatterns -Incidents $eventIncidents -AllEvents $events -Model $model -Thresholds $thresholds -Settings $eventSettings -Config $eventConfig `
    -Roles $roles -Drivers $printDrivers -PerfIncidents $incidents -Skip ([string[]]@($model.Skip))
# The cache drive of MCS runs short (block "cache" of the threshold file): incidents from the measured values, numbered
# after the incidents from events. Without the measurement (no MCS I/O, an older capture) there is none.
# The block is read for every report of a measurement: a wrong value stops it on every server, not only on one with
# MCS I/O (the health report without a measurement does not read it).
$cacheIncidents = @()
$cacheSettings = Read-WorkerPerfCacheSettings $ThresholdFile
if ([bool]$model.Measured['mcs.cache']) {
    $cacheIncidents = @(New-WorkerPerfCacheIncidents -TimeMs ([long[]]$tick.TimeMs) -FreeMB ([double[]]$tick.Raw['CacheFreeMB']) -TotalMB ([double[]]$tick.Raw['CacheTotalMB']) `
            -Settings $cacheSettings -FirstId ($incidents.Count + $eventIncidents.Count + 1) -OffsetMinutes $eventOffset)
}
$lookback = Get-WorkerPerfLookback -Model $model -Config $eventConfig -Settings $eventSettings -Roles $roles -FirstId ($incidents.Count + $eventIncidents.Count + $cacheIncidents.Count + 1) -ReportedWallMs $reportedWallMs
$beforeIncidents = @($lookback.Incidents)
$printState = Get-WorkerPerfPrintState -Model $model -EventIncidents (@($eventIncidents) + @($beforeIncidents))

#endregion

#region ---------- meta, quality, thresholds ----------------------------------------------

Write-Host 'Berechne Kennzahlen ...'
# highest number of concurrent user sessions (session 0 excluded)
$userDelta = New-Object int[] ($nP + 1)
foreach ($s in $sessions) {
    if ([int]$s.Sid -eq 0 -or [int]$s.FirstP -lt 0) { continue }
    $userDelta[[int]$s.FirstP]++; $userDelta[[int]$s.LastP + 1]--
}
$cur = 0; $maxUsers = 0
for ($i = 0; $i -lt $nP; $i++) { $cur += $userDelta[$i]; if ($cur -gt $maxUsers) { $maxUsers = $cur } }
$usersPerCore = $null
if ($cores -gt 0) { $usersPerCore = [Math]::Round($maxUsers / [double]$cores, 3) }

$durationSec = 0.0
foreach ($e in $tick.ElapsedSec) { if ($e -eq $e) { $durationSec += $e } }

$metaFacts = Get-ReportMetaFacts

$focusOut = [ordered]@{ user = $focusUserOut; found = ($focusSessions.Count -gt 0); sessions = $focusSessions.ToArray(); reportedMs = $reportedMs }
$meta = [ordered]@{
    computer = (Get-MetaValue 'Computer'); os = (Get-MetaValue 'OS'); cores = $cores; ramGB = $metaFacts.RamGB
    start = [long]$tick.TimeMs[0]; end = [long]$tick.TimeMs[$nT - 1]; offsetMin = $offsetMin
    fastSec = $fastSec; snapSec = [double]$model.Meta.SnapSec; durationMin = [Math]::Round($durationSec / 60.0, 2)
    ticks = $nT; snapshots = $nP; simulated = $metaFacts.Simulated; endReason = $metaFacts.EndReason; endMessage = $metaFacts.EndMessage; healthOnly = $false; usersPerCore = $usersPerCore
    processRows = $model.Rows.K.Length; processCount = $validK.Count; totalCpuSec = [Math]::Round($totalCpuMs / 1000.0, 1)
    generated = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    focus = $focusOut
}

$skippedTicks = 0
foreach ($e in $tick.ElapsedSec) { if ($e -gt 1.5 * $fastSec) { $skippedTicks++ } }
$tickMsSt = Get-CleanStats ([double[]]$tick.CollectMs)
$snapMsSt = Get-CleanStats ([double[]]$snap.CollectMs)
# burst mode: its duration from the tick flags; the spacing of the burst snapshots as measured (median)
$burstSnapshots = 0
$burstGaps = New-Object System.Collections.Generic.List[double]
for ($i = 0; $i -lt $nP; $i++) {
    if ($snap.Kind[$i] -ne 'B') { continue }
    $burstSnapshots++
    if ($snapSecArr[$i] -gt 0) { $burstGaps.Add($snapSecArr[$i]) }
}
$burstSnapSec = $null
if ($burstGaps.Count -gt 0) { $g = $burstGaps.ToArray(); [Array]::Sort($g); $burstSnapSec = [Math]::Round($g[[int][Math]::Floor(($g.Length - 1) / 2)], 1) }
$burstTicks = 0; $burstTickSec = 0.0
for ($i = 0; $i -lt $nT; $i++) {
    if (-not $tick.Burst[$i]) { continue }
    $burstTicks++
    $e = $tick.ElapsedSec[$i]
    if ($e -gt 0) { $burstTickSec += $e }
}
$collectorMs = 0.0; $collectorMax = $null
foreach ($k in $validK) {
    $pr = $procAll[$k]
    if (-not $pr.IsCollector) { continue }
    $collectorMs += [double]$pr.CpuMs
    if ($null -eq $collectorMax -or [double]$pr.CpuMaxPct -gt $collectorMax) { $collectorMax = [double]$pr.CpuMaxPct }
}
$collectorPct = $null
if ($totalCpuMs -gt 0) { $collectorPct = [Math]::Round(100.0 * $collectorMs / $totalCpuMs, 2) }
$burstSec = Get-MetaValue 'BurstIntervalSeconds'
if ($null -ne $burstSec) { $burstSec = [double]$burstSec }

# load limit: how long the capture stretched its snapshots (0 = never), when first and up to which interval; $null for a capture
# without the field
$loadGuardOut = $null
$guardMeta = Get-MetaValue 'LoadGuard'
$guardLimit = Get-WorkerPerfField $guardMeta 'LimitPct'
if ($null -ne $guardLimit) {
    $changes = @(Get-WorkerPerfField $guardMeta 'Changes' | Where-Object { $null -ne $_ })
    $firstMs = $null; $maxFactor = 1.0
    foreach ($c in $changes) {
        $factor = [double](Get-WorkerPerfField $c 'Factor')
        if ($null -eq $firstMs -and $factor -gt 1) { $firstMs = ConvertTo-ReportGuardMs (Get-WorkerPerfField $c 'Time') }
        $maxFactor = [Math]::Max($maxFactor, $factor)
    }
    $loadGuardOut = [ordered]@{ limitPct = [double]$guardLimit; throttledMin = [Math]::Round([double](Get-WorkerPerfField $guardMeta 'ThrottledSeconds') / 60.0, 2)
        firstMs = $firstMs; snapSec = [double]$model.Meta.SnapSec * $maxFactor }
}

$sourceLists = ConvertTo-ReportSources
# EventReadCounts counts the lookback and the capture together, LookbackReadCounts the lookback alone: the capture's own
# counters are the difference per log and counter, never below zero (a capture without LookbackReadCounts keeps its own).
# Without Ereignisse the capture read no events: no counter of the capture is shown (skipped names the reason).
$captureReads = [ordered]@{}
if (@($model.Skip) -notcontains 'Ereignisse') {
    $lookbackReads = $model.Meta['LookbackReadCounts']
    foreach ($id in @($model.Meta['EventReadCounts'].Keys)) {
        $c = $model.Meta['EventReadCounts'][$id]; $own = @{}
        foreach ($k in 'Dropped', 'Skipped', 'Unformatted') {
            $n = [long]$c[$k]
            if ($lookbackReads.Contains($id)) { $n = [Math]::Max([long]0, $n - [long]$lookbackReads[$id][$k]) }
            $own[$k] = $n
        }
        $captureReads[$id] = $own
    }
}
$eventReadsOut = ConvertTo-ReadCountsOut $captureReads -WithDropped
$quality = [ordered]@{
    skippedTicks = $skippedTicks
    tickMsAvg = (Get-Round $tickMsSt.Avg 1); tickMsMax = (Get-Round $tickMsSt.Max 1)
    snapMsAvg = (Get-Round $snapMsSt.Avg 1); snapMsMax = (Get-Round $snapMsSt.Max 1)
    burstSec = $burstSec; burstSnapshots = $burstSnapshots; burstSnapSec = $burstSnapSec
    burstTicks = $burstTicks; burstMin = [Math]::Round($burstTickSec / 60.0, 2)
    collectorCpuPct = $collectorPct; collectorCpuMaxPct = (Get-Round $collectorMax 2)
    loadGuard = $loadGuardOut
    unreadable = [ordered]@{ ticks = [int]$model.Unreadable.Ticks; snapshots = [int]$model.Unreadable.Snapshots
        events = [int]$model.Unreadable.Events; eventsBefore = [int]$model.Unreadable.EventsBefore
        printDrivers = [int]$model.Unreadable.PrintDrivers; printQueues = [int]$model.Unreadable.PrintQueues }
    sourceErrors = $sourceLists.Errors
    sources = $sourceLists.Sources
    eventReads = $eventReadsOut
}

$thresholdsOut = New-Object System.Collections.Generic.List[object]
foreach ($th in $thresholds.Values) {
    $thresholdsOut.Add([ordered]@{
            id = [string]$th.id; label = [string]$th.label; unit = [string]$th.unit; warn = [double]$th.warn; crit = [double]$th.crit
            ideal = [string]$th.ideal; origin = [string]$th.origin; source = [string]$th.source; url = [string]$th.url; note = [string]$th.note
            direction = [string]$th.direction; minOps = [double]$th.minOps
        })
}

#endregion

#region ---------- host series, volumes, shares, probes, events ---------------------------

$raw = $tick.Raw; $sig = $tick.Signal
$memUsedGB = New-Object double[] $nT; $commitGB = New-Object double[] $nT; $burst = New-Object double[] $nT
$diskR = New-Object double[] $nT; $diskW = New-Object double[] $nT; $netR = New-Object double[] $nT; $netS = New-Object double[] $nT
$inputMax = New-Object double[] $nT
$ramMb = [double]$model.Meta.RamMB
for ($i = 0; $i -lt $nT; $i++) {
    if ($ramMb -gt 0) { $memUsedGB[$i] = ($ramMb - $raw['MemAvailMB'][$i]) / 1024.0 } else { $memUsedGB[$i] = $nan }
    $commitGB[$i] = $raw['MemCommittedMB'][$i] / 1024.0
    $diskR[$i] = $raw['DiskReadBps'][$i] / 1024.0; $diskW[$i] = $raw['DiskWriteBps'][$i] / 1024.0
    $netR[$i] = $raw['NetRecvBps'][$i] / 1024.0; $netS[$i] = $raw['NetSentBps'][$i] / 1024.0
    if ($tick.Burst[$i]) { $burst[$i] = 1 }
}
foreach ($s in $sessions) {
    $in = $s.Input
    for ($i = 0; $i -lt $nT; $i++) { if ($in[$i] -gt $inputMax[$i]) { $inputMax[$i] = $in[$i] } }
}
# the write cache of MCS (overflow file and free space of its drive, GB): only what a recording with the cache measured
$cacheMeasured = [bool]$model.Measured['mcs.cache']
$cacheFileGB = New-Object double[] $nT; $cacheFreeGB = New-Object double[] $nT
for ($i = 0; $i -lt $nT; $i++) {
    $cacheFileGB[$i] = [double]::NaN; $cacheFreeGB[$i] = [double]::NaN
    if ($cacheMeasured) { $cacheFileGB[$i] = $raw['CacheFileMB'][$i] / 1024.0; $cacheFreeGB[$i] = $raw['CacheFreeMB'][$i] / 1024.0 }
}
$cacheOut = [ordered]@{ measured = $cacheMeasured }
# lastT: the time of the last tick with a value (the page says "zuletzt gemessen" when the recording went on without one)
$summary = Get-WorkerPerfCacheSummary @() @() @()
if ($cacheMeasured) { $summary = Get-WorkerPerfCacheSummary $raw['CacheFileMB'] $raw['CacheFreeMB'] $raw['CacheTotalMB'] }
foreach ($k in $summary.Keys) { if ($k -ne 'lastIndex') { $cacheOut[$k] = $(if ($cacheMeasured) { $summary[$k] } else { $null }) } }
$cacheOut['lastT'] = $null
if ($cacheMeasured -and $null -ne $summary.lastIndex) { $cacheOut['lastT'] = [long]$tick.TimeMs[[int]$summary.lastIndex] }
$hostOut = [ordered]@{
    cpu = (New-JsonSeries $sig['cpu.host'] 2); queue = (New-JsonSeries $sig['cpu.queue'] 2); steal = (New-JsonSeries $sig['cpu.steal'] 2)
    memUsedPct = (New-JsonSeries $sig['mem.used'] 1); memUsedGB = (New-JsonSeries $memUsedGB 2)
    commitPct = (New-JsonSeries $sig['mem.commit'] 1); commitGB = (New-JsonSeries $commitGB 2); pagesIn = (New-JsonSeries $sig['mem.pagesin'] 1)
    inputMax = (New-JsonSeries $inputMax 1)
    diskR = (New-JsonSeries $diskR 1); diskW = (New-JsonSeries $diskW 1)
    iopsR = (New-JsonSeries $raw['DiskReadIops'] 1); iopsW = (New-JsonSeries $raw['DiskWriteIops'] 1)
    netR = (New-JsonSeries $netR 1); netS = (New-JsonSeries $netS 1); burst = (New-JsonSeries $burst 0)
    coreMax = (New-JsonSeries $sig['cpu.coreMax'] 1); coreBusy = (New-JsonSeries $sig['cpu.coreBusy'] 0)
    perf = (New-JsonSeries $sig['cpu.perf'] 1); utility = (New-JsonSeries $sig['cpu.utility'] 1); pagesOut = (New-JsonSeries $sig['mem.pagesout'] 1)
    cacheFile = (New-JsonSeries $cacheFileGB 3); cacheFree = (New-JsonSeries $cacheFreeGB 1)
    sessions = (New-JsonSeries ([double[]]$snap.Sessions) 0); active = (New-JsonSeries ([double[]]$snap.ActiveSessions) 0)
    procs = (New-JsonSeries ([double[]]$snap.Processes) 0)
}

function New-IoEntry($Item) {
    # tick positions with a row (a latency or operations), with latency and operations
    $t = New-Object System.Collections.Generic.List[int]
    $ms = New-Object System.Collections.Generic.List[double]
    $ops = New-Object System.Collections.Generic.List[double]
    $rd = $Item.ReadMs; $wr = $Item.WriteMs; $lat = $Item.Latency; $op = $Item.Ops
    for ($i = 0; $i -lt $nT; $i++) {
        if ($rd[$i] -ne $rd[$i] -and $wr[$i] -ne $wr[$i] -and -not ($op[$i] -gt 0)) { continue }
        $t.Add($i); $ms.Add($lat[$i]); $ops.Add($op[$i])
    }
    return @{ T = (New-JsonIntegers $t); Ms = (New-JsonSeries $ms.ToArray() 1); Ops = (New-JsonSeries $ops.ToArray() 1) }
}
$volumesOut = New-Object System.Collections.Generic.List[object]
foreach ($v in @($model.Volumes)) {
    $io = New-IoEntry $v
    $volumesOut.Add([ordered]@{ name = [string]$v.Name; label = [string]$v.Label; kind = [string]$v.Kind; s = [int]$v.SessionIndex; backing = [string]$v.Backing; t = $io.T; ms = $io.Ms; ops = $io.Ops })
}
$sharesOut = New-Object System.Collections.Generic.List[object]
foreach ($v in @($model.Shares)) {
    $io = New-IoEntry $v
    $sharesOut.Add([ordered]@{ name = [string]$v.Name; label = [string]$v.Label; t = $io.T; ms = $io.Ms; ops = $io.Ops })
}
$probesOut = New-Object System.Collections.Generic.List[object]
foreach ($pb in @($model.Probes)) {
    $failed = New-Object bool[] $nP
    for ($i = 0; $i -lt $nP; $i++) { $failed[$i] = -not [string]::IsNullOrEmpty([string]$pb.Error[$i]) }
    $probesOut.Add([ordered]@{ name = [string]$pb.Name; role = [string]$pb.Role; host = [string]$pb.Host; port = [int]$pb.Port; ms = (New-JsonSeries ([double[]]$pb.Ms) 1); failed = $failed })
}
# without Prozesse no delay of the main application was measured: no tile, as without a configured main application
$mainAppOut = $null
if ($null -ne $model.MainApp -and @($model.Skip) -notcontains 'Prozesse') {
    $t = New-Object System.Collections.Generic.List[int]; $ms = New-Object System.Collections.Generic.List[double]
    $d = $model.MainApp.Delay
    for ($i = 0; $i -lt $nT; $i++) { if ($d[$i] -gt 0) { $t.Add($i); $ms.Add($d[$i]) } }
    # status like every tile: from the findings the delay series of the main application forms under the input-delay threshold
    $mainStatus = 0
    if ($thresholds.Contains('input.session')) {
        $mainSeries = @{ Id = 'input.session'; Resource = 'input'; Scope = 'global'; Instance = ''; Label = [string]$model.MainApp.Label; SessionIndex = -1
            TimeMs = $tick.TimeMs; ElapsedSec = $tick.ElapsedSec; Value = $d; Ops = $null }
        foreach ($f in @(Get-WorkerPerfFindings -Series @($mainSeries) -Thresholds $thresholds)) { if ([int]$f.Severity -gt $mainStatus) { $mainStatus = [int]$f.Severity } }
    }
    $mainAppOut = [ordered]@{ label = [string]$model.MainApp.Label; status = $mainStatus; t = (New-JsonIntegers $t); ms = (New-JsonSeries $ms.ToArray() 1) }
}
# every event of the capture; the session events of each session as positions in this list
$eventsOut = New-Object System.Collections.Generic.List[object]
$sessionEvents = @{}
foreach ($e in $events) {
    $si = [int](Get-WorkerPerfField $e 'SessionIndex')
    if ([string]$e.Group -eq 'session' -and $si -ge 0) {
        if (-not $sessionEvents.ContainsKey($si)) { $sessionEvents[$si] = New-Object System.Collections.Generic.List[int] }
        $sessionEvents[$si].Add($eventsOut.Count)
    }
    $eventsOut.Add((ConvertTo-WorkerPerfEventOut $e $eventOffset))
}

#endregion

#region ---------- sessions, applications, pairs ------------------------------------------

$inputTh = $null
if ($thresholds.Contains('input.session')) { $inputTh = $thresholds['input.session'] }
$sessOut = New-Object System.Collections.Generic.List[object]
foreach ($s in $sessions) {
    $sum = Get-EntitySummary $s
    $firstP = [int]$s.FirstP; $lastP = [int]$s.LastP
    for ($i = 0; $i -lt $nP; $i++) { if ($s.N[$i] -gt 0) { if ($firstP -lt 0 -or $i -lt $firstP) { $firstP = $i }; break } }
    for ($i = $nP - 1; $i -ge 0; $i--) { if ($s.N[$i] -gt 0) { if ($i -gt $lastP) { $lastP = $i }; break } }
    $first = $null; $last = $null; $durMin = $null
    if ($firstP -ge 0) {
        $first = [long]$snap.TimeMs[$firstP]; $last = [long]$snap.TimeMs[$lastP]
        $durSec = 0.0
        for ($i = $firstP; $i -le $lastP; $i++) { $durSec += $snapSecArr[$i] }
        $durMin = [Math]::Round($durSec / 60.0, 2)
    }
    # input delay: rows with a value; the share of "auffaellig" ticks is taken over the session's lifetime
    $in = $s.Input
    $inT = New-Object System.Collections.Generic.List[int]; $inMs = New-Object System.Collections.Generic.List[double]
    for ($i = 0; $i -lt $nT; $i++) { if ($in[$i] -gt 0) { $inT.Add($i); $inMs.Add($in[$i]) } }
    $inSt = Get-Stats $inMs.ToArray()
    $inWarnPct = $null
    if ($null -ne $inputTh) {
        $t0 = 0; $t1 = $nT - 1
        if ($firstP -ge 0) {
            if ($firstP -gt 0) { $t0 = [int]$snap.TickPos[$firstP - 1] + 1 }
            $t1 = [int]$snap.TickPos[$lastP]
        }
        $warnN = 0; $allN = 0
        if ($firstP -ge 0) {
            for ($i = $t0; $i -le $t1; $i++) { $allN++; if ($in[$i] -ge [double]$inputTh.warn) { $warnN++ } }
        }
        else {
            foreach ($v in $inMs) { $allN++; if ($v -ge [double]$inputTh.warn) { $warnN++ } }
        }
        if ($allN -gt 0) { $inWarnPct = [Math]::Round(100.0 * $warnN / $allN, 1) }
    }
    $rttSt = Get-CleanStats ([double[]]$s.Rtt)          # percentile and maximum of the snapshots; the mean is taken over time
    $activePct = $null
    if ([int]$s.SeenN -gt 0) { $activePct = [Math]::Round(100.0 * [int]$s.ActiveN / [int]$s.SeenN, 1) }
    $idleMaxMin = $null
    if ([double]$s.IdleMaxSec -eq [double]$s.IdleMaxSec) { $idleMaxMin = [Math]::Round([double]$s.IdleMaxSec / 60.0, 1) }
    $profileVolume = $null
    if ([int]$s.ProfileVolume -ge 0) { $profileVolume = [int]$s.ProfileVolume }
    $logon = $null
    if ($null -ne $s.Logon) { $logon = [long]$s.Logon }
    $ownEvents = [int[]]@()
    if ($sessionEvents.ContainsKey([int]$s.Index)) { $ownEvents = $sessionEvents[[int]$s.Index].ToArray() }
    $sessOut.Add([ordered]@{
            i = [int]$s.Index; id = [int]$s.Sid; user = [string]$s.User; domain = [string]$s.Domain; client = [string]$s.Client; logon = $logon
            first = $first; last = $last; durMin = $durMin; activePct = $activePct; idleMaxMin = $idleMaxMin
            cpuSec = [Math]::Round($sum.CpuMs / 1000.0, 1); cpuShare = [Math]::Round(100.0 * $sum.CpuMs / $cpuShareBase, 2)
            cpuAvg = (Get-Round $sum.CpuAvg 2); cpuP95 = (Get-Round $sum.CpuP95 2); cpuMax = (Get-Round $sum.CpuMax 2)
            wsAvg = (Get-Round $sum.WsAvg 0); wsMax = (Get-Round $sum.WsMax 0); privAvg = (Get-Round $sum.PrivAvg 0); privMax = (Get-Round $sum.PrivMax 0)
            ioMB = [Math]::Round($sum.IoBytes / 1MB, 1); procsAvg = [Math]::Round($sum.NAvg, 1); procsMax = $sum.NMax
            rttAvg = (Get-Round (Get-TimeMean ([double[]]$s.Rtt)) 1); rttP95 = (Get-Round $rttSt.P95 1); rttMax = (Get-Round $rttSt.Max 1)
            inP95 = (Get-Round $inSt.P95 1); inMax = (Get-Round $inSt.Max 1); inWarnPct = $inWarnPct; profileVolume = $profileVolume
            cpu = (New-JsonSeries $sum.Cpu 2); ws = (New-JsonSeries $sum.Ws 0); io = (New-JsonSeries $sum.Io 1); rtt = (New-JsonSeries ([double[]]$s.Rtt) 1)
            inT = (New-JsonIntegers $inT); inMs = (New-JsonSeries $inMs.ToArray() 1); events = $ownEvents
        })
}

$pairKeys = @($model.Pairs.Keys | Sort-Object -Property @{ Expression = { [int]$model.Pairs[$_].S } }, @{ Expression = { [int]$model.Pairs[$_].A } })
$appSessions = @{}
$pairsOut = New-Object System.Collections.Generic.List[object]
foreach ($key in $pairKeys) {
    $pr = $model.Pairs[$key]
    $a = [int]$pr.A
    if ($appSessions.ContainsKey($a)) { $appSessions[$a]++ } else { $appSessions[$a] = 1 }
    $wsAvg = [double]$pr.WsAvgKB / 1024.0             # mean over the time the pair had a living process
    $pairsOut.Add([ordered]@{
            s = [int]$pr.S; a = $a; inst = [int]$pr.Instances; cpuSec = [Math]::Round([double]$pr.CpuMs / 1000.0, 1)
            wsAvg = [Math]::Round($wsAvg, 0); wsMax = [Math]::Round([double]$pr.WsMaxKB / 1024.0, 0); ioMB = [Math]::Round([double]$pr.IoBytes / 1MB, 1)
        })
}

$appsOut = New-Object System.Collections.Generic.List[object]
foreach ($a in @($model.Apps)) {
    $sum = Get-EntitySummary $a
    $cpuShare = 100.0 * $sum.CpuMs / $cpuShareBase
    $wsMax = $sum.WsMax
    $withSeries = ($cpuShare -ge 0.1) -or ($wsMax -ge 50)
    $wsPerInst = $null
    if ($sum.NAvg -gt 0) { $wsPerInst = Get-Round ($sum.WsAvg / $sum.NAvg) 0 }
    $sessCount = 0
    if ($appSessions.ContainsKey([int]$a.Index)) { $sessCount = [int]$appSessions[[int]$a.Index] }
    $cpuS = $null; $wsS = $null
    if ($withSeries) { $cpuS = New-JsonSeries $sum.Cpu 2; $wsS = New-JsonSeries $sum.Ws 0 }
    $appsOut.Add([ordered]@{
            i = [int]$a.Index; name = [string]$a.Name; role = [string]$a.Role; roleLabel = [string]$a.RoleLabel; path = [string]$a.Path
            inst = [int]$a.Instances; sess = $sessCount; instAvg = [Math]::Round($sum.NAvg, 1); instMax = $sum.NMax
            cpuSec = [Math]::Round($sum.CpuMs / 1000.0, 1); cpuShare = [Math]::Round($cpuShare, 2)
            cpuAvg = (Get-Round $sum.CpuAvg 2); cpuP95 = (Get-Round $sum.CpuP95 2); cpuMax = (Get-Round $sum.CpuMax 2)
            wsAvg = (Get-Round $sum.WsAvg 0); wsMax = (Get-Round $wsMax 0); privMax = (Get-Round $sum.PrivMax 0); wsPerInst = $wsPerInst
            ioMB = [Math]::Round($sum.IoBytes / 1MB, 1); cpu = $cpuS; ws = $wsS
        })
}

#endregion

#region ---------- incidents --------------------------------------------------------------

$workerOrder = @('cpu', 'memory', 'disk', 'share', 'profile')
function ConvertTo-MainEntry($Main, [string]$Resource) {
    if ($null -eq $Main) { return $null }
    return [ordered]@{
        resource = $Resource; app = [string]$Main.App; a = [int]$Main.AppIndex; s = [int]$Main.SessionIndex; user = [string]$Main.User
        sharePct = (Get-Round $Main.SharePct 1); baselinePct = (Get-Round $Main.BaselinePct 1); growthMB = (Get-Round $Main.GrowthMB 1)
    }
}
$rankedK = @{}
$incOut = New-Object System.Collections.Generic.List[object]
$usedClasses = @{}                      # the classes the incidents carry: their sources go into the part sizing
foreach ($inc in $incidents) {
    $start = [long]$inc.StartMs; $end = [long]$inc.EndMs
    $signals = New-Object System.Collections.Generic.List[object]
    $own = @{}
    foreach ($f in @($inc.Findings)) {
        $sid = [string]$f.SignalId
        $unit = ''; $ideal = ''
        if ($thresholds.Contains($sid)) { $unit = [string]$thresholds[$sid].unit; $ideal = [string]$thresholds[$sid].ideal }
        if ([string]$f.Scope -eq 'session') { $own[[int]$f.SessionIndex] = $true }
        $signals.Add([ordered]@{
                id = $sid; label = [string]$f.Label; resource = [string]$f.Resource; instance = [string]$f.Instance; s = [int]$f.SessionIndex
                peak = (Get-Round $f.PeakValue 2); unit = $unit; ideal = $ideal; severity = [int]$f.Severity; start = [long]$f.StartMs; end = [long]$f.EndMs
            })
    }
    $affected = New-Object System.Collections.Generic.List[object]
    $focus = $false
    foreach ($x in @($inc.Affected)) {
        $affected.Add([ordered]@{ s = [int]$x.SessionIndex; peakMs = (Get-Round $x.PeakMs 1) })
        if ($focusSessions.Contains([int]$x.SessionIndex)) { $focus = $true }
    }
    foreach ($si in $own.Keys) { if ($focusSessions.Contains([int]$si)) { $focus = $true } }
    $near = $false
    if ($null -ne $reportedMs) { $near = ($reportedMs -ge ($start - $focusRadiusMs) -and $reportedMs -le ($end + $focusRadiusMs)) }

    $contrib = [ordered]@{}
    $main = $null
    $resKeys = @($inc.Contributors.Keys | Sort-Object -Property @{ Expression = { $ix = [array]::IndexOf($workerOrder, $_); if ($ix -lt 0) { 1000 } else { $ix } } }, @{ Expression = { $_ } })
    foreach ($r in $resKeys) {
        $rank = $inc.Contributors[$r]
        $procs = New-Object System.Collections.Generic.List[object]
        foreach ($p in @($rank.Processes)) {
            $rankedK[[int]$p.K] = $true
            $procs.Add([ordered]@{
                    k = [int]$p.K; name = [string]$p.Name; pid = [int]$p.Pid; s = [int]$p.SessionIndex
                    sharePct = (Get-Round $p.SharePct 1); baselinePct = (Get-Round $p.BaselinePct 1); growthMB = (Get-Round $p.GrowthMB 1)
                    role = [string]$p.Role; roleLabel = [string]$p.RoleLabel; isCollector = [bool]$p.IsCollector
                })
        }
        $apps = New-Object System.Collections.Generic.List[object]
        foreach ($p in @($rank.Apps)) { $apps.Add([ordered]@{ a = [int]$p.AppIndex; name = [string]$p.Name; sharePct = (Get-Round $p.SharePct 1); baselinePct = (Get-Round $p.BaselinePct 1) }) }
        $sess = New-Object System.Collections.Generic.List[object]
        foreach ($p in @($rank.Sessions)) { $sess.Add([ordered]@{ s = [int]$p.SessionIndex; user = [string]$p.User; sharePct = (Get-Round $p.SharePct 1); baselinePct = (Get-Round $p.BaselinePct 1) }) }
        $contrib[[string]$r] = [ordered]@{ measure = [string]$rank.Measure; scope = [string]$rank.Scope; procs = $procs.ToArray(); apps = $apps.ToArray(); sessions = $sess.ToArray() }
    }
    # what the text says about the cause of an 'engpass', for the page: main (the main cause) only when the text names one
    $cause = $null
    if ($null -ne $inc.Cause) {
        $c = $inc.Cause
        $causeSec = $null; $causeOther = $null
        if ([string]$c.Kind -eq 'main') { $main = ConvertTo-MainEntry $c.Main ([string]$c.Resource) }
        elseif ([string]$c.Kind -eq 'security') {
            $causeSec = [ordered]@{ label = [string]$c.Security.Label; sharePct = (Get-Round $c.Security.SharePct 1) }
            $causeOther = ConvertTo-MainEntry $c.Main ([string]$c.Resource)
        }
        $cause = [ordered]@{
            kind = [string]$c.Kind; resource = [string]$c.Resource; measure = [string]$c.Measure; scope = [string]$c.Scope
            minSharePct = [double]$c.MinSharePct; scan = [bool]$c.Scan; security = $causeSec; other = $causeOther
        }
    }
    $delayProcs = New-Object System.Collections.Generic.List[object]
    foreach ($p in @($inc.DelayProcesses)) {
        if ([int]$p.K -ge 0) { $rankedK[[int]$p.K] = $true }
        $delayProcs.Add([ordered]@{ name = [string]$p.Name; pid = [int]$p.Pid; k = [int]$p.K; s = [int]$p.SessionIndex; maxMs = (Get-Round $p.MaxMs 1); role = [string]$p.Role })
    }
    $endpoints = New-Object System.Collections.Generic.List[object]
    foreach ($p in @($inc.Endpoints)) { $endpoints.Add([ordered]@{ name = [string]$p.Name; role = [string]$p.Role; maxMs = (Get-Round $p.MaxMs 1); failed = [bool]$p.Failed }) }
    $ica = New-Object System.Collections.Generic.List[object]
    foreach ($p in @($inc.Ica)) { $ica.Add([ordered]@{ s = [int]$p.SessionIndex; maxMs = (Get-Round $p.MaxMs 1) }) }
    $products = New-Object System.Collections.Generic.List[object]
    foreach ($p in @($inc.Security.Products)) { $products.Add([ordered]@{ label = [string]$p.Label; sharePct = (Get-Round $p.SharePct 1) }) }
    $companion = $null
    if ($null -ne $inc.Companion) {
        $c = $inc.Companion
        $companion = [ordered]@{
            label = [string]$c.Label; sharePct = (Get-Round $c.SharePct 1); resource = [string]$c.Resource
            topIoApp = [string]$c.TopIoApp; topIoUser = [string]$c.TopIoUser; topIoS = [int]$c.TopIoSessionIndex
        }
    }
    $context = New-Object System.Collections.Generic.List[object]
    foreach ($c in @($inc.ChronicContext)) {
        $context.Add([ordered]@{
                incidentId = [int]$c.IncidentId; signalId = [string]$c.SignalId; label = [string]$c.Label; severity = [int]$c.Severity
                explains = [bool]$c.Explains; resource = [string](Get-WorkerPerfField $c 'Resource')
            })
    }
    $incEvents = New-Object System.Collections.Generic.List[object]
    foreach ($e in @($inc.Events)) { $incEvents.Add((ConvertTo-WorkerPerfEventOut $e $eventOffset)) }
    $lead = $null
    if ($null -ne $inc.Lead) { $lead = [string]$inc.Lead }
    # the event incidents of the capture that overlap this one (set by Add-WorkerPerfEventPatterns)
    $eventRefs = [int[]]@()
    $refs = Get-WorkerPerfField $inc 'EventIncidents'
    if ($null -ne $refs) { $eventRefs = [int[]]@($refs) }
    $classOut = Get-WorkerPerfClassOut $inc $sizing
    foreach ($c in $classOut.Classes) { $usedClasses[[string]$c.id] = $true }
    $entry = [ordered]@{
            id = [int]$inc.Id; type = [string]$inc.Type; chronic = [bool]$inc.Chronic; severity = [int]$inc.Severity
            start = $start; end = $end; durSec = [Math]::Round(($end - $start) / 1000.0, 1); lead = $lead; resources = [string[]]@($inc.Resources)
            text = [string](Get-WorkerPerfIncidentText -Incident $inc -Model $model -Thresholds $thresholds -Texts $texts -Unmeasured $unmeasured)
            causeText = [string](Get-WorkerPerfIncidentCauseText -Incident $inc -Model $model -Thresholds $thresholds -Texts $texts -Unmeasured $unmeasured)
            focus = $focus; nearReported = $near; scanActive = [bool]$inc.ScanActive; events = $incEvents.ToArray()
            signals = $signals.ToArray(); affected = $affected.ToArray(); main = $main; cause = $cause; contributors = $contrib
            delayProcs = $delayProcs.ToArray(); endpoints = $endpoints.ToArray(); ica = $ica.ToArray()
            security = [ordered]@{ products = $products.ToArray(); totalPct = (Get-Round $inc.Security.TotalPct 1) }
            companion = $companion; chronicContext = $context.ToArray()
            classes = $classOut.Classes; unchecked = $classOut.Unchecked; classLine = [string]$classOut.Line
            eventIncidents = $eventRefs; event = $null
        }
    # an input delay without bottleneck: unverified when -Skip Laufwerke left out the drives' latencies (the text then says
    # "ohne erkannten Engpass"), after its cause
    if ([string]$inc.Type -eq 'ohne-engpass') { $entry.Insert(@($entry.Keys).IndexOf('cause') + 1, 'unverified', (@($model.Skip) -contains 'Laufwerke')) }
    $incOut.Add($entry)
}
foreach ($inc in $eventIncidents) { $incOut.Add((ConvertTo-EventIncidentEntry $inc)) }
foreach ($inc in $cacheIncidents) { $incOut.Add((ConvertTo-EventIncidentEntry $inc)) }

#endregion

#region ---------- processes --------------------------------------------------------------

$selected = @{}
if ($validK.Count -gt 0) {
    $ks = $validK.ToArray()
    $cpuKey = New-Object double[] $ks.Length; $wsKey = New-Object double[] $ks.Length; $ioKey = New-Object double[] $ks.Length
    for ($i = 0; $i -lt $ks.Length; $i++) {
        $pr = $procAll[$ks[$i]]
        $cpuKey[$i] = [double]$pr.CpuMs; $wsKey[$i] = [double]$pr.WsMaxKB; $ioKey[$i] = [double]$pr.IoBytes
    }
    foreach ($k in (Get-TopIndices $cpuKey $ks $TopProcesses)) { $selected[$k] = $true }
    foreach ($k in (Get-TopIndices $wsKey $ks $TopProcesses)) { $selected[$k] = $true }
    foreach ($k in (Get-TopIndices $ioKey $ks ([int]($TopProcesses / 3)))) { $selected[$k] = $true }
    # the heaviest processes of every session, so each session detail view is meaningful
    $bySession = @{}
    for ($i = 0; $i -lt $ks.Length; $i++) {
        $si = [int]$procAll[$ks[$i]].SessionIndex
        if (-not $bySession.ContainsKey($si)) { $bySession[$si] = New-Object System.Collections.Generic.List[int] }
        $bySession[$si].Add($i)
    }
    foreach ($list in $bySession.Values) {
        $pos = $list.ToArray()
        $sk = New-Object int[] $pos.Length; $sc = New-Object double[] $pos.Length; $sw = New-Object double[] $pos.Length
        for ($j = 0; $j -lt $pos.Length; $j++) { $sk[$j] = $ks[$pos[$j]]; $sc[$j] = $cpuKey[$pos[$j]]; $sw[$j] = $wsKey[$pos[$j]] }
        foreach ($k in (Get-TopIndices $sc $sk 8)) { $selected[$k] = $true }
        foreach ($k in (Get-TopIndices $sw $sk 5)) { $selected[$k] = $true }
    }
    # every process named in an incident ranking, and the collector itself
    foreach ($k in $rankedK.Keys) { if ($k -ge 0 -and $k -lt $procAll.Count -and $null -ne $procAll[$k]) { $selected[[int]$k] = $true } }
    foreach ($k in $ks) { if ($procAll[$k].IsCollector) { $selected[$k] = $true } }
    # the print processes, for the print state
    foreach ($p in @($printState.Processes)) { $selected[[int]$p.K] = $true }
}
$selK = [int[]]@($selected.Keys | Sort-Object)

# per-snapshot CPU and carried-forward working set of the selected processes from the process rows
$isSel = New-Object bool[] ($procAll.Count + 1)
$pCpu = @{}; $pWs = @{}
foreach ($k in $selK) { $isSel[$k] = $true; $pCpu[$k] = New-Object double[] $nP; $pWs[$k] = New-WorkerPerfNanArray $nP }
$rows = $model.Rows
$rStart = $rows.Start; $rK = $rows.K; $rCpu = $rows.CpuMs; $rWs = $rows.WsKB
# the working set carried over a -From cut holds at the first snapshot for processes without a row there
$carried = $model.Carried
for ($i = 0; $i -lt $carried.K.Length; $i++) {
    $k = [int]$carried.K[$i]
    if ($k -ge 0 -and $isSel[$k]) { $pWs[$k][0] = [double]$carried.WsKB[$i] }
}
for ($p = 0; $p -lt $nP; $p++) {
    for ($r = $rStart[$p]; $r -lt $rStart[$p + 1]; $r++) {
        $k = $rK[$r]
        if ($k -lt 0 -or -not $isSel[$k]) { continue }
        $pCpu[$k][$p] += $rCpu[$r]; $pWs[$k][$p] = $rWs[$r]
    }
}
$printWs = @{}
foreach ($p in @($printState.Processes)) { $printWs[[int]$p.K] = $null }
$procOut = New-Object System.Collections.Generic.List[object]
foreach ($k in $selK) {
    $pr = $procAll[$k]
    $f0 = [int]$pr.FirstP; $f1 = [int]$pr.LastP
    $cpuA = $pCpu[$k]; $wsA = $pWs[$k]
    $carry = $nan; $lifeSec = 0.0; $cpuW = 0.0; $cpuSec = 0.0
    for ($p = $f0; $p -le $f1; $p++) {
        $cpuA[$p] = $cpuA[$p] * $capFactor[$p]
        if ($cpuA[$p] -eq $cpuA[$p]) { $cpuW += $cpuA[$p] * $snapWeight[$p]; $cpuSec += $snapWeight[$p] }
        if ($wsA[$p] -eq $wsA[$p]) { $carry = $wsA[$p] / 1024.0 }
        $wsA[$p] = $carry
        $lifeSec += $snapSecArr[$p]
    }
    if ($printWs.ContainsKey($k)) {
        # working set of a print process at its first and last snapshot with a value (MB, as in its series)
        $wsFirst = $null; $wsLast = $null
        for ($p = $f0; $p -le $f1; $p++) { if ($wsA[$p] -eq $wsA[$p]) { if ($null -eq $wsFirst) { $wsFirst = [Math]::Round($wsA[$p]) }; $wsLast = [Math]::Round($wsA[$p]) } }
        $printWs[$k] = @{ Start = $wsFirst; End = $wsLast }
    }
    # mean CPU load over the time the process was seen (see $snapWeight); where its snapshots stand for no time, the CPU
    # time over the capacity of the seconds measured
    $cpuAvg = $null
    if ($cpuSec -gt 0) { $cpuAvg = [Math]::Round($cpuW / $cpuSec, 2) }
    elseif ($lifeSec -gt 0 -and $cores -gt 0) { $cpuAvg = [Math]::Round([double]$pr.CpuMs / ($lifeSec * 1000.0 * $cores) * 100.0, 2) }
    $startMs = $null
    if ($null -ne $pr.StartMs) { $startMs = [long]$pr.StartMs }
    $procOut.Add([ordered]@{
            k = $k; pid = [int]$pr.Pid; name = [string]$pr.Name; role = [string]$pr.Role; roleLabel = [string]$pr.RoleLabel; services = [string]$pr.Services
            s = [int]$pr.SessionIndex; a = [int]$pr.AppIndex; start = $startMs; path = [string]$pr.Path; cmd = [string]$pr.Cmd
            first = [long]$snap.TimeMs[$f0]; last = [long]$snap.TimeMs[$f1]
            cpuSec = [Math]::Round([double]$pr.CpuMs / 1000.0, 1); cpuAvg = $cpuAvg; cpuMax = (Get-Round $pr.CpuMaxPct 2)
            wsAvg = (Get-Round ([double]$pr.WsAvgKB / 1024.0) 0); wsMax = (Get-Round ([double]$pr.WsMaxKB / 1024.0) 0); privMax = (Get-Round ([double]$pr.PrivMaxKB / 1024.0) 0)
            ioMB = [Math]::Round([double]$pr.IoBytes / 1MB, 1); handles = [int]$pr.Handles; threads = [int]$pr.Threads; isCollector = [bool]$pr.IsCollector
            o = $f0; cpu = (New-JsonSeries $cpuA 2 $f0 $f1); ws = (New-JsonSeries $wsA 0 $f0 $f1)
        })
}

#endregion

#region ---------- citrix, target comparison ----------------------------------------------

$citrixOut = New-Object System.Collections.Generic.List[object]
foreach ($c in @($model.Citrix)) {
    $citrixOut.Add([ordered]@{
            source = [string]$c.Source; s = [int]$c.SessionIndex; instance = [string]$c.Instance; metric = [string]$c.Metric
            avg = (Get-Round $c.Avg 2); max = (Get-Round $c.Max 2); n = [int]$c.N
        })
}
$sollOut = New-Object System.Collections.Generic.List[object]
foreach ($row in $sollIst) {
    $detail = ''
    if (-not $row.Measured) { $detail = [string]$row.Detail }
    $sollOut.Add([ordered]@{
            id = [string]$row.Id; label = [string]$row.Label; unit = [string]$row.Unit; ideal = [string]$row.Ideal
            warn = [double]$row.Warn; crit = [double]$row.Crit; origin = [string]$row.Origin; source = [string]$row.Source; url = [string]$row.Url; note = [string]$row.Note
            measured = [bool]$row.Measured; detail = $detail; status = [int]$row.Status; exceeded = [bool]$row.Exceeded
            avg = (Get-Round $row.Avg 2); p95 = (Get-Round $row.P95 2); max = (Get-Round $row.Max 2)
            pctNormal = (Get-Round $row.PctNormal 1); pctWarn = (Get-Round $row.PctWarn 1); pctCrit = (Get-Round $row.PctCrit 1)
            worstInstance = [string]$row.WorstInstance
        })
}

#endregion

#region ---------- lookback, print state ---------------------------------------------------

$beforeOut = New-ReportBefore

$driversOut = ConvertTo-ReportDrivers $printState
$queuesOut = New-Object System.Collections.Generic.List[object]
foreach ($q in @($printState.Queues)) {
    $queuesOut.Add([ordered]@{ name = [string]$q.Name; maxJobs = (Get-Round $q.MaxJobs 0); jobErrors = (Get-Round $q.JobErrors 0); notReadyErrors = (Get-Round $q.NotReadyErrors 0) })
}
$printProcsOut = New-Object System.Collections.Generic.List[object]
foreach ($p in @($printState.Processes)) {
    $ws = $printWs[[int]$p.K]
    $wsStart = $null; $wsEnd = $null
    if ($null -ne $ws) { $wsStart = $ws.Start; $wsEnd = $ws.End }
    $printProcsOut.Add([ordered]@{ k = [int]$p.K; name = [string]$p.Name; cpuMax = (Get-Round $p.CpuMaxPct 2); wsStartMB = $wsStart; wsEndMB = $wsEnd; wsMaxMB = (Get-Round $p.WsMaxMB 1) })
}
# the sources of the driver column "An einem Vorfall beteiligt": the event incidents of the capture (Ereignisse not left
# out) and of the lookback (read or partly read); "nein" holds only when both were read
$involvedCapture = @($model.Skip) -notcontains 'Ereignisse'
$involvedLookback = $beforeOut['status'] -eq 'read' -or $beforeOut['status'] -eq 'partial'
if ($involvedCapture -and $involvedLookback) { $involvedFrom = 'both' } elseif ($involvedCapture) { $involvedFrom = 'capture' }
elseif ($involvedLookback) { $involvedFrom = 'lookback' } else { $involvedFrom = 'none' }
$printOut = [ordered]@{ drivers = $driversOut; queues = $queuesOut.ToArray(); processes = $printProcsOut.ToArray(); involvedFrom = $involvedFrom }

#endregion

#region ---------- write report -----------------------------------------------------------

$snapKindText = [string]::Join('', [string[]]@($snap.Kind))
function Get-UnrecordedOut {
    # The event logs count as not recorded when the capture's sources name none of them and Ereignisse was not left out:
    # the page and the situation summary then never show a measured 0 for crashes and errors.
    if (@($model.Skip) -contains 'Ereignisse') { return }
    if (@($model.Sources.Keys | Where-Object { ([string]$_).StartsWith('events.') }).Count -gt 0) { return }
    [ordered]@{ id = 'Ereignisse'; label = [string]$texts['skip.label.Ereignisse']; text = [string]$texts['unrecorded.text.Ereignisse']
        places = [string[]]@($script:WorkerPerfCategories['Ereignisse'].Places) }
}
# the part sizing: what the page needs to show the new values and the sources of the classes (only the sources that a
# class of these report data or a signal names)
$sizingSignals = New-Object System.Collections.Generic.List[object]
$sizingSourceIds = New-Object System.Collections.Generic.List[string]
foreach ($id in $sizing.Classes.Keys) { if ($usedClasses.ContainsKey($id)) { foreach ($s in $sizing.Classes[$id].Sources) { if (-not $sizingSourceIds.Contains($s)) { $sizingSourceIds.Add($s) } } } }
foreach ($id in $sizing.Signals.Keys) {
    $sg = $sizing.Signals[$id]
    $sizingSignals.Add([ordered]@{ id = [string]$id; label = [string]$sg.Label; note = [string]$sg.Note; sources = [string[]]@($sg.Sources) })
    foreach ($s in $sg.Sources) { if (-not $sizingSourceIds.Contains($s)) { $sizingSourceIds.Add($s) } }
}
$coreBusyRecorded = $null
if ($null -ne $model.Meta['CoreBusyPct']) { $coreBusyRecorded = [double]$model.Meta['CoreBusyPct'] }
$sizingOut = [ordered]@{
    catalogueVersion = [string]$sizing.Version; coreBusyPct = $coreBusyRecorded; coreBusyNow = [double]$sizing.Thresholds.coreBusyPct.Value
    measured = [ordered]@{
        coreMax = [bool]$model.Measured['cpu.coreMax']; coreBusy = [bool]$model.Measured['cpu.coreBusy']; perf = [bool]$model.Measured['cpu.perf']
        utility = [bool]$model.Measured['cpu.utility']; pagesOut = [bool]$model.Measured['mem.pagesout']
    }
    signals = $sizingSignals.ToArray()
    sources = @($sizing.Sources.Keys | Where-Object { $sizingSourceIds.Contains($_) } | ForEach-Object {
            $src = $sizing.Sources[$_]
            [ordered]@{ id = [string]$_; title = [string]$src.Title; url = [string]$src.Url; date = [string]$src.Date; kind = [string]$src.Kind } })
}

# ZB-R72: the quick path further up (`if ($model.Meta.HealthOnly)`) assembles the report data of a quick run on its own (meta, quality,
# before, print, then the same guide, copy text and mask steps); a field added here must be considered there too, and the other way round
$data = [ordered]@{
    meta = $meta; quality = $quality; thresholds = $thresholdsOut.ToArray()
    tickT = (New-JsonIntegers $tick.TimeMs); snapT = (New-JsonIntegers $snap.TimeMs); snapKind = $snapKindText
    host = $hostOut; volumes = $volumesOut.ToArray(); shares = $sharesOut.ToArray(); probes = $probesOut.ToArray()
    mainApp = $mainAppOut; events = $eventsOut.ToArray()
    sessions = $sessOut.ToArray(); apps = $appsOut.ToArray(); pairs = $pairsOut.ToArray(); procs = $procOut.ToArray()
    citrix = $citrixOut.ToArray(); sollIst = $sollOut.ToArray(); incidents = $incOut.ToArray()
    unmeasured = [ordered]@{ input = [bool]$unmeasured.Input; worker = [string[]]@($unmeasured.Worker) }
    sizing = $sizingOut
    cache = $cacheOut
    noFinding = ($incOut.Count -eq 0)
    before = $beforeOut; print = $printOut; eventsOutsideCut = [int]$model.EventsOutsideCut
    # the application list as read (like thresholds): its keys are identifiers, its labels and process patterns are
    # masked with the other data
    appList = (ConvertTo-PlainData $appList)
    # the health picture: values read once at the start, graded by the catalogue; its texts follow below
    health = (Get-WorkerPerfHealthResult -Model $model -Catalogue $healthCatalogue -EventConfig $eventConfig -Roles $roles -Texts $texts)
    # the categories -Skip left out, with their reason and the places of the page that depend on them (last field)
    skipped = @(Get-WorkerPerfSkippedOut -Skip $model.Skip -Texts $texts)
    # the categories the capture never recorded, in the form of skipped without a switch (id, label, reason, places): the
    # event logs of a capture from before their recording (its sources name no log events.<id>), unless -Skip left them out
    unrecorded = @(Get-UnrecordedOut)
}

# The guided report (rulings P3-R8, P3-R9): guidance, ranking, situation summary, groups and copy texts are built from the
# report data before the names are replaced; with -Mask the free texts are cleared first (a hint of the situation summary
# may quote meta.endMessage), and every new field is masked with all other data. The copy texts are wrapped last, after
# the names in their paragraphs were replaced: a replacement has another length, and a name split by the wrapper would
# not be found.
if ($Mask) {
    # The free texts go first, in place: nothing of the uncleared data is written anywhere after this.
    Write-Host 'Maskiere Namen ...'
    Clear-WorkerPerfReportFreeText $data
}

$captureInc = @($data['incidents'])
$beforeInc = @($data['before']['incidents'])
$allInc = @($captureInc + $beforeInc)
$factsOf = Add-ReportIncidentGuide -Incidents $allInc -Data $data
if ($null -ne $GroupSink) {
    # the comparison of several recordings needs the incidents with their guidance and the figures, not the page
    $GroupSink.Add(@{ Data = $data; SollIst = $sollIst; Series = $series; Findings = $findings; Model = $model })
    return
}
# rank: 1-based in its own list; the capture's incidents by importance, the lookback's by time
$order = [int[]]@(Get-WorkerPerfIncidentRanking -Incidents $captureInc)
$incById = @{}
foreach ($inc in $captureInc) { $incById[[int]$inc['id']] = $inc }
for ($n = 0; $n -lt $order.Length; $n++) { $incById[$order[$n]]['rank'] = $n + 1 }
Set-ReportBeforeRank $beforeInc
$lagebild = Get-WorkerPerfLagebild -Incidents $captureInc -Data $data -Catalogue $guidance -Texts $texts
$groups = @(Get-WorkerPerfIncidentGroups -Incidents $captureInc -Order $order -OffsetMinutes $eventOffset -Texts $texts)
# the copy texts as unwrapped paragraphs, one list per incident of allInc
$copyParagraphs = Get-ReportCopyParagraphs -Incidents $allInc -Data $data -FactsOf $factsOf
$summaryParagraphs = [string[]]@(Get-WorkerPerfCopySummaryParagraphs -Incidents $captureInc -Order $order -Lagebild $lagebild -Data $data -Catalogue $guidance -Texts $texts -Before $beforeInc -Facts $factsOf)
# the catalogue as read (like thresholds): set below, masked as one composed text in a masked run (ruling P3-R10)
$data['guidance'] = $null
$data['lagebild'] = $lagebild
$data['order'] = $order
$data['groups'] = $groups

if ($Mask) {
    # the summary goes into the data as it is, like the incidents' paragraphs (Add-ReportCopyTexts)
    Add-ReportCopyTexts -Incidents $allInc -Paragraphs $copyParagraphs -Data $data -AnonymousMask $null
    $data['copyAll'] = [ordered]@{ named = $summaryParagraphs; anonymous = $null }
}
else {
    $data['guidance'] = ConvertTo-PlainData $guidance
    # the version without names: the replacements of a masked report of level Alles, in the paragraphs before wrapping
    $anonymousMask = New-ReportMask 'Alles'
    Add-ReportCopyTexts -Incidents $allInc -Paragraphs $copyParagraphs -Data $data -AnonymousMask $anonymousMask
    # the summary without names never quotes free text of the server (ruling P3-R44): with an end message, its Lagebild
    # is built again without it (the hint without a message, as in a masked report). No other copied field of the
    # server reaches a copy text.
    $anonymousSummary = $summaryParagraphs
    $keptEndMessage = $data['meta']['endMessage']
    if (-not [string]::IsNullOrEmpty([string]$keptEndMessage)) {
        $data['meta']['endMessage'] = $null
        try {
            $anonymousLagebild = Get-WorkerPerfLagebild -Incidents $captureInc -Data $data -Catalogue $guidance -Texts $texts
            $anonymousSummary = [string[]]@(Get-WorkerPerfCopySummaryParagraphs -Incidents $captureInc -Order $order -Lagebild $anonymousLagebild -Data $data -Catalogue $guidance -Texts $texts -Before $beforeInc -Facts $factsOf)
        }
        finally { $data['meta']['endMessage'] = $keptEndMessage }
    }
    $data['copyAll'] = [ordered]@{ named = Format-WorkerPerfCopyLines $summaryParagraphs
        anonymous = Format-WorkerPerfCopyLines ([string[]]@($anonymousSummary | ForEach-Object { ConvertTo-WorkerPerfAnonymousText $_ $anonymousMask })) }
}

$done = 'Bericht erstellt in {0} s (davon Einlesen ' + $loadSec.ToString('0.0', $inv) + ' s): {1}'
Complete-Report -Data $data -Done $done -Details @(("  {0} Takte, {1} Schnappschuesse, {2} Vorfaelle, {3} Sitzungen, {4} Prozesse im Bericht" -f $nT, $nP, $incOut.Count, $sessOut.Count, $procOut.Count))

#endregion
