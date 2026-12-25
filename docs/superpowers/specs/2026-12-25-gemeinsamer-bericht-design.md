# Gemeinsamer Bericht über mehrere Server – Entwurf

Stand: 25.12.2026. Status: wartet auf Freigabe.

## 1. Anliegen

Der Admin startet die Messung auf mehreren Servern von Hand und übergibt die Ordner einem Auswertungsskript. Der Bericht
beantwortet eine Frage: **Liegt es an diesem einen Server oder an etwas Gemeinsamem?** Er verbindet dazu
gleichzeitige Vorfälle und gleiche Vorfälle zu verschiedenen Zeiten.

Vorgaben des Benutzers:

- Start von Hand auf jedem Server; mehrere Aufzeichnungen werden dem Skript von Hand übergeben.
- Das Skript ermittelt den gemeinsamen Zeitraum aller Messungen und betrachtet nur diesen.
- Zeiten, die nicht in allen Messungen vorhanden sind, werden für die Analyse verworfen.
- Ähnliche Auffälligkeiten zu verschiedenen Zeitpunkten sollen in Beziehung gesetzt werden, auch über gemeinsame Ursachen.

**Nicht enthalten:** Start aus der Ferne, Einsammeln der Ordner, Änderungen am Collector, Korrektur falsch gehender Uhren,
Speichern als Bild, Vergleich der Einstellungen (Zustandsbild) zwischen den Servern.

**Darf nicht passieren:** Aus einem Zufall wird eine Ursache. Jeder Zusammenhang nennt seinen Beleg und seine Sicherheit.

## 2. Wege

| Weg | Für | Gegen |
|---|---|---|
| **Eigenes Skript, wertet die Aufzeichnungen neu aus (gewählt)** | Der gemeinsame Zeitraum gilt für jede Zahl; ein Befehl | Laufzeit ist die Summe der Einzelauswertungen |
| Fertige Einzelberichte zusammenführen | schnell | Mittelwerte und Vorfälle stammen aus der ganzen Messung; der Zeitraum ließe sich nicht verwerfen |
| Größenbericht erweitern | eine Datei weniger | andere Frage (Größe über Tage), andere Seite |

## 3. Aufruf

```powershell
.\New-WorkerPerfGroupReport.ps1 -Path D:\WorkerPerf\VDA01_…, D:\WorkerPerf\VDA02_…, D:\WorkerPerf\VDA03_…
```

- Ergebnis: `gemeinsam-<yyyyMMdd-HHmmss>.html` im Ordner über der ersten Aufzeichnung, oder `-OutFile`.
- `-Mask`, `-MaskMapFile`, `-ThresholdFile`, `-RoleFile`, `-SizingFile` und `-GuidanceFile` wie beim Größenbericht.
- Abbruch mit klarer Meldung: weniger als zwei Aufzeichnungen, derselbe Server zweimal, ein Schnelllauf ohne Messung,
  kein gemeinsamer Zeitraum. Die letzte Meldung nennt Beginn und Ende jeder Messung.

## 4. Gemeinsamer Zeitraum

1. Beginn ist der späteste erste Takt aller Messungen, Ende der früheste letzte Takt. Verglichen wird in UTC; der Versatz
   steht in jedem Zeitstempel. Zeitzone und Sommerzeit stören deshalb nicht.
2. Beginn und Ende kommen aus `ticks.csv`, nicht aus `meta.json`: Nach einem Abbruch fehlt dort das Ende.
3. Jede Aufzeichnung wird mit den vorhandenen Grenzen `-From`/`-To` des Lesers eingelesen. Dadurch entstehen Mittelwerte,
   Vorfälle und Dauerzustände nur aus dem gemeinsamen Zeitraum. Der Rückblick vor der Messung bleibt außen vor.
4. Fehlt in einer Messung innerhalb des Zeitraums mehr als eine Minute, gilt diese Lücke für alle als verworfen. Vorfälle,
   die ganz darin liegen, entfallen; auf der Zeitachse ist sie schraffiert.
5. Weniger als 10 Minuten gemeinsam: Der Bericht entsteht, warnt aber oben.
6. Der Bericht zeigt je Server Beginn, Ende und die verworfene Zeit.
7. Ein Vorfall, der am Rand beginnt oder endet, trägt „am Rand des Zeitraums“, denn er kann länger gedauert haben.

**Uhren:** Verwendet werden die Zeitstempel, wie sie sind. Ob die Uhr eines Servers richtig geht, steht in keiner Aufzeichnung;
der Bericht sagt das. War der Windows-Zeitdienst laut Zustandsbild beendet, warnt er für diesen Server.

## 5. Merkmale eines Vorfalls

Ein Zusammenhang entsteht nur über ein **Merkmal**, das zwei Vorfälle gemeinsam haben. Ein Vorfall kann mehrere haben.

| Merkmal | Beispiel | Art |
|---|---|---|
| langsames Ziel | Freigabe `\\fs01\daten`, Gegenstelle `ora01:1521` | Ziel |
| entzogene CPU-Zeit | „VMware-Host nimmt CPU-Zeit weg“ | Muster |
| Ereignis | Absturz derselben Anwendung im selben Modul, gleicher Fehlercode, gleicher Treiber oder Dienst | Muster |
| Virenscan während des Vorfalls | gleiches Schutzprodukt | Muster |
| Cache-Laufwerk knapp | Schreibcache von MCS | Muster |
| Hauptverursacher | `EXCEL.EXE` bei CPU-Engpass | Programm |

Verschiedene Symptome mit demselben Merkmal gehören zusammen: Eingabeverzögerung auf VDA01 und langsame Anmeldung auf VDA02,
beide mit derselben langsamen Freigabe, ergeben einen Zusammenhang.

## 6. Zusammenhänge

**A – gleichzeitig.** Vorfälle auf mindestens zwei Servern, die sich überlappen oder höchstens 30 Sekunden auseinanderliegen.
Jeder muss den frühesten der Gruppe berühren, damit keine Ketten über Stunden entstehen. Dauerzustände bilden keine
Gruppe A, sie würden mit allem zusammenfallen; sie erscheinen als „Dauerzustand auf mehreren Servern“.

**B – gleiches Muster zu anderer Zeit.** Dasselbe Merkmal auf mindestens zwei Servern, nicht gleichzeitig. Wiederholungen auf
einem Server zählen zur Reihe. Ab drei Zeitpunkten nennt der Bericht einen Rhythmus, wenn er passt:

- zur vollen, halben oder Viertelstunde (± 2 Minuten),
- gleicher Abstand (± 10 %),
- wandert von Server zu Server (jeder einmal, ähnliche Abstände).

**Sicherheit**

| Stufe | Bedingung |
|---|---|
| belegt | dasselbe Ziel war auf mindestens zwei Servern über der Schwelle |
| wahrscheinlich | gleiches Muster, die gemeinsame Ursache selbst ist nicht gemessen |
| möglich | nur zeitgleich, oder nur dasselbe Programm als Hauptverursacher |

Jeder Zusammenhang nennt: was gemeinsam ist, Server und Uhrzeiten, die Sicherheit mit Begründung, **welche Server nicht betroffen
waren** und einen ersten Prüfschritt. Hat ein Server den Wert nicht gemessen, steht dort „nicht gemessen“ statt „nicht betroffen“.

**Nur auf einem Server:** Vorfälle ohne Zusammenhang stehen am Ende je Server. Auch das ist ein Ergebnis: Die Ursache liegt
eher dort.

Reihenfolge: Sicherheit, dann Schwere, dann Zahl der Server, dann Uhrzeit. Vorfälle mit denselben Beteiligten und mehreren
gemeinsamen Merkmalen ergeben einen Zusammenhang, nicht mehrere.

## 7. Die Seite

```text
Gemeinsamer Bericht – 3 Server
24.12.2026 09:10 bis 11:40 · 2 h 30 min gemeinsam

 Lagebild: 2 gemeinsame Ursachen wahrscheinlich …

           09:30     10:00     10:30     11:00
VDA01      ──◆─────────◆──────────────────────
VDA02      ──◆───────────────◆────────────────
VDA03      ──◆─────────────────────▲──────────
             A1        B1    B1

 Zusammenhänge             Gewählt: A1
 ▸ A1 Freigabe fs01 …      gemeinsam, Zeiten, Beleg,
   B1 Absturz …            nicht betroffen, Prüfschritt

 Server im Vergleich       Ø/Max je Server, Bewertung
 Nur auf einem Server      …
 Messungen                 Beginn, Ende, verworfen, Befehl
```

- Farben, Zeichen, Schrift und Bedienung wie im Bericht (eine Ansicht, hell und dunkel, Tastatur, Telefon, Druck).
- Ein gewählter Zusammenhang hebt seine Vorfälle auf der Zeitachse hervor.
- „Server im Vergleich“ zeigt die sechs Zeilen der Messübersicht (Ø, Max, Bewertung) nebeneinander.
- „Messungen“ nennt je Server den Befehl für den Einzelbericht, zugeschnitten auf denselben Zeitraum.
- „Kopieren“ mit und ohne Namen wie im Bericht.

## 8. Aufbau

| Datei | Aufgabe |
|---|---|
| `src/New-WorkerPerfGroupReport.ps1` | Prüfungen, Zeitraum, Schleife über die Aufzeichnungen, Maskierung, Schreiben |
| `src/WorkerPerf.Group.ps1` | Zeitraum, Lücken, Merkmale, Zusammenhänge, Rhythmus, Berichtsdaten |
| `src/group-template.html` | die Seite |
| `src/WorkerPerf.Sizing.ps1` | `Get-WorkerPerfRunAnalysis` liefert auf Wunsch auch Vorfälle aus Ereignissen und Cache-Laufwerk |
| `src/thresholds.json` | Block `group`: 30 s, 60 s, 10 min, 2 min, 10 % |
| `pages/gemeinsam.html` | Demo mit drei simulierten Servern |

Die Aufzeichnungen werden nacheinander ausgewertet; behalten werden nur Vorfälle, Kennzahlen und verdichtete Kurven. Der
Speicherbedarf bleibt so bei dem einer einzelnen Auswertung. Einzelbericht, Größenbericht und Collector ändern sich nicht.

## 9. Prüfung

- **Pester:** Zeitraum (versetzt, enthalten, ohne Überschneidung, verschiedene Zeitzonen, abgebrochene Messung), Lücken, jedes
  Merkmal, Gruppen A und B, keine Ketten, Dauerzustände, Rhythmus, Sicherheit, „nicht gemessen“, Maskierung über alle
  Server; gleiche Vorfälle wie im Einzelbericht mit demselben Zeitraum.
- **Browser:** hell, dunkel, Telefon, Druck, Auswahl, Kopieren, lange Namen.
- **Daten:** simulierte Aufzeichnungen, je Server umbenannt und zeitlich verschoben. Eine Probe mit echten Servern macht der Benutzer.
