# Vergleich mehrerer Aufzeichnungen – Umsetzungsplan

> **Für die Ausführung:** selbst in dieser Sitzung (superpowers:executing-plans), eine Durchsicht am Ende. Schritte als `- [ ]`.

**Ziel:** `New-WorkerPerfReport.ps1 -Path <Ordner>` wertet eine Aufzeichnung wie bisher aus und vergleicht mehrere.

**Aufbau:** Das Skript ruft sich je Aufzeichnung und Abschnitt selbst auf (verdeckter Parameter `-GroupSink`) und übernimmt die
fertigen Vorfälle, statt sie neu zu berechnen. Damit gleichen sie dem Einzelbericht. `WorkerPerf.Group.ps1` findet die
Aufzeichnungen, bestimmt den Zeitraum und bildet die Zusammenhänge; `group-template.html` zeigt sie.

**Technik:** Windows PowerShell 5.1, eine HTML-Seite ohne Netz, Pester 5, Playwright.

**Entwurf:** `docs/superpowers/specs/2026-12-25-gemeinsamer-bericht-design.md`

## Feste Vorgaben

- `src/*.ps1`: reines ASCII, erste Zeile `#Requires -Version 5.1`, keine Sprachmittel von PowerShell 7. Deutsche Texte der Seite
  stehen in `texts.de.json` (Schlüssel `group.*`) oder in der Vorlage.
- „Server“ für die gemessene Maschine; keine echten Namen; nichts wird geladen.
- Bericht einer Aufzeichnung, Größenbericht und Collector bleiben gleich.
- Schwellen aus `thresholds.json`, Block `group`: `togetherSeconds` 30, `gapSeconds` 60, `shortMinutes` 10,
  `clockMinutes` 2, `dayMinutes` 5, `distancePct` 10.

## Worauf die Durchsicht achtet

1. Server in verschiedenen Zeitzonen: gemeinsamer Zeitraum in UTC, Anzeige in einer Ortszeit.
2. Zwei Kopien derselben Aufzeichnung im Ordner: keine Zusammenhänge mit sich selbst.
3. Ein Server hat eine Freigabe nicht benutzt oder nicht gemessen: nie „nicht betroffen“.
4. Ein langer Vorfall und viele kurze: keine Kette über Stunden.
5. Maskiert: kein Name aus Ordnern, Befehlen, ausgelassenen Aufzeichnungen.

## Aufgabe 1: Aufzeichnungen finden, Zeitraum bestimmen

**Dateien:** neu `src/WorkerPerf.Group.ps1`, `tests/Group.Tests.ps1`; `src/thresholds.json`.

**Ergibt:**
- `Find-WorkerPerfGroupRuns -Path` → je Aufzeichnung `@{ Path; Server; StartMs; OffsetMinutes; Reason }`; `Reason` leer oder
  `quick`, `meta`, `ticks`; nach Beginn sortiert.
- `Read-WorkerPerfGroupSettings -Path` → `@{ TogetherMs; GapMs; ShortMs; ClockMs; DayMs; DistancePct }`; falscher Wert bricht ab.
- `Get-WorkerPerfGroupSpans -Path -GapMs` → `@{ FromMs; ToMs; OffsetMinutes }[]` aus `ticks.csv`.
- `Get-WorkerPerfGroupPeriod -Runs -Settings -From -To` → `@{ Segments; Pieces; Servers }`; Stück = Aufzeichnung × Abschnitt.

- [ ] Tests: Ordner selbst, eine Ebene, zwei Ebenen, umbenannt, Schnelllauf, beschädigt; versetzt, enthalten, zwei Abschnitte,
      ohne Überschneidung, zwei Zeitzonen, Lücke, Überlappung eines Servers, Kopie, `-From`/`-To`.
- [ ] Umsetzen, Tests grün, Commit.

## Aufgabe 2: Auswerten über den vorhandenen Bericht

**Dateien:** `src/New-WorkerPerfReport.ps1` (`-GroupSink`, Verzweigung am Anfang), `src/WorkerPerf.Group.ps1`.

**Ergibt:** `ConvertTo-WorkerPerfGroupPiece -Sink -Piece` → `@{ Incidents; Rows; Targets; Measured }`; Vorfall mit
`Features = @{ Key; Kind; Class; Label; Value }[]`, `Class` = `target`, `pattern`, `program`.

- [ ] Tests: gleiche Vorfälle wie im Einzelbericht mit demselben Zeitraum; jedes Merkmal; ein Ordner mit einer
      Aufzeichnung ergibt denselben Bericht; `-FocusUser` und die anderen beiden mit mehreren Aufzeichnungen brechen ab.
- [ ] Umsetzen, Tests grün, Commit.

## Aufgabe 3: Zusammenhänge

**Ergibt:** `Get-WorkerPerfGroupRelations -Incidents -Servers -Settings` → `@{ Kind; Label; Certainty; Features; Occurrences;
Rhythm; Others; Also }[]`; `Kind` = `together`, `again`, `lasting`.

- [ ] Tests: A mit Ziel, Muster, Programm, nur zeitgleich; keine Kette; Dauerzustand; B auf einem und auf mehreren Servern; A geht
      in B auf, wenn Merkmal und Beteiligte enthalten sind; vier Rhythmen und kein Rhythmus; Sicherheit; „nicht gemessen“; Reihenfolge.
- [ ] Umsetzen, Tests grün, Commit.

## Aufgabe 4: Berichtsdaten, Texte, Maskierung

- [ ] `New-WorkerPerfGroupData` (Lagebild, Zusammenhänge, einzelne Vorfälle, Vergleich, Aufzeichnungen, Hinweise, Kopiertext).
- [ ] Tests: Warnung unter 10 Minuten, Zeitdienst beendet, maskiert ohne jeden Namen, Zuordnungsdatei, Abbruch ohne Schnittmenge.
- [ ] Commit.

## Aufgabe 5: Seite

- [ ] `src/group-template.html`, Ausnahme in `.gitignore`; Prüfungen `checkGroup*` in `tests/report-browser.js`
      (hell, dunkel, Telefon, Druck, Auswahl mit Maus und Tastatur, Kopieren, lange Namen).
- [ ] Commit.

## Aufgabe 6: Unterlagen, Demo, Durchsicht

- [ ] README, `uebergabe.md`, `pages/gemeinsam.html`; eine unabhängige Durchsicht, eine Korrekturrunde; volle Suite.
