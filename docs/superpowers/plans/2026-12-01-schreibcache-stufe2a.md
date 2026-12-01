# Schreibcache von MCS, Stufe 2a: messen und zeigen – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Der Collector zeichnet je Takt Größe der Überlaufdatei und freien Platz des Cache-Laufwerks auf, und der Bericht zeigt beides in einem eigenen Block mit Kachel und Kurve – nur auf Servern mit MCS I/O.

**Architecture:** Drei neue Spalten am Ende von `ticks.csv`, die einer Aufzeichnung fehlen dürfen (wie die fünf Spalten der Größe des Servers). Die Windows-Quelle findet das Cache-Laufwerk einmal beim Start über die Datei `mcsdif.vhdx` im Stammverzeichnis und liest je Takt zwei Verzeichniswerte. Der Bericht bekommt einen Datenblock `cache` und einen eigenen Abschnitt außerhalb der Soll-Ist-Kacheln und der 14 Diagramme.

**Tech Stack:** Windows PowerShell 5.1 (`System.IO.DriveInfo`, `System.IO.FileInfo`), HTML/JavaScript der Berichtsvorlage. Tests: PowerShell 7 mit Pester 5, Node mit Playwright.

**Spec:** `docs/superpowers/specs/2026-11-26-schreibcache-design.md` (bindend), mit dem Abschnitt „Ergebnis des Probelaufs“.

**Nicht in diesem Plan (Stufe 2b, eigener Plan danach):** Warnung (Vorausschau), kritischer Vorfall (feste Grenze), neue Situation im Katalog der Anleitung, Drehbuch-Abschnitt mit knappem Laufwerk. Stufe 2a legt keine Schwelle in `thresholds.json` an: ein Eintrag dort gäbe jedem Bericht eine Soll-Ist-Zeile „nicht gemessen“, auch ohne MCS.

## Global Constraints

- **Spalten:** `CacheFileMB`, `CacheFreeMB`, `CacheTotalMB`, in dieser Reihenfolge nach `PagesOutPerSec`; ganze MB; leer, wenn nicht gemessen. Formatversion bleibt 3.
- **Alte Aufzeichnungen** (19 oder 24 Spalten) bleiben lesbar; ihr Bericht zeigt den Block nicht.
- **Kennung der Quelle:** `mcs.cache` in `Sources` der Aufzeichnung (`Available`, `Detail`). Keine Signalkennung, keine Schwelle.
- **Erkennung:** das erste fest eingebaute, bereite Laufwerk mit `mcsdif.vhdx` im Stammverzeichnis, einmal beim Start; kein Laufwerk gefunden → `Available = $false`, `Detail = 'mcsdif.vhdx nicht gefunden'`, kein Lesen je Takt.
- **Nur lesen:** die Datei wird nie geöffnet (Verzeichniseintrag und Laufwerksdaten).
- **Ein Lesefehler je Takt** kostet nur die Werte dieses Takts; eine Warnung je Lauf (`Write-WarningOnce`), die Aufzeichnung läuft weiter.
- **Bericht:** ohne Messwert kein Block, keine Kachel, keine Kurve, kein Hinweis „nicht gemessen“.
- **Hinweis Überlauf:** ist die Überlaufdatei zwischen erstem und letztem gemessenen Takt um mindestens 100 MB gewachsen, sagt die Kachel das; kein Vorfall.
- **Zählungen bleiben:** `sollIst` 12 Zeilen, 14 Diagramme in `#charts`, Kachelzeilen in `#tiles` unverändert.
- **Wortregel:** die gemessene Maschine heißt „Server“. **Keine echten Namen**; Laufwerksbuchstaben sind erlaubt.
- **Windows PowerShell 5.1**, `src/*.ps1` reines ASCII.
- **Tests gezielt** je Task; die ganze Suite einmal am Ende (rund 45 Minuten, im Hintergrund mit langem Zeitlimit).
- **Commits:** englisch, im Imperativ, ein Commit je Task, mit den Attributionszeilen der Sitzung.

## Review Focus

1. **Server ohne MCS I/O:** Aufzeichnung und Bericht wie heute; Spalten leer, Quelle `mcs.cache` nicht verfügbar, kein Block. → Task 1, 3
2. **Aufzeichnung von vor diesem Baustein** (24 Spalten) und von vor der Größe des Servers (19 Spalten): lädt, Bericht ohne Block. → Task 2
3. **Laufwerk verschwindet oder Datei nicht lesbar mitten im Lauf:** leere Werte ab diesem Takt, eine Warnung, kein Abbruch; die Kurve zeigt die Lücke. → Task 1, 3
4. **Nur ein Teil der Takte gemessen** (Start ohne Werte): „gewachsen“ rechnet zwischen erstem und letztem gemessenen Takt. → Task 2
5. **Laufwerk ohne Größe (0 MB):** kein Anteil in Prozent, keine Division durch 0. → Task 2

## File Structure

| Datei | Verantwortung |
|---|---|
| `src/WorkerPerf.Common.ps1` | Kopfzeile von `ticks.csv`, Liste der Spalten, die fehlen dürfen |
| `src/WorkerPerf.Capture.ps1` | Zeile je Takt: drei Werte anhängen |
| `src/WorkerPerf.Sources.Windows.ps1` | Cache-Laufwerk finden, je Takt lesen, Quelle `mcs.cache` |
| `src/WorkerPerf.Sources.Simulation.ps1` | simulierte Werte, Quelle `mcs.cache` |
| `src/WorkerPerf.Load.ps1` | `Model.Measured['mcs.cache']`, Rohspalten |
| `src/New-WorkerPerfReport.ps1` | Reihen `host.cacheFile`, `host.cacheFree`, Block `cache` |
| `src/texts.de.json` | Name der Quelle |
| `src/report-template.html` | Abschnitt `#xcache` mit Kachel und Kurve |
| `src/Test-WorkerPerfSources.ps1` | Prüfung `mcs.cache` deckt die Quelle ab |
| `src/guidance.de.json`, `docs/guidance/quellen.md` | Wortlaut zu den Indikatoren „Citrix MCS“ |
| `README.md`, `docs/superpowers/uebergabe.md`, `pages/` | Beschreibung, Stand, Demo |

---

### Task 1: Aufzeichnen (Format, Windows-Quelle, Simulation)

**Files:**
- Modify: `src/WorkerPerf.Common.ps1` (`$script:WorkerPerfHeaders['ticks.csv']`, `$script:WorkerPerfTickOptionalColumns`), `src/WorkerPerf.Capture.ps1` (`ConvertTo-WorkerPerfFastRows`), `src/WorkerPerf.Sources.Windows.ps1` (`Initialize-WorkerPerfSource`, `Get-WorkerPerfFastSample`, `ConvertTo-WorkerPerfWinFastSample`), `src/WorkerPerf.Sources.Simulation.ps1` (`Get-WorkerPerfFastSample`, Quellen), `src/Test-WorkerPerfSources.ps1` (Katalogeintrag `mcs.cache`), `tests/TestHelpers.ps1` (`New-OldCaptureCopy`)
- Test: `tests/Common.Tests.ps1`, `tests/Schedule.Tests.ps1`, `tests/WindowsSource.Tests.ps1`, `tests/Simulation.Tests.ps1`, `tests/Sources.Tests.ps1`

**Interfaces:**
- Produces:
  - Spalten und Probenfelder `CacheFileMB`, `CacheFreeMB`, `CacheTotalMB` (Zahl oder `$null`) an jeder schnellen Probe beider Quellen.
  - `Find-WorkerPerfCacheDrive([object[]]$Drives = $null)` → Stammverzeichnis (`'D:\'`) oder `''`. `$Drives`: Objekte mit `DriveType`, `IsReady`, `RootDirectory.FullName` (Tests); Standard `[System.IO.DriveInfo]::GetDrives()`. Ein Laufwerk, dessen Abfrage scheitert, wird übergangen.
  - `Get-WorkerPerfCacheStats([string]$Root)` → `@{ FileMB; FreeMB; TotalMB; Error }`; `$Root` leer → alle Werte `$null`, `Error = ''`. Datei fehlt oder Lesefehler → betroffene Werte `$null`, `Error` mit Text.
  - Zustand der Windows-Quelle: `$state.CacheRoot`. `Sources['mcs.cache'] = @{ Available; Detail }` mit `Detail = '<Laufwerk> (mcsdif.vhdx)'` oder `'mcsdif.vhdx nicht gefunden'`.
  - Simulation: `Sources['mcs.cache'].Available = $true`, `Detail = 'D: (mcsdif.vhdx)'`; Werte: Laufwerk 61440 MB; Überlaufdatei beginnt bei 2048 MB und wächst je Minute um 40 MB; frei = 40960 MB minus Wachstum der Datei (in allen drei Drehbüchern gleich, ohne Rauschen).
  - `New-OldCaptureCopy` entfernt so viele letzte Spalten, wie `$script:WorkerPerfTickOptionalColumns` hat, und die Quelle `mcs.cache`.

- [ ] **Step 1: Die fehlschlagenden Tests schreiben**

```powershell
# tests/Common.Tests.ps1 (Aussage geaendert: 27 Spalten, die letzten 8 duerfen fehlen)
$h.Count | Should -Be 27; $h[-8..-1] | Should -Be $WorkerPerfTickOptionalColumns
$WorkerPerfTickOptionalColumns[-3..-1] | Should -Be @('CacheFileMB', 'CacheFreeMB', 'CacheTotalMB')

# tests/Schedule.Tests.ps1: eine Probe mit CacheFileMB = 20499, CacheFreeMB = 19816, CacheTotalMB = 61439
$cells[-3..-1] | Should -Be @('20499', '19816', '61439')
# und mit $null in allen dreien
$cells[-3..-1] | Should -Be @('', '', '')

# tests/WindowsSource.Tests.ps1
It 'findet das Cache-Laufwerk ueber die Ueberlaufdatei im Stammverzeichnis' {
    $root = Join-Path $TestDrive 'd'; $null = New-Item $root -ItemType Directory; Set-Content (Join-Path $root 'mcsdif.vhdx') 'x'
    $other = Join-Path $TestDrive 'c'; $null = New-Item $other -ItemType Directory
    $drive = { param($p, $type, $ready) [pscustomobject]@{ DriveType = $type; IsReady = $ready; RootDirectory = [pscustomobject]@{ FullName = $p } } }
    Find-WorkerPerfCacheDrive @((& $drive $other 'Fixed' $true), (& $drive $root 'Fixed' $true)) | Should -Be $root
    Find-WorkerPerfCacheDrive @((& $drive $root 'Network' $true), (& $drive $root 'Fixed' $false)) | Should -Be ''   # Review Focus 1
    Find-WorkerPerfCacheDrive @() | Should -Be ''
}
It 'liest ohne Cache-Laufwerk nichts und meldet keinen Fehler' {                                   # Review Focus 1
    $s = Get-WorkerPerfCacheStats ''
    $s.FileMB | Should -BeNullOrEmpty; $s.FreeMB | Should -BeNullOrEmpty; $s.TotalMB | Should -BeNullOrEmpty; $s.Error | Should -Be ''
}
It 'liefert leere Werte und einen Grund, wenn die Datei nicht mehr da ist' {                       # Review Focus 3
    $s = Get-WorkerPerfCacheStats (Join-Path $TestDrive 'gibt-es-nicht')
    $s.FileMB | Should -BeNullOrEmpty; $s.Error | Should -Not -BeNullOrEmpty
}

# tests/Simulation.Tests.ps1
It 'liefert in jeder Probe die Werte des Schreibcaches' {
    # nach Initialize-WorkerPerfSource im Drehbuch Stunde: erste Probe und Probe nach 30 Minuten
    $first.CacheTotalMB | Should -Be 61440; $first.CacheFileMB | Should -Be 2048; $first.CacheFreeMB | Should -Be 40960
    $later.CacheFileMB | Should -Be 3248; $later.CacheFreeMB | Should -Be 39760
    $info.Sources['mcs.cache'].Available | Should -BeTrue
}
```

`tests/Sources.Tests.ps1`: verlangt der Test „deckt jedes Signal ab“ auch Kennungen von Quellen, kommt `mcs.cache` in `Signals` der Prüfung `mcs.cache`; sonst bleibt `Signals` leer und der bestehende Test `@($check[0].Signals).Count | Should -Be 0` bleibt.

- [ ] **Step 2: Tests ausführen und Fehlschlag sehen**

Run: `pwsh -NoProfile -File tests/Invoke-Tests.ps1 -Path tests/Common.Tests.ps1`, dann `tests/Schedule.Tests.ps1`, `tests/WindowsSource.Tests.ps1`, `tests/Simulation.Tests.ps1`
Expected: FAIL – 24 statt 27 Spalten; `Find-WorkerPerfCacheDrive` unbekannt; Felder fehlen

- [ ] **Step 3: Umsetzen** – Kopfzeile und Liste; drei Werte mit Formatcode `0` am Ende der Zeile; `Find-WorkerPerfCacheDrive` beim Start in `Initialize-WorkerPerfSource` (nach den Zählergruppen, vor `$script:WinState = $state`); `Get-WorkerPerfCacheStats $st.CacheRoot` in `Get-WorkerPerfFastSample`, die drei Werte als Parameter `-Cache` an `ConvertTo-WorkerPerfWinFastSample`; Warnung einmal über `Write-WarningOnce 'mcs.cache' …`; Simulation nach „Interfaces“.

- [ ] **Step 4: Tests ausführen**

Run: die vier Dateien aus Step 2, dazu `tests/Collector.Tests.ps1`, `tests/Capture.Tests.ps1`, `tests/Sources.Tests.ps1`, `tests/Compat.Tests.ps1`
Expected: `Failed: 0` in allen

- [ ] **Step 5: Commit**

```bash
git add src tests
git commit -m "Record the MCS write cache file and the free space of its drive per tick"
```

---

### Task 2: Laden und Berichtsdaten

**Files:**
- Modify: `src/WorkerPerf.Load.ps1` (Modell der Aufzeichnung und des Schnelllaufs), `src/New-WorkerPerfReport.ps1` (`$hostOut`, `$data` in beiden Zweigen), `src/texts.de.json`
- Test: `tests/Load.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Mask.Tests.ps1` (nur ausführen)

**Interfaces:**
- Consumes: Spalten und Quelle aus Task 1.
- Produces:
  - `Model.Measured['mcs.cache']` = die Kopfzeile hat `CacheFreeMB` **und** die Quelle `mcs.cache` ist verfügbar (oder fehlt in `Sources`) **und** mindestens ein Takt hat einen Wert. Im Schnelllauf `$false`.
  - `Get-WorkerPerfCacheSummary([double[]]$FileMB, [double[]]$FreeMB, [double[]]$TotalMB)` → `[ordered]@{ totalGB; fileStartGB; fileEndGB; grewGB; overflowGrew; freeEndGB; freeMinGB; freePctEnd }`; GB mit einer Nachkommastelle; `grewGB` = letzter minus erster gemessener Wert der Datei; `overflowGrew` = Wachstum ≥ 100 MB; `freePctEnd` = `$null` bei Größe 0; alle Werte `$null`, wenn kein Takt gemessen ist.
  - Berichtsdaten: `host.cacheFile`, `host.cacheFree` (Reihen in GB, eine Nachkommastelle, Lücke bei fehlendem Wert); `cache = { measured: bool, … Felder der Zusammenfassung }` in beiden `$data`-Zweigen (Schnelllauf: `measured = false`, Rest `null`).
  - `texts.de.json`: `"source.mcs.cache": "Schreibcache von MCS (Überlaufdatei)"`.

- [ ] **Step 1: Die fehlschlagenden Tests schreiben**

```powershell
# tests/Load.Tests.ps1
It 'kennt den Schreibcache als gemessen, wenn Spalte, Quelle und Werte da sind' {
    (Read-WorkerPerfCapture $Run).Measured['mcs.cache'] | Should -BeTrue
    (Read-WorkerPerfCapture $OldRun).Measured['mcs.cache'] | Should -BeFalse                       # Review Focus 2
}
It 'fasst den Schreibcache zusammen: <Name>' -TestCases @(
    @{ Name = 'gewachsen'; File = @(2048, 2100, 2200); Free = @(40960, 40908, 40808); Total = @(61440, 61440, 61440); Grew = 0.1; Over = $true; Pct = 66.4 }
    @{ Name = 'kaum gewachsen'; File = @(2048, 2050, 2099); Free = @(40960, 40958, 40909); Total = @(61440, 61440, 61440); Grew = 0; Over = $false; Pct = 66.6 }
    @{ Name = 'Start ohne Werte'; File = @([double]::NaN, 2048, 2348); Free = @([double]::NaN, 40960, 40660); Total = @([double]::NaN, 61440, 61440); Grew = 0.3; Over = $true; Pct = 66.2 }   # Review Focus 4
) {
    $s = Get-WorkerPerfCacheSummary ([double[]]$File) ([double[]]$Free) ([double[]]$Total)
    $s.grewGB | Should -Be $Grew; $s.overflowGrew | Should -Be $Over; $s.freePctEnd | Should -Be $Pct; $s.totalGB | Should -Be 60
}
It 'rechnet ohne Groesse keinen Anteil und ohne Messung nichts' {                                  # Review Focus 5
    (Get-WorkerPerfCacheSummary ([double[]]@(1)) ([double[]]@(1)) ([double[]]@(0))).freePctEnd | Should -BeNullOrEmpty
    $none = Get-WorkerPerfCacheSummary ([double[]]@([double]::NaN)) ([double[]]@([double]::NaN)) ([double[]]@([double]::NaN))
    $none.totalGB | Should -BeNullOrEmpty; $none.overflowGrew | Should -BeFalse
}

# tests/Report.Tests.ps1
It 'fuehrt den Schreibcache in den Berichtsdaten, ohne die Soll-Ist-Zeilen zu aendern' {
    $D.cache.measured | Should -BeTrue; $D.cache.totalGB | Should -Be 60; $D.cache.overflowGrew | Should -BeTrue
    @($D.host.cacheFree).Count | Should -Be @($D.tickT).Count; $D.sollIst.Count | Should -Be 12
    @($D.quality.sources | Where-Object { $_.id -eq 'mcs.cache' }).Count | Should -Be 1
}
It 'zeigt fuer eine Aufzeichnung ohne die Spalten keinen Schreibcache' {                           # Review Focus 2
    $Old.cache.measured | Should -BeFalse; $Old.cache.totalGB | Should -BeNullOrEmpty
}
```

Die Namen `$Run`, `$OldRun`, `$D`, `$Old` stehen für die Aufzeichnungen und Berichte, die die Dateien schon aufbauen (`New-TestReports`, `New-OldCaptureCopy`).

- [ ] **Step 2: Tests ausführen und Fehlschlag sehen**

Run: `pwsh -NoProfile -File tests/Invoke-Tests.ps1 -Path tests/Load.Tests.ps1`, dann `tests/Report.Tests.ps1`
Expected: FAIL – `Get-WorkerPerfCacheSummary` unbekannt, `cache` fehlt in den Daten

- [ ] **Step 3: Umsetzen** (Signaturen und Werte aus „Interfaces“; die Zusammenfassung in `src/WorkerPerf.Load.ps1`)

- [ ] **Step 4: Tests ausführen**

Run: `tests/Load.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Mask.Tests.ps1`, `tests/HealthOnly.Tests.ps1`
Expected: `Failed: 0`; meldet der Maskierungstest ein neues Textfeld, wird es in `tests/MaskCensus.json` eingeordnet (erwartet: keines, der Block hat nur Zahlen und Wahrheitswerte)

- [ ] **Step 5: Commit**

```bash
git add src tests
git commit -m "Load the MCS write cache and put it into the report data"
```

---

### Task 3: Abschnitt „Schreibcache“ im Bericht

**Files:**
- Modify: `src/report-template.html` (Abschnitt nach `#xsize`; Zeichnen bei `renderTiles` und bei den Diagrammen)
- Test: `tests/report-browser.js`, `tests/Report.Tests.ps1` (Vorlage enthält den Abschnitt)

**Interfaces:**
- Consumes: `D.cache`, `D.host.cacheFile`, `D.host.cacheFree` aus Task 2.
- Produces: `<section id="xcache" hidden>` mit `<h3>Schreibcache (MCS)</h3>`, `<div id="cacheTiles">` und einer Karte mit `<div id="chCache">` – **außerhalb** von `#charts` und `#tiles`. `cacheTile(c)` liefert die Kachel (`data-info="cache"`): Hauptwert „`<freeEndGB>` GB frei (`<freePctEnd>` %)“, darunter „Überlaufdatei `<fileEndGB>` GB von `<totalGB>` GB Laufwerk“; bei `overflowGrew` der Hinweis „Überlaufdatei seit Beginn der Messung um `<grewGB>` GB gewachsen: Der Cache im Arbeitsspeicher reichte nicht.“ Kurve über die vorhandene Funktion `chart("chCache", { series: [{ name: "frei", values: H_.cacheFree }, { name: "Überlaufdatei", values: H_.cacheFile, dashed: true }], unit: "GB", decimals: 1 })`. `#xcache.hidden = !D.cache || !D.cache.measured`. Erklärtext der Kachel (wie bei `coremax`): was der Schreibcache ist, dass ein volles Cache-Laufwerk die Sitzungen unbenutzbar macht, und dass die Größe der Datei bis zum Neustart nicht sinkt.

- [ ] **Step 1: Die fehlschlagenden Tests schreiben** – in `tests/report-browser.js` eine Prüfung `checkCache`:

```javascript
// Bericht der Simulation: Abschnitt sichtbar, eine Kachel, eine Kurve mit zwei Reihen
assert(await page.locator('#xcache').isVisible());
assert.strictEqual(await page.locator('#cacheTiles [data-info="cache"]').count(), 1);
assert.match(await page.locator('#cacheTiles').innerText(), /GB frei \(\d+([.,]\d)? %\)/);
assert.match(await page.locator('#cacheTiles').innerText(), /um \d+([.,]\d)? GB gewachsen/);
assert.strictEqual(await page.locator('#chCache svg').count(), 1);
// die 14 Diagramme und die Soll-Ist-Kacheln bleiben, wie sie sind
assert.strictEqual(await page.locator('#charts .card:visible').count(), 14);
// Bericht der alten Aufzeichnung (report-old.html): kein Abschnitt, kein „nicht gemessen“ dazu
assert(await oldPage.locator('#xcache').isHidden());                                   // Review Focus 1, 2
assert.doesNotMatch(await oldPage.locator('body').innerText(), /Schreibcache/);
```

Dazu: der erste Bildschirm bei 1400×900 bleibt, wie die bestehende Prüfung ihn verlangt (der Abschnitt steht unter den Diagrammen).

- [ ] **Step 2: Test ausführen und Fehlschlag sehen**

Run: `pwsh -NoProfile -File tests/New-TestReports.ps1` (Berichte bauen), dann `node tests/report-browser.js` wie in `tests/Browser.Tests.ps1` aufgerufen
Expected: FAIL in `checkCache` – `#xcache` fehlt

- [ ] **Step 3: Umsetzen** (Abschnitt, `cacheTile`, Kurve, Sichtbarkeit, Erklärtext; helle und dunkle Darstellung über die vorhandenen Farbvariablen)

- [ ] **Step 4: Tests ausführen**

Run: `tests/Browser.Tests.ps1`, `tests/Report.Tests.ps1`
Expected: `Failed: 0` (bekannt: `checkAddress` scheitert in dieser Umgebung um 1 px, unabhängig von diesem Plan)

- [ ] **Step 5: Commit**

```bash
git add src/report-template.html tests
git commit -m "Show the MCS write cache as its own section of the report"
```

---

### Task 4: Anleitung, README, Demo, Übergabe

**Files:**
- Modify: `src/guidance.de.json` (Schritt `disk.mcs-io-cache`, Feld `where`), `docs/guidance/quellen.md` (nur falls der Anfang des Texts sich ändert – er ändert sich nicht), `README.md`, `docs/superpowers/uebergabe.md`, `docs/superpowers/specs/2026-11-26-schreibcache-design.md`, `pages/index.html`, `pages/groesse.html`
- Test: `tests/GuidanceCatalogue.Tests.ps1`, danach die ganze Suite

- [ ] **Step 1: Wortlaut der Anleitung** – in `disk.mcs-io-cache` wird aus „Leistungsüberwachung: Indikatoren „Citrix MCS““ der Text „Expertenansicht: Abschnitt „Schreibcache (MCS)“, wenn die Aufzeichnung ihn gemessen hat; Leistungsüberwachung: Indikatoren „Citrix MCS“, wo der Server sie hat“. `text` und `sign` bleiben.

- [ ] **Step 2: README** – „Datenformat“: acht Spalten am Ende, die fehlen dürfen, mit den drei neuen; „Datenquellen“: Zeile `mcs.cache` (Datei `mcsdif.vhdx` im Stammverzeichnis eines fest eingebauten Laufwerks, Größe aus dem Verzeichniseintrag, freier Platz des Laufwerks; ohne die Datei nicht verfügbar); „Expertenansicht“: der Abschnitt und sein Hinweis; „Offene Punkte“: Warnung und Vorfall folgen in Stufe 2b; der Cache im Arbeitsspeicher wird nicht gemessen (kein Indikator auf dem geprüften Server); die Größe der Datei kann dem Verzeichniseintrag nachlaufen.

- [ ] **Step 3: Entwurf und Übergabe** – im Entwurf steht, dass Stufe 2 in 2a (zeigen) und 2b (melden) geteilt ist und warum (`thresholds.json`); die Übergabe nennt Stand und nächsten Schritt (Plan 2b).

- [ ] **Step 4: Demo-Seiten neu erzeugen** – wie beim letzten Mal aus einem Pfad ohne lokale Namen (`/srv/WorkerPerf`), Drehbuch und Aufruf wie in der Übergabe beschrieben; `pages/index.html` zeigt den Abschnitt.

- [ ] **Step 5: Tests** – `tests/GuidanceCatalogue.Tests.ps1`, dann die ganze Suite einmal

Run: `pwsh -NoProfile -File tests/Invoke-Tests.ps1` (Hintergrund, Zeitlimit 90 Minuten)
Expected: `Failed: 0`

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "Describe the MCS write cache section and refresh the demo pages"
```

## Abgleich mit dem Entwurf

| Entwurf, Stufe 2 | Wo |
|---|---|
| Messung je Takt: Überlaufdatei, freier Platz, Größe | Task 1 |
| Cache im Arbeitsspeicher | entfällt (Ergebnis des Probelaufs) |
| optionale Spalten, alte Aufzeichnungen lesbar | Task 1, 2 |
| Kachel und Kurve, ohne Messwert nichts | Task 3 |
| Hinweis „übergelaufen“ ohne Vorfall | Task 2, 3 |
| Simulation für Tests und Demo | Task 1, 4 |
| Warnung, kritischer Vorfall, Schwelle | Stufe 2b |
| neue Situation im Katalog | Stufe 2b |
