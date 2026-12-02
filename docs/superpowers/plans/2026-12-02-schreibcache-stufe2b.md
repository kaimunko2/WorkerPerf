# Schreibcache von MCS, Stufe 2b: melden – Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (Ausführung „Native“, ohne Umsetzer-Unteragent). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Der Bericht meldet ein Cache-Laufwerk, das vollläuft (Vorausschau) oder fast voll ist (feste Grenze), als eigenen Vorfall mit Anleitung – nur wenn die Aufzeichnung den Schreibcache gemessen hat.

**Architecture:** Eine reine Funktion bildet aus den drei Cache-Spalten der Takte Vorfälle vom Typ `ereignis` mit der neuen Art `cache`. Sie laufen den vorhandenen Weg der Ereignis-Vorfälle durch Berichtsdaten, Anleitung, Lagebild und Seite; an den Stellen, die Ereignisprotokolle voraussetzen (Satz, Muster, Ereignistabelle, Wort „Vorfall aus Ereignissen“, Minuten des Lagebilds), bekommt die Art einen eigenen Zweig. Die Zahlen der Regel stehen in einem Block `cache` von `thresholds.json`, der wie der Block `events` gelesen wird und keine Soll-Ist-Zeile erzeugt.

**Tech Stack:** Windows PowerShell 5.1, HTML/JavaScript der Berichtsvorlage. Tests: PowerShell 7 mit Pester 5, Node mit Playwright.

**Spec:** `docs/superpowers/specs/2026-11-26-schreibcache-design.md`, Abschnitt „Stufe 2b: melden – Kurzentwurf (02.12.2026)“ (bindend; die fünf Empfehlungen sind vom Benutzer bestätigt).

**Nicht in diesem Plan:** die gesammelten Kleinigkeiten aus Stufe 2a; der Schnelllauf; der Bericht zur Größe des Servers; ein Messwert für den Cache im Arbeitsspeicher.

## Global Constraints

- **Regel je Takt** (nur Takte, deren `CacheFreeMB` und `CacheTotalMB` Zahlen sind):
  - *kritisch:* `CacheTotalMB > 0` und frei < `critFreePct` % der Größe, oder frei < `critFreeGB` × 1024 MB;
  - *Warnung:* Vergleichswert ist der älteste Takt mit Messwert, der höchstens `forecastWindowMinutes` zurückliegt. Liegt er mindestens `forecastMinMinutes` zurück und ist der freie Platz seither gesunken, gilt die Warnung, wenn frei ÷ (Abnahme je Minute) < `forecastFullMinutes`.
- **Vorgaben:** `forecastWindowMinutes` 30, `forecastMinMinutes` 10, `forecastFullMinutes` 60, `critFreePct` 10, `critFreeGB` 2, `groupMinutes` 30. Block `cache` in `src/thresholds.json`; fehlt der Block oder ein Feld, gilt die Vorgabe; ein Wert ≤ 0 oder keine Zahl bricht mit dem Feldnamen ab. **Kein Eintrag in `thresholds`**, `sollIst` bleibt bei 12 Zeilen.
- **Vorfall:** Takte mit Warnung oder kritisch bilden einen Vorfall; eine Lücke über `groupMinutes` beginnt einen neuen. Beginn = erster, Ende = letzter solcher Takt. Schwere 2, wenn ein Takt kritisch war, sonst 1. Typ `ereignis`, Art `cache`, Gruppe `storage`, Schlüssel leer, keine Sitzungen, keine Benutzer, keine Muster, `inSession`, `sessionUnknown`, `noUserSession` falsch.
- **Ohne Messwert** (kein MCS I/O, Aufzeichnung von vor Stufe 2a, Quelle `mcs.cache` nicht verfügbar): kein Vorfall, kein Hinweis, Berichtsdaten wie heute. Der Schnelllauf und `New-WorkerPerfSizingReport.ps1` bleiben unberührt.
- **Nummern:** die Cache-Vorfälle stehen hinter den Vorfällen aus Ereignissen und vor denen des Rückblicks; die Nummern laufen fort.
- **Wörter:** Art `cache`: „Cache-Laufwerk läuft voll“ (Schwere 1), „Cache-Laufwerk fast voll“ (Schwere 2); Kurzwort der Zeitachse „Schreibcache“; statt „Vorfall aus Ereignissen“ heißt es „Warnung aus Messwerten“. In Texten der Anleitung steht „Schreibcache“ nur als „Schreibcache (MCS)“.
- **Lagebild:** eigener Teil `partCache` „Cache-Laufwerk läuft voll ({cache})“; Cache-Vorfälle zählen nicht in `events`. Schwere 2 macht rot, sonst gelb. Ihr Zeitraum zählt nicht zu den Minuten mit spürbarer Störung.
- **Sicht des Benutzers:** „Betrifft alle Sitzungen des Servers, sobald das Laufwerk voll ist.“
- **Katalog:** jeder Schritt mit Quelle hat eine Kennung `cache.<name>` und eine Zeile in `docs/guidance/quellen.md`; eine Herstelleraussage wird an der Herstellerseite nachgelesen, sonst steht der Schritt ohne Quelle da (eigene Annahme). Vor dem Commit einer Katalogänderung läuft `tests/GuidanceCatalogue.Tests.ps1`.
- **Simulation:** Szene `cache` nur im Drehbuch „Stunde“, Fenster 2400–3600 s: die Überlaufdatei wächst dort um 1800 MB je Minute statt 40. `Detail` jeder simulierten Quelle beginnt weiter mit „Simulation“. „Ursachen“ und „Tag“ bleiben ohne Meldung.
- **Geänderte Aussagen in Tests** tragen den Kommentar `# Aussage geaendert (Schreibcache 2b)`.
- **Wortregel:** die gemessene Maschine heißt „Server“. **Keine echten Namen.** **Windows PowerShell 5.1**, `src/*.ps1` reines ASCII (deutsche Wörter stehen in `texts.de.json`, im Katalog und in der Vorlage).
- **Tests gezielt** je Task; die ganze Suite einmal am Ende (rund 45 Minuten, im Hintergrund, Zeitlimit 90 Minuten). Browser: je Schema `--only PER_SCHEME`, die einmaligen Prüfungen ohne `checkAddress`.
- **Commits:** englisch, im Imperativ, ein Commit je Task, mit den Attributionszeilen der Sitzung.

## Review Focus

1. **Server ohne MCS I/O und alte Aufzeichnungen:** Berichtsdaten, Lagebild und Seite wie vor diesem Plan; kein Feld, das „nicht gemessen“ sagt. → Task 1, 3
2. **Vorausschau an den Rändern:** unter 10 Minuten Messung, freier Platz gleich oder gestiegen, Lücken (NaN) im Fenster, Laufwerk der Größe 0 (keine Division durch 0, kritisch dann nur über GB). → Task 1
3. **Ein Vorfall, nicht viele:** schwankende Vorausschau; Warnung, die in kritisch übergeht; Lücke über 30 Minuten. → Task 1
4. **Fremde Zweige:** der Vorfall der Art `cache` darf nirgends durch Code laufen, der Ereignisprotokolle voraussetzt (Muster, Module, Sitzungszuordnung, „Ohne Benutzersitzung“, Ereignistabelle, Kopiertext, Gruppierung nach Schlüssel). → Task 3, 4, 5
5. **Lagebild:** nur Warnung → gelb; kritisch → rot; Minuten unverändert; Teil „Absturz oder Fehler“ zählt den Vorfall nicht. → Task 4
6. **Maskierter Bericht:** neue Textfelder sind im Bestand eingeordnet; der Vorfall bleibt lesbar. → Task 3, 5
7. **Eigene Schwellendatei ohne Block `cache`** funktioniert mit den Vorgaben. → Task 1

## File Structure

| Datei | Verantwortung |
|---|---|
| `src/thresholds.json` | Block `cache` mit den sechs Zahlen |
| `src/WorkerPerf.EventConfig.ps1` | `Read-WorkerPerfCacheSettings` |
| `src/WorkerPerf.Events.ps1` | `New-WorkerPerfCacheIncidents`, Satz der Art `cache`, Feld `event.cache` der Ausgabe |
| `src/WorkerPerf.Sources.Simulation.ps1` | Szene `cache` im Drehbuch „Stunde“, Soll-Zeile |
| `src/New-WorkerPerfReport.ps1` | Vorfälle bilden und anhängen |
| `src/texts.de.json` | Sätze und Wörter der Art |
| `src/WorkerPerf.Mask.ps1`, `tests/MaskCensus.json` | Einordnung der neuen Textfelder |
| `src/WorkerPerf.Guidance.ps1` | Situation `cache`, Bedingung `cache.critical`, Sicht des Benutzers, Lagebild, technischer Name |
| `src/guidance.de.json`, `docs/guidance/quellen.md` | Situation, Texte `userView.eventCache`, `lagebild.partCache`, Verweis in `disk.mcs-io-cache` |
| `src/report-template.html` | Wörter, Zeitachse, Details des Vorfalls |
| `tests/report-browser.js` | Prüfung `checkCacheIncident` |
| `README.md`, `docs/superpowers/uebergabe.md`, `pages/` | Beschreibung, Stand, Demo |

---

### Task 1: Regel und Einstellungen

**Files:**
- Modify: `src/thresholds.json`, `src/WorkerPerf.EventConfig.ps1`, `src/WorkerPerf.Events.ps1`
- Test: `tests/Events.Tests.ps1`

**Interfaces:**
- `Read-WorkerPerfCacheSettings([string]$Path)` → `@{ WindowMinutes; MinMinutes; FullMinutes; CritFreePct; CritFreeGB; GroupMinutes }`, gebaut wie `Read-WorkerPerfEventSettings` (Feldliste `$script:WorkerPerfCacheSettingFields`, Meldungen mit `Schwellwert 'cache'`).
- `New-WorkerPerfCacheIncidents -TimeMs <long[]> -FreeMB <double[]> -TotalMB <double[]> -Settings <hashtable> -FirstId <int> -OffsetMinutes <int>` → Vorfälle (einfache Pipeline-Ausgabe, Aufruf in `@(...)`). Jeder Vorfall hat alle Schlüssel eines Vorfalls aus `New-WorkerPerfEventIncidents` (leere Listen, `Count` = Zahl der Belege) und zusätzlich
  `Cache = @{ Stage = 'warn'|'crit'; WarnMs; CritMs; CritReason = 'pct'|'gb'|''; FreeEndMB; FreeMinMB; TotalMB; DropMB; DropMinutes; FullMs; Limits = <Settings> }`.
  - `WarnMs`/`CritMs`: erster Takt der Stufe im Vorfall oder `$null`. `DropMB`, `DropMinutes`, `FullMs` (Zeitpunkt „voll“ der Vorausschau) stammen vom ersten Warn-Takt; ohne Warnung `$null`.
  - `FreeEndMB`: freier Platz am letzten Takt des Vorfalls; `FreeMinMB`: kleinster im Vorfall.
  - `Events`: je erreichter Stufe ein Beleg `@{ TimeMs; OffsetMinutes; Kind = 'cache-warn'|'cache-crit'; Group = 'storage'; Source = 'WorkerPerf'; EventId = 0; Level = 3|2; Text = ''; SessionIndex = -1 }`, nach Zeit sortiert; bei gleicher Zeit Warnung zuerst.
- Art `cache` kommt **nicht** in `$script:WorkerPerfIncidentEventKinds` (kein Ereignis des Protokolls hat diese Art).

- [ ] **Step 1: Fehlschlagende Tests** in `tests/Events.Tests.ps1`, neuer `Describe 'Vorfall des Cache-Laufwerks'` mit einer Hilfsfunktion, die Takte im Abstand von 5 s aus einer Liste von Stützpunkten (Minute, frei MB) baut:
  - Einstellungen: Vorgaben ohne Block; eigener Wert; `critFreePct = 0` und `'abc'` brechen mit dem Feldnamen ab.
  - kein Messwert (alles NaN), freier Platz gleichbleibend, steigend → 0 Vorfälle.
  - 60 GB, 40 GB frei, −40 MB/min über 60 min → 0 Vorfälle (voll erst in über 16 Stunden).
  - −450 MB/min ab Beginn bei 20 GB frei: kein Vorfall vor Minute 10, Warnung ab Minute 10 (`WarnMs`), `DropMinutes` 10, `FullMs` = Warn-Takt + frei ÷ 450 min.
  - frei 5 GB von 60 GB gleichbleibend → ein Vorfall, `Stage = 'crit'`, `CritReason = 'pct'`, Schwere 2, `WarnMs` leer, ein Beleg.
  - Laufwerk 15 GB, frei 1,9 GB (12,7 %) → `CritReason = 'gb'`. Laufwerk 0 MB, frei 0 → kritisch über GB, kein Fehler.
  - Warnung geht in kritisch über → ein Vorfall, zwei Belege, Schwere 2.
  - Warnung Minute 12–15, dann 40 Minuten ruhig, wieder Warnung → zwei Vorfälle; mit 20 Minuten Pause → einer.
  - NaN-Takte mitten im Fenster ändern das Ergebnis nicht; `FirstId` nummeriert fortlaufend nach Beginn.
- [ ] **Step 2:** `pwsh -NoProfile -File tests/Invoke-Tests.ps1 -Path tests/Events.Tests.ps1` → die neuen Tests scheitern (Funktion fehlt).
- [ ] **Step 3: Umsetzen.** Block in `thresholds.json` nach `events`; Leser in `EventConfig.ps1`; Funktion in `Events.ps1` hinter `New-WorkerPerfEventIncidents`. Das Fenster läuft mit einem mitwandernden Index über die Takte (keine Schleife im Quadrat).
- [ ] **Step 4:** dieselbe Testdatei → `Failed: 0`. Dazu `tests/Common.Tests.ps1` (liest `thresholds.json`).
- [ ] **Step 5: Commit** `Add the rule and the settings for a scarce cache drive`

---

### Task 2: Szene der Simulation

**Files:**
- Modify: `src/WorkerPerf.Sources.Simulation.ps1` (`$script:WorkerPerfSimHourWindows`, `Get-WorkerPerfFastSample`, `Get-WorkerPerfExpected`, Kopfkommentar)
- Test: `tests/Simulation.Tests.ps1`, `tests/Collector.Tests.ps1`

**Interfaces:**
- Fenster `cache = @{ A = 2400.0; B = 3600.0 }` in „Stunde“. Wachstum der Überlaufdatei in MB bei `e` Sekunden: `40 × min(e, 2400)/60 + 1800 × max(0, e − 2400)/60` in „Stunde“, sonst wie bisher. Frei = 40960 − Wachstum.
- `Get-WorkerPerfExpected` („Stunde“) bekommt eine Zeile `Key = 'cache'; Type = 'ereignis'; Kind = 'cache'; Count = 2; Users = @(); Patterns = @()` mit Beginn bei 2815 s und Ende bei 3600 s (erster Takt mit Vorausschau unter 60 Minuten; der genaue Takt wird im Test aus der Regel von Task 1 berechnet und hier festgeschrieben).

- [ ] **Step 1: Fehlschlagende Tests:** Probe bei 2400 s wie bisher (frei 39360 MB); bei 3000 s frei 21360 MB; bei 3600 s frei 3360 MB, Datei 39648 MB; „Ursachen“ und „Tag“ bei 3600 s unverändert (frei 38560 MB); `New-WorkerPerfCacheIncidents` über die Takte der Stunde (5 s) gibt genau einen Vorfall, Schwere 2, Warnung in Minute 46–47, kritisch in Minute 58–59, und seine Zeiten stimmen mit der Soll-Zeile überein; über „Ursachen“ und „Tag“ keinen.
- [ ] **Step 2:** `tests/Simulation.Tests.ps1` → scheitert.
- [ ] **Step 3: Umsetzen.**
- [ ] **Step 4:** `tests/Simulation.Tests.ps1`, `tests/Collector.Tests.ps1`, `tests/Skip.Tests.ps1` → `Failed: 0`. Aussagen zu den Endwerten des Cache aus Stufe 2a und zur Zahl der Soll-Zeilen vom Typ `ereignis` anpassen und kennzeichnen.
- [ ] **Step 5: Commit** `Add a scene with a scarce cache drive to the simulated hour`

---

### Task 3: Bericht – Vorfall, Satz, Berichtsdaten, Maskierung

**Files:**
- Modify: `src/New-WorkerPerfReport.ps1`, `src/WorkerPerf.Events.ps1` (`Get-WorkerPerfEventIncidentTextParts`, `ConvertTo-WorkerPerfEventIncidentOut`), `src/texts.de.json`, `src/WorkerPerf.Mask.ps1`, `tests/MaskCensus.json`
- Test: `tests/Events.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Mask.Tests.ps1`, `tests/Collector.Tests.ps1`

**Interfaces:**
- Bericht (langer Weg): nach `Add-WorkerPerfEventPatterns`
  `$cacheIncidents = @(New-WorkerPerfCacheIncidents ... -FirstId ($incidents.Count + $eventIncidents.Count + 1))`, nur wenn `$model.Measured['mcs.cache']` gilt; der Rückblick zählt ab `... + $cacheIncidents.Count + 1`; `$incOut` nimmt sie nach den Ereignis-Vorfällen auf. Sie gehen nicht in `Add-WorkerPerfEventPatterns`, nicht in `Get-WorkerPerfPrintState` und nicht in die Verweise `eventIncidents` der Leistungsvorfälle.
- `event.cache` in den Berichtsdaten (bei jeder anderen Art `$null`):
  `[ordered]@{ stage; warnAt; critAt; critReason; freeEndGB; freeMinGB; totalGB; freePctEnd; dropGB; dropMin; fullAt; limits = [ordered]@{ windowMin; minMin; fullMin; critPct; critGB } }` – GB mit einer Nachkommastelle, Zeiten in ms, was fehlt ist `$null`.
- Texte: `event.cache.warn` „{0}: Das Cache-Laufwerk läuft voll.“, `event.cache.crit` „{0}: Das Cache-Laufwerk ist fast voll.“, `cache.free` „ Frei zuletzt {0} von {1} GB ({2} %).“ (ohne Größe: `cache.free.nosize` „ Frei zuletzt {0} GB.“), `cache.forecast` „ In den {0} Minuten vor {1} nahm der freie Platz um {2} GB ab; bei diesem Tempo wäre das Laufwerk um {3} voll gewesen.“, `cache.crit.pct` „ Seit {0} unter der Grenze von {1} %.“, `cache.crit.gb` „ Seit {0} unter der Grenze von {1} GB.“, `kind.cache` „Cache-Laufwerk läuft voll“, `kind.cache.crit` „Cache-Laufwerk fast voll“, `type.ereignis.cache` „Warnung aus Messwerten“. Kopf des Satzes = Zeitraum wie bei jedem Ereignis-Vorfall (`Split-WorkerPerfSpanTemplate`).
- `Get-WorkerPerfEventIncidentTextParts` kehrt für die Art `cache` nach diesem Satz zurück: kein Wort zu Sitzungen, Modulen, Mustern, kein „Kein Muster erkannt“.
- Maskierung: `event.cache.stage` und `event.cache.critReason` sind Schlüsselwörter (`$script:WorkerPerfMaskKeywordFields`, Bestand `keyword`).

- [ ] **Step 1: Fehlschlagende Tests:**
  - `Events.Tests.ps1`: Satz eines Warn-Vorfalls, eines kritischen (Prozent, GB), eines mit beiden Stufen, eines Laufwerks ohne Größe; Wortlaut vollständig verglichen.
  - `Report.Tests.ps1` am Bericht der Simulation: 8 Leistungsvorfälle, 5 Vorfälle vom Typ `ereignis`, der letzte hat `event.kind = 'cache'`, Schwere 2, `event.cache.stage = 'crit'`, `freeEndGB = 3.3`, `totalGB = 60`, zwei Belege, `guide` vorhanden oder Situation `fallback` (die Situation kommt in Task 4); der erste Vorfall des Rückblicks hat die nächste Nummer; `sollIst` 12 Zeilen; Bericht einer Aufzeichnung ohne Cache-Spalten (`New-OldCaptureCopy`) hat keinen solchen Vorfall und `event.cache` ist bei allen `$null`.
  - `Mask.Tests.ps1`: der Bestand kennt die neuen Felder.
- [ ] **Step 2:** die drei Dateien → scheitern.
- [ ] **Step 3: Umsetzen.**
- [ ] **Step 4:** `tests/Events.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Mask.Tests.ps1`, `tests/Collector.Tests.ps1`, `tests/Compat.Tests.ps1` → `Failed: 0`. Feste Zahlen anpassen und kennzeichnen (Zahl der Vorfälle vom Typ `ereignis` 4 → 5, Gesamtzahl 12 → 13).
- [ ] **Step 5: Commit** `Report a scarce cache drive as an incident`

---

### Task 4: Anleitung und Lagebild

**Files:**
- Modify: `src/WorkerPerf.Guidance.ps1`, `src/guidance.de.json`, `docs/guidance/quellen.md`
- Test: `tests/Guidance.Tests.ps1`, `tests/GuidanceCatalogue.Tests.ps1`, `tests/Health.Tests.ps1`

**Interfaces:**
- `$script:WorkerPerfSituations`: `cache` vor `fallback`; `$script:WorkerPerfGuidanceEventKinds`: `cache`.
- `Get-WorkerPerfGuidanceFacts`: für die Art `cache` keine Bedingungen `pattern.*`, `affected.*`, `role.*`, `app.*`; neue Bedingung `cache.critical` bei Schwere 2 (in die Liste der bekannten Bedingungen der Katalogprüfung eintragen). Werte: `from`, `to`, `date`, `duration`, `server`, dazu `free` (frei zuletzt, GB) und `total`.
- `Get-WorkerPerfGuidanceUserView`: Art `cache` → Schlüssel `eventCache` (in `userView` der Katalogprüfung eintragen).
- `Get-WorkerPerfGuidanceTech`: Art `cache` → `type.ereignis.cache` + Trenner + `kind.cache` bzw. `kind.cache.crit`.
- Lagebild: Zähler `cache`; `$events` zählt die Art nicht; rot bei Schwere 2; kein Eintrag in `$spans`; Teil `@{ Key = 'partCache'; Value = 'cache'; Place = ''; States = @('red', 'yellow') }` nach `partEvents`; Wert `cache` für die Texte.
- Kopiertext und Betroffene (`Get-WorkerPerfGuidanceConcerned` und Umgebung): die Art `cache` nennt keine Sitzungen und keinen Satz „nicht bestimmbar“.
- Katalog `src/guidance.de.json`:
  - `userView.eventCache`, `lagebild.partCache` (Wortlaut siehe Global Constraints);
  - Situation `cache`: `title` „Das Cache-Laufwerk des Schreibcache (MCS) läuft voll“, `short` „Schreibcache“, `meaning` (nicht persistenter Server mit MCS I/O; Schreibvorgänge landen in der Überlaufdatei `mcsdif.vhdx`; sie wird bis zum Neustart nicht kleiner; die Meldung kommt aus den Messwerten des Berichts), `impact` (ist das Laufwerk voll, kann der Server nicht mehr schreiben: Sitzungen hängen, Anmeldungen scheitern, der Server reagiert nicht mehr);
  - `checks`: Verlauf im Abschnitt „Schreibcache (MCS)“ ansehen; was außer der Überlaufdatei auf dem Laufwerk liegt (Auslagerungsdatei, Ereignisprotokolle); wer zur Zeit des Anstiegs viel geschrieben hat (Expertenansicht, Datenträger schreiben je Prozess); Betriebszeit seit dem letzten Neustart; Größe von Cache im Arbeitsspeicher und Cache-Laufwerk im Maschinenkatalog; bei `cache.critical` zuerst: Zeit bis „voll“ einschätzen;
  - `remedies`: Server in den Wartungsmodus setzen, Benutzer abmelden lassen und neu starten (der Schreibcache wird beim Neustart geleert); Neustartplan der Bereitstellungsgruppe prüfen; Cache-Laufwerk oder Cache im Arbeitsspeicher im Maschinenkatalog größer wählen; den Verursacher großer Schreibmengen abstellen oder umleiten (Profil- und Ordnerumleitung, temporäre Dateien);
  - `contacts`: wie in der Situation `disk` für Citrix-Themen (Citrix-Administration; Virtualisierung für den Datenspeicher dahinter);
  - Schritt `disk.mcs-io-cache`: `where` nennt zusätzlich die Meldung „Cache-Laufwerk läuft voll“ des Berichts. Gleiches für `memory.mcs-io-cache`, wenn sein `where` den Abschnitt nennt.
- `docs/guidance/quellen.md`: je Schritt mit Quelle eine Kennung in der Zeile der Quelle (Citrix „Create machine catalogs“ für MCS I/O; weitere nur, wenn nachgelesen).

- [ ] **Step 1: Fehlschlagende Tests:**
  - `Guidance.Tests.ps1`: Situation `cache`; Fakten ohne `pattern.none` und ohne `affected.*`, mit `cache.critical` nur bei Schwere 2; Sicht des Benutzers; technischer Name beider Stufen; Lagebild nur mit Warnung → gelb, Satz nennt „Cache-Laufwerk läuft voll (1)“, Minuten 0; mit kritischem Vorfall → rot; neben einem Absturz zählt `events` 1 und `cache` 1; Reihung: hinter einem Ereignis-Vorfall mit Sitzungen; Kopiertext ohne Zeile zu Sitzungen. Simulation: 17 Vorfälle und Fakten statt 16, 13 der Messung statt 12.
  - `GuidanceCatalogue.Tests.ps1`: 17 Situationen statt 16; die neuen Schritte erfüllen die Wortregeln.
- [ ] **Step 2:** `tests/Guidance.Tests.ps1` → scheitert.
- [ ] **Step 3: Umsetzen** (Code, dann Katalog, dann Nachweis).
- [ ] **Step 4:** `tests/Guidance.Tests.ps1`, `tests/GuidanceCatalogue.Tests.ps1` (rund 8 Minuten), `tests/Health.Tests.ps1`, `tests/Report.Tests.ps1` → `Failed: 0`.
- [ ] **Step 5: Commit** `Add guidance and a part of the Lagebild for a scarce cache drive`

---

### Task 5: Seite

**Files:**
- Modify: `src/report-template.html`, `tests/report-browser.js`
- Test: Browser-Prüfungen

**Interfaces:**
- Wörter: `EVINC_WORD.cache = "Schreibcache"`; langes Wort über eine Funktion `evincLong(inc)` (Art `cache`: nach Schwere „Cache-Laufwerk läuft voll“ / „Cache-Laufwerk fast voll“), an allen Stellen, die heute `EVINC_LONG[...]` lesen; `typeText`: Art `cache` → „Warnung aus Messwerten · …“; Zählwörter (Zeile mit „Vorfälle aus Ereignissen“): eigene Zeile „Warnung aus Messwerten“ / „Warnungen aus Messwerten“ davor, die Zeile der Ereignisse schließt die Art aus; `KIND_WORD["cache-warn"] = "Vorausschau: voll in unter einer Stunde"`, `KIND_WORD["cache-crit"] = "Freier Platz unter der Grenze"`.
- `renderEventDetail`: Art `cache` → eigener Zweig `renderCacheDetail(inc, host)`: Satz (`inc.text`); Zahlen (frei zuletzt mit Anteil, niedrigster Stand, Größe des Laufwerks, Abnahme im Fenster, „voll um“ der Vorausschau, Grenzen aus `event.cache.limits`); Liste „Belege“ mit Uhrzeit und Wort je Beleg; Schaltfläche oder Verweis „Verlauf im Abschnitt Schreibcache (MCS)“ (öffnet die Expertenansicht mit dem Fenster des Vorfalls und rollt zu `#xcache`); kein Block „Muster“, keine Ereignistabelle; `notMeasuredBlock()` wie bei den anderen.
- Die Zahlen kommen aus `event.cache`, nicht aus dem Text der Belege (der ist leer und im maskierten Bericht ohnehin geleert).
- Diagramme der Expertenansicht tönen das Fenster des Vorfalls wie bei jedem Vorfall; die Kurve in `#xcache` ebenso, wenn sie das heute für Vorfälle tut (sonst unverändert).

- [ ] **Step 1: Fehlschlagende Prüfung** `checkCacheIncident` in `tests/report-browser.js` (in `PER_SCHEME`): Karte des Vorfalls mit Namen „Cache-Laufwerk fast voll“ und „Warnung aus Messwerten“; Marke der Zeitachse mit Wort „Schreibcache“; Details zeigen die Zahlen aus `event.cache`, zwei Belege, keinen Block „Muster“, keine Tabelle; der Verweis führt zu `#xcache`; ein auf Schwere 1 umgeschriebener Bericht heißt „Cache-Laufwerk läuft voll“; ein Bericht ohne den Vorfall zeigt nichts davon; keine Fehler in der Konsole. Bestehende Prüfungen mit festen Zahlen (Karten, Marken, „Vorfälle aus Ereignissen“) anpassen und kennzeichnen.
- [ ] **Step 2:** Testberichte bauen (`tests/New-TestReports.ps1`), `node tests/report-browser.js <dir> --scheme light --only checkCacheIncident` → scheitert.
- [ ] **Step 3: Umsetzen.**
- [ ] **Step 4:** `--scheme light --only PER_SCHEME`, `--scheme dark --only PER_SCHEME`, dann die einmaligen Prüfungen ohne `checkAddress` → alle grün. Ausgaben in Dateien, nur die Fehlerzeilen lesen.
- [ ] **Step 5: Commit** `Show the incident of a scarce cache drive on the page`

---

### Task 6: README, Demo, Suite, Review, Übergabe

**Files:**
- Modify: `README.md`, `pages/index.html`, `pages/groesse.html` (nur wenn sie sich ändert), `docs/superpowers/specs/2026-11-26-schreibcache-design.md`, `docs/superpowers/uebergabe.md`

- [ ] **Step 1: README** – Schwellen: Block `cache` mit den sechs Zahlen und ihrer Bedeutung; Vorfälle: die Meldung, ihre zwei Stufen, „nur mit gemessenem Schreibcache“; Simulation: die Szene; „Offene Punkte“: Stufe 2b ist umgesetzt.
- [ ] **Step 2: Demo-Seiten** neu erzeugen wie in Stufe 2a (aus einem Pfad ohne lokale Namen).
- [ ] **Step 3: Ganze Suite** einmal: `pwsh -NoProfile -File tests/Invoke-Tests.ps1` (Hintergrund, Zeitlimit 90 Minuten) → `Failed: 0`; Fehler gezielt beheben und nur die betroffenen Dateien wiederholen.
- [ ] **Step 4: Commit** `Describe the cache drive warning and refresh the demo pages`
- [ ] **Step 5: Review** – genau ein Reviewer auf dem stärksten Modell über den ganzen Branch seit `1feaa8d`, mit diesem Plan und dem Review Focus; eine Korrekturrunde nur für wichtige Befunde (ein Commit), Kleinigkeiten sammeln.
- [ ] **Step 6: Übergabe** aktualisieren (Stand, Prüfstand, gesammelte Kleinigkeiten, Stand von `main`), Entwurf um „umgesetzt“ ergänzen; Commit `Update the handover after stage 2b of the write cache`; push.

## Abgleich mit dem Entwurf

| Entwurf, Kurzentwurf 2b | Wo |
|---|---|
| Regel je Takt, Vorausschau, feste Grenze | Task 1 |
| Zahlen änderbar, Block `cache` | Task 1 |
| ein Vorfall, Lücken bis 30 Minuten, Schwere, Belege | Task 1 |
| Vorfall im Bericht hinter den Ereignis-Vorfällen, Satz | Task 3 |
| Namen, „Warnung aus Messwerten“, Details ohne Muster und Tabelle | Task 3, 4, 5 |
| Sicht des Benutzers | Task 4 |
| Lagebild: eigener Teil, rot/gelb, Minuten zählen nicht, Reihung | Task 4 |
| Situation `cache`, Kennungen, Quellennachweis, Verweis aus `disk.mcs-io-cache` | Task 4 |
| Szene im Drehbuch „Stunde“, Demoseite | Task 2, 6 |
| ohne Messwert nichts | Task 1, 3 |
