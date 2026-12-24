# Eine Ansicht und sparsamerer Collector – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Der Bericht zeigt alles in einer Ansicht mit dem wichtigsten Vorfall zuerst, und Collector und Auswertung arbeiten sparsamer.

**Architecture:** `src/report-template.html` bekommt Liste und Vorfall nebeneinander und die Messwerte als aufklappbaren Teil; die Auswertung liefert Gruppen und „Schon geprüft“. Der Collector liest Prozesse über eine kompilierte Windows-Abfrage mit Rückfall auf WMI und regelt seine Schnappschüsse nach der eigenen Last.

**Tech Stack:** Windows PowerShell 5.1 (Tests: PowerShell 7, Pester 5), eine HTML-Datei ohne Abhängigkeiten, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-24-eine-ansicht-design.md`

## Global Constraints

- `src/*.ps1` reines ASCII, lauffähig unter Windows PowerShell 5.1; C# in `Add-Type` höchstens C# 5.
- Aufzeichnungsformat 3: keine Spalte ändert Namen, Platz oder Bedeutung.
- Die gemessene Maschine heißt „Server“; „Host“ nur als „VMware-Host“ oder „Virtualisierungshost“.
- Keine echten Namen im Repository. Kein Pull Request, nichts auf `main`.
- Tests gezielt und parallel; die komplette Suite einmal am Ende; ein Reviewer am Ende.

## Review Focus

- Bericht ohne Vorfall: rechts steht „keine Vorfälle“ und was gemessen wurde, keine leere Fläche (Task 2).
- Schnelllauf (`-HealthOnly`): Liste nur mit Zustand und Rückblick, der auffälligste Bereich ist offen (Task 2).
- Suche nach einem Benutzer ohne Vorfall: die Seite sagt es und führt zu seiner Sitzung (Task 3).
- PID-Wiederverwendung: ein neuer Prozess mit alter PID bekommt nicht Pfad und Namen des alten (Task 5).
- Direkte Abfrage nicht verfügbar oder fehlerhaft: der Collector liest über WMI weiter und vermerkt es (Task 5).

### Task 1: Berichtsdaten – Gruppen und „Schon geprüft“

**Files:** Modify `src/WorkerPerf.Guidance.ps1`, `src/New-WorkerPerfReport.ps1`, `src/guidance.de.json`; Test `tests/Guidance.Tests.ps1`, `tests/GuidanceCatalogue.Tests.ps1`

**Interfaces (Produces):** `groups` im Bericht: `[{ label, situation, ids[] }]` über alle Vorfälle in Rangfolge (ersetzt `cards` und `more`). Katalogfeld `health` (Kennung einer Prüfung) an Schritten und Abhilfen. `guide.known`: `[{ check, title, finding }]`.

- [ ] Test: ein Schritt mit `health: "operation.powerPlan"` fehlt in `checks`, wenn die Prüfung `ok` ist, und `known` nennt Titel und Befund; bei `check`, `unknown` oder ohne Zustandsbild bleibt der Schritt.
- [ ] Test: jede Kennung in `health` gibt es in `health.de.json`; eine leere Kennung bricht den Lader mit Eintrag und Feld ab.
- [ ] Umsetzen; Kopiertexte entstehen aus den gefilterten Listen. Betroffene Pester-Dateien grün. Commit.

### Task 2: Seite – Liste, Vorfall, Messwerte in einer Ansicht

**Files:** Modify `src/report-template.html`; Test `tests/report-browser.js`

**Interfaces (Produces):** `WP.openIncident(id)`, `WP.closeIncident()`, `WP.openArea(id, checkId)`, `WP.closeArea()`, `WP.openValues()`, `WP.closeValues()`; `WP.incident`, `WP.area`, `WP.values`. Adresse `#i=<Vorfall>&a=<Bereich>&m=1&t0=&t1=`; `v=expert` gilt als `m=1`. Elemente: `#band`, `#timeline`, `#nav` (`#navInc`, `#healthRow`, `#beforeG`), `#pane` (`#incident`, `#area`, `#paneNone`), `#expert` (Messwerte), `#measured`.

- [ ] Test `checkOneView`: 1440 x 900: Titel und erster Schritt des wichtigsten Vorfalls ohne Rollen sichtbar; Messwerte zu; kein `#viewSwitch`; 390 x 844: die erste Zeile der Liste ist auf dem ersten Bildschirm, ein Tipp zeigt den Vorfall, „Zurück“ die Liste an derselben Stelle.
- [ ] Umsetzen. Die vorhandenen Prüfungen auf die neue Struktur umstellen; eine Prüfung entfällt nur, wenn ihr Gegenstand entfällt.
- [ ] Hell und dunkel, breit und schmal, Druck, maskiert, Schnelllauf grün. Commit.

### Task 3: Seite – Suche

**Files:** wie Task 2

- [ ] Test `checkFind`: Benutzername, Anwendungsname, `22:00`; ohne Treffer ein Satz und bei bekanntem Benutzer der Weg zur Sitzung; leeren stellt die Liste wieder her.
- [ ] Umsetzen: Feld `#find` im Kopf; Uhrzeit trifft Vorfälle bis 15 Minuten davor oder danach. Commit.

### Task 4: Zähler in kompiliertem Code

**Files:** Modify `src/WorkerPerf.Sources.Windows.ps1`; Test `tests/WindowsSource.Tests.ps1`

- [ ] Test: für dieselben Lesungen liefern der kompilierte und der bisherige Weg dieselben Werte (alle drei Arten: berechnet, `ZeroUnchanged`, `MsPercent`; neue und verschwundene Instanz).
- [ ] Umsetzen mit Rückfall; Laufzeit vorher und nachher messen. Commit.

### Task 5: Prozesse direkt über Windows, Stammdaten zwischengespeichert

**Files:** wie Task 4, dazu `tests/WindowsStandIns.ps1`

**Interfaces (Produces):** `WorkerPerf.ProcessList.Parse(byte[] buffer, int pointerSize)` und `.Read()`; Objekte mit denselben Eigenschaften wie `$script:WorkerPerfWinProcessProperties`. `meta.json`: `ProcessSource` = `native` oder `wmi`.

- [ ] Test: ein nachgebauter Puffer ergibt PID, Name, Sitzung, Zeiten, Speicher, I/O; ein abgeschnittener Puffer bricht mit Meldung ab statt falscher Werte; gleiche PID mit anderer Startzeit wird neu aufgelöst; ein Fehler schaltet einmalig auf WMI um.
- [ ] Umsetzen. Mit `-IncludeCommandLine` kommen nur neue Prozesse über WMI. Commit.

### Task 6: Lastgrenze

**Files:** Modify `src/WorkerPerf.Capture.ps1`, `src/Start-WorkerPerfCapture.ps1`, `src/New-WorkerPerfReport.ps1`; Test `tests/Capture.Tests.ps1`, `tests/Collector.Tests.ps1`, `tests/Report.Tests.ps1`

**Interfaces (Produces):** `New-WorkerPerfLoadGuard -LimitPct -Cores`, `Update-WorkerPerfLoadGuard -State -Now -CpuSeconds` → Faktor 1, 2 oder 4. Parameter `-MaxCpuPct` (0–100, Standard 2, 0 = aus). `meta.json`: `LoadGuard` = `{ LimitPct, Changes: [{ Time, Factor, CpuPct }], ThrottledSeconds }`.

- [ ] Test der Regel aus dem Entwurf mit festen Zeiten; der Bericht nennt die Drosselung unter „Messqualität“. Umsetzen. Commit.

### Task 7: Auswertung beschleunigen

**Files:** Modify nach Messung (`src/WorkerPerf.Load.ps1`, `src/WorkerPerf.Mask.ps1`, `src/WorkerPerf.Health.ps1`); Test: vorhandene

- [ ] Vorher und nachher messen (1 h und 8 h, parallel); die Berichtsdaten vor und nach der Änderung sind bis auf Zeitstempel gleich. Commit.

### Task 8: Abschluss

- [ ] README, Demo-Seiten (`pages/`), Übergabe; komplette Suite in parallelen Teilen; ein Reviewer; Korrekturrunde; Push auf den Branch der Sitzung.
