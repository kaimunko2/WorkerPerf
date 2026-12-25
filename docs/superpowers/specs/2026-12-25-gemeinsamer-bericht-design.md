# Gemeinsamer Bericht über mehrere Server – Entwurf

Stand: 25.12.2026. Status: wartet auf Freigabe.

## 1. Anliegen

Der Admin startet Messungen von Hand, legt die Aufzeichnungen in **einen Ordner** und übergibt diesen dem Auswertungsskript.
Das Skript erkennt selbst, was darin liegt:

| Im Ordner | Ergebnis |
|---|---|
| eine Aufzeichnung | der Bericht wie bisher |
| mehrere Aufzeichnungen **eines** Servers | ein Bericht über den ganzen, längeren Zeitraum |
| Aufzeichnungen **mehrerer** Server | der Vergleich der Server im gemeinsamen Zeitraum |
| mehrere Server, einzelne mit mehreren Aufzeichnungen | je Server erst zusammengefügt, dann verglichen |

Zwei Fragen soll er beantworten: Liegt es an diesem einen Server oder an etwas Gemeinsamem? Und: Kehrt dasselbe wieder?

Vorgaben des Benutzers:

- Start von Hand; ein Ordner für die Auswertung; mit einer Aufzeichnung alles wie bisher.
- Das Skript erkennt an Name oder Metadaten, ob es Aufzeichnungen eines Servers oder mehrerer Server sind.
- Bei mehreren Servern zählt nur der gemeinsame Zeitraum; was nicht in allen Messungen vorhanden ist, wird verworfen.
- Ähnliche Auffälligkeiten zu verschiedenen Zeitpunkten sollen in Beziehung gesetzt werden, auch über gemeinsame Ursachen.

**Nicht enthalten:** Start aus der Ferne, Einsammeln der Ordner, Änderungen am Collector, Korrektur falsch gehender Uhren,
Speichern als Bild, Vergleich der Einstellungen (Zustandsbild) zwischen den Servern.

**Darf nicht passieren:** Aus einem Zufall wird eine Ursache. Jeder Zusammenhang nennt seinen Beleg und seine Sicherheit.

## 2. Wege

| Weg | Für | Gegen |
|---|---|---|
| **Dasselbe Skript, Ordner wird erkannt (gewählt)** | ein Befehl für alles, nichts zu entscheiden | das Skript verzweigt am Anfang |
| Eigenes Skript mit Liste von Ordnern | klar getrennt | der Admin muss vorher wissen, welcher Fall vorliegt (vom Benutzer abgelehnt) |
| Fertige Einzelberichte zusammenführen | schnell | Mittelwerte und Vorfälle stammen aus der ganzen Messung |

## 3. Aufruf und Erkennung

```powershell
.\New-WorkerPerfReport.ps1 -Path D:\WorkerPerf
```

- Eine Aufzeichnung ist wie bisher ein Ordner `<SERVER>_<yyyyMMdd-HHmmss>` mit einer `meta.json`. Darin stehen Servername,
  Beginn und Format schon heute; der Collector muss dafür nicht geändert werden, auch vorhandene Aufzeichnungen passen.
- Maßgeblich ist der Servername in `meta.json` (ohne Groß-/Kleinschreibung), nicht der Ordnername. Umbenennen schadet nicht.
- Ist `-Path` selbst eine Aufzeichnung, bleibt alles wie bisher. Sonst sucht das Skript darin und eine Ebene tiefer
  (etwa ein Unterordner je Server). Andere Dateien und Ordner stören nicht.
- Es zählt alles, was im Ordner liegt. Alte Aufzeichnungen, die nicht dazugehören, legt der Admin vorher woanders ab.
- Eine gefundene Aufzeichnung: Bericht wie bisher, `report.html` im Ordner der Aufzeichnung.
- Mehrere: `report.html` im übergebenen Ordner, oder `-OutFile`. Die Konsole nennt vorher, was erkannt wurde:
  „3 Server, 4 Aufzeichnungen, gemeinsam 09:10 bis 11:40“.
- Schnellläufe ohne Messung und unlesbare Aufzeichnungen werden ausgelassen. Konsole und Bericht nennen sie mit Grund.
- `-Mask`, `-MaskMapFile` und die Dateien für Schwellen und Kataloge gelten wie bisher. `-From`/`-To` begrenzen zusätzlich,
  wenn alle Server dieselbe Ortszeit haben. `-FocusUser`, `-ReportedTime` und `-TopProcesses` gelten nur für eine Aufzeichnung;
  sonst bricht das Skript mit einem Hinweis ab.

## 4. Zeitraum

1. Je Server ergibt sich die gemessene Zeit aus allen seinen Aufzeichnungen, von deren erstem bis letztem Takt in `ticks.csv`
   (nach einem Abbruch fehlt das Ende in `meta.json`). Eine Lücke über eine Minute in oder zwischen Aufzeichnungen ist nicht
   gemessen. Überlappen sich zwei Aufzeichnungen eines Servers, zählt für die doppelte Zeit die frühere.
2. **Ein Server:** Ausgewertet wird seine ganze gemessene Zeit. Lücken bleiben auf der Zeitachse sichtbar.
3. **Mehrere Server:** Ausgewertet wird nur die Zeit, die auf **allen** Servern gemessen ist. Das können mehrere Abschnitte sein.
   Alles andere wird verworfen.
4. Verglichen wird in UTC; der Versatz steht in jedem Zeitstempel. Zeitzone und Sommerzeit stören deshalb nicht.
5. Jeder Abschnitt wird mit den vorhandenen Grenzen `-From`/`-To` des Lesers eingelesen. Mittelwerte, Vorfälle und
   Dauerzustände entstehen dadurch nur aus der gültigen Zeit. Der Rückblick vor der Messung bleibt außen vor.
6. Kein gemeinsamer Zeitraum: Abbruch; die Meldung nennt Beginn und Ende je Server. Weniger als 10 Minuten: Bericht mit Warnung.
7. Der Bericht zeigt je Aufzeichnung Beginn, Ende und die verworfene Zeit. Ein Vorfall am Rand eines Abschnitts trägt „am Rand
   des Zeitraums“, denn er kann länger gedauert haben.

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

**B – gleiches Muster zu anderer Zeit.** Dasselbe Merkmal zu mindestens zwei Zeitpunkten, auf verschiedenen Servern oder auf
demselben. Bei Aufzeichnungen eines Servers gibt es nur diese Gruppe. Ab drei Zeitpunkten nennt der Bericht einen Rhythmus, wenn er passt:

- zur vollen, halben oder Viertelstunde (± 2 Minuten),
- gleicher Abstand (± 10 %),
- an mehreren Tagen zur selben Uhrzeit (± 5 Minuten),
- wandert von Server zu Server (jeder einmal, ähnliche Abstände).

**Sicherheit**

| Stufe | Bedingung |
|---|---|
| belegt | dasselbe Ziel war auf mindestens zwei Servern oder zu mindestens zwei Zeitpunkten über der Schwelle |
| wahrscheinlich | gleiches Muster, die gemeinsame Ursache selbst ist nicht gemessen |
| möglich | nur zeitgleich, oder nur dasselbe Programm als Hauptverursacher |

Jeder Zusammenhang nennt: was gemeinsam ist, Server und Uhrzeiten, die Sicherheit mit Begründung, **welche Server nicht betroffen
waren** und einen ersten Prüfschritt. Hat ein Server den Wert nicht gemessen, steht dort „nicht gemessen“ statt „nicht betroffen“.

**Einzelne Vorfälle:** Vorfälle ohne Zusammenhang stehen am Ende je Server. Bei mehreren Servern ist auch das ein
Ergebnis: Die Ursache liegt eher dort.

Reihenfolge: Sicherheit, dann Schwere, dann Zahl der Server, dann Uhrzeit. Vorfälle mit denselben Beteiligten und mehreren
gemeinsamen Merkmalen ergeben einen Zusammenhang, nicht mehrere.

## 7. Die Seite

```text
Vergleich – 3 Server, 4 Aufzeichnungen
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
 Einzelne Vorfälle         …
 Aufzeichnungen            Beginn, Ende, verworfen, Befehl
```

Bei einem Server heißt die Seite „Verlauf“: eine Zeile je Tag statt je Server, sodass gleiche Uhrzeiten untereinander stehen.
Liegen alle Aufzeichnungen an einem Tag, ist es eine Zeile.

- Farben, Zeichen, Schrift und Bedienung wie im Bericht (eine Ansicht, hell und dunkel, Tastatur, Telefon, Druck).
- Ein gewählter Zusammenhang hebt seine Vorfälle auf der Zeitachse hervor.
- „Server im Vergleich“ (bei einem Server „Tage im Vergleich“) zeigt die sechs Zeilen der Messübersicht (Ø, Max, Bewertung) nebeneinander.
- „Aufzeichnungen“ nennt je Aufzeichnung den Befehl für ihren Einzelbericht. Für die Serverempfehlung über mehrere Tage
  bleibt der Größenbericht; bei einem Server steht sein Befehl dabei.
- „Kopieren“ mit und ohne Namen wie im Bericht.

## 8. Aufbau

| Datei | Aufgabe |
|---|---|
| `src/New-WorkerPerfReport.ps1` | erkennt am Anfang den Fall; bei einer Aufzeichnung unverändert weiter |
| `src/WorkerPerf.Group.ps1` | Aufzeichnungen finden, Zeitraum, Merkmale, Zusammenhänge, Rhythmus, Berichtsdaten |
| `src/group-template.html` | die Seite |
| `src/WorkerPerf.Sizing.ps1` | `Get-WorkerPerfRunAnalysis` liefert auf Wunsch auch Vorfälle aus Ereignissen und Cache-Laufwerk |
| `src/thresholds.json` | Block `group`: 30 s, 60 s, 10 min, 2 min, 5 min, 10 % |
| `pages/gemeinsam.html` | Demo mit drei simulierten Servern, einer davon mit zwei Aufzeichnungen |

Die Aufzeichnungen werden nacheinander ausgewertet; behalten werden nur Vorfälle, Kennzahlen und verdichtete Kurven. Der
Speicherbedarf bleibt so bei dem einer einzelnen Auswertung. Der Bericht einer Aufzeichnung, der
Größenbericht und der Collector ändern sich nicht.

## 9. Prüfung

- **Pester:** Erkennung (eine, mehrere eines Servers, mehrere Server, gemischt, umbenannte Ordner, Schnelllauf, beschädigt),
  Bericht einer Aufzeichnung unverändert, Zeitraum (versetzt, enthalten, ohne Überschneidung, verschiedene Zeitzonen, abgebrochene Messung), Lücken, jedes
  Merkmal, Gruppen A und B, keine Ketten, Dauerzustände, Rhythmus, Sicherheit, „nicht gemessen“, Maskierung über alle
  Server; gleiche Vorfälle wie im Einzelbericht mit demselben Zeitraum.
- **Browser:** hell, dunkel, Telefon, Druck, Auswahl, Kopieren, lange Namen.
- **Daten:** simulierte Aufzeichnungen, je Server umbenannt und zeitlich verschoben. Eine Probe mit echten Servern macht der Benutzer.
