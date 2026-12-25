# WorkerPerf

> **Stand – bitte zuerst lesen**
>
> - Die **Windows-Datenquelle** des Collectors ist geschrieben. Sie beruht auf dem Ergebnis des Quellen-Prüfskripts
>   von einem echten VDA (Windows Server 2022, deutsche Oberfläche, Citrix): welche Zähler, Klassen und Namen dort
>   vorhanden sind (siehe [Datenquellen](#datenquellen)). Die automatischen Tests laufen unter Linux mit
>   nachgestellten Windows-Aufrufen. **Auf einem echten Server ist sie gelaufen** (drei Läufe im November 2026, der
>   längste rund drei Stunden); was diese Läufe zeigten, ist eingearbeitet. Was noch zu bestätigen ist, steht unter
>   [Offene Punkte](#offene-punkte).
> - Das **Quellen-Prüfskript** bleibt der erste Schritt auf jedem weiteren Server. Es liest nur, dauert einige
>   Minuten und schreibt eine JSON-Datei, in der Benutzer-, Client- und Servernamen maskiert sind; die Datei vor der
>   Weitergabe bitte durchsehen. Aufruf in einer administrativen Konsole auf dem Server:
>
>   ```powershell
>   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-WorkerPerfSources.ps1 -OutFile C:\Temp
>   ```
>
>   Anleitung: [docs/vda-probe/README.md](docs/vda-probe/README.md).
> - Was die laufende Messung den Server selbst kostet und woran man es ablesen kann:
>   [Auswirkung der Messung auf den Server](#auswirkung-der-messung-auf-den-server).
> - Auswertung, Befund-Logik und Bericht sind fertig und mit der Simulation getestet; mit ihr lässt sich die ganze
>   Kette [ohne VDA ausprobieren](#ohne-vda-ausprobieren).
> - **Ein Bericht, eine Ansicht:** links die Vorfälle nach Wichtigkeit, rechts der gewählte Vorfall mit Verursacher,
>   höchstens drei nächsten Schritten, Vorschlägen zur Abhilfe (die meisten mit Quelle) und einem Text zum Kopieren.
>   Alle Messwerte stehen zugeklappt darunter; eine Suche findet Benutzer, Anwendung oder Uhrzeit (siehe
>   [Der Bericht](#der-bericht)). Fertig und mit der Simulation getestet; die Texte der Anleitung sind erst an echten
>   Aufzeichnungen zu bewerten.
> - **Sparsamer Collector:** Prozessliste direkt von Windows statt über WMI, Rechenarbeit der Zähler in übersetztem
>   Code und eine Lastgrenze (`-MaxCpuPct`, Standard 2 %). Mit nachgestellten Windows-Aufrufen getestet; **auf einem
>   echten Server noch nicht gelaufen**, die Ersparnis ist dort noch nicht gemessen (siehe
>   [Offene Punkte](#offene-punkte)).
> - **Ereignisse, Abstürze und Drucken:** Auswertung und Bericht sind fertig und mit der Simulation getestet
>   ([Vorfälle aus Ereignissen](#vorfälle-aus-ereignissen)). Die Windows-Datenquelle liest alle Protokolle aus
>   `events.json`, den Rückblick, die Treiberliste und die Zähler der Druckwarteschlangen. **Auf dem Test-Server ist dieser
>   Teil mitgelaufen** (drei Läufe); die automatischen Tests laufen unter Linux mit nachgestellten Windows-Aufrufen.
> - **Maskierte Berichte:** Die Auswertung kann Namen im Bericht durch Ersatznamen wie „Benutzer 01" ersetzen
>   (`-Mask Personen` oder `-Mask Alles`, siehe [Bericht maskiert weitergeben](#bericht-maskiert-weitergeben)).
>   Das ist fertig und mit der Simulation getestet; **unter Windows PowerShell 5.1 auf einem Server ist es noch
>   nicht gelaufen.**
> - **Zustandsbild:** Der Collector liest beim Start einmal den Zustand des Servers (Größe, Betrieb, Sitzungen, Citrix,
>   Profilverwaltung, Drucken, Sicherheitsprodukte, Netz, Ereignisbild, Wartung, Anwendungen) und die Auswertung
>   bewertet ihn gegen einen Katalog mit Quellen; ein Schnelllauf (`-HealthOnly`) liefert es ohne Messung (siehe
>   [Zustandsbild](#zustandsbild)). Fertig, mit der Simulation getestet und **auf einem echten Server gelesen** (zwei
>   Läufe; die Texte der dort auffälligen Prüfungen sind danach überarbeitet). Was noch zu bestätigen ist, steht unter
>   [Offene Punkte](#offene-punkte).
> - **Demo ansehen:** [Bericht einer simulierten Stunde mit acht Leistungsvorfällen und vier Vorfällen aus
>   Ereignissen](https://kaimunko2.github.io/WorkerPerf/), simulierte Daten (GitHub Pages; Einrichtung siehe
>   [Demo-Bericht](#demo-bericht)).

Zeichnet Performance und Ressourcenverbrauch eines Citrix-Terminalservers
(Citrix DaaS / CVAD Multi-Session VDA, Shared Desktop) auf und wertet sie für einen
Messzeitraum aus: Der Bericht nennt Engpässe als **Vorfälle**, ihren Hauptverursacher bis auf
Sitzung, Anwendung und Prozess, die betroffenen Sitzungen und den Vergleich mit dem Soll. Dazu kommen Störungen
aus den Windows-Ereignisprotokollen – Abstürze und Hänger von Anwendungen, ausgefallene Dienste, Druckprobleme,
Profil- und Systemfehler – als eigene Vorfälle mit Hinweisen auf die Ursache, die Tage vor der Messung und der
Zustand des Druckens. Dazu liest die Messung beim Start den **Zustand des Servers** (Dauerzustände wie
Treiberbestand, Schutzprodukte oder Reserven) und bewertet ihn gegen Empfehlungen mit Quelle.

Der Bericht ist für Administratoren geschrieben, die ein gemeldetes Problem selbst eingrenzen wollen: Er öffnet mit
einem Lagebild und dem wichtigsten Vorfall, ordnet die Vorfälle nach Wichtigkeit und nennt zu jedem Vorfall den
Verursacher, Prüfschritte, mögliche Abhilfe als Vorschlag und an wen man sich wendet. Jeder Vorfall und die ganze
Messung lassen sich als kurzer Text in ein Ticket kopieren. „Alle Messwerte“ zeigt Diagramme und Tabellen für einen frei
wählbaren Zeitraum.

- Keine Installation, keine Module, kein Agent: drei PowerShell-Skripte (ab Windows PowerShell 5.1) –
  Prüfskript, Collector und Auswertung.
- Ergebnis ist ein einzelner, offline nutzbarer HTML-Bericht ohne externe Abhängigkeiten.
- Die Skripte brauchen den PowerShell-Sprachmodus `FullLanguage`. Wo AppLocker oder WDAC die Konsole einschränkt
  (`ConstrainedLanguage`), brechen sie gleich zu Beginn mit einer Meldung ab; dann eine uneingeschränkte
  administrative Konsole verwenden.

## Ablauf

```text
VDA (Server)                                   anderer Rechner (empfohlen)
Start-WorkerPerfCapture.ps1  ──►  CSV-Ordner  ──►  New-WorkerPerfReport.ps1  ──►  report.html
```

### 1. Aufzeichnen

> **Auf einem neuen Server zuerst kurz messen:** Die Windows-Datenquelle ist auf einem echten Server gelaufen, aber nur
> auf einem. Die erste Messung auf jedem weiteren Server sollte eine Kurzmessung von etwa 10 Minuten sein (siehe
> [Offene Punkte](#offene-punkte)).

Der Collector misst in zwei Takten: Alle 2 Sekunden erfasst er die Server-Signale (CPU, Speicher,
Datenträger, Freigaben, Netzwerk) und die Eingabeverzögerung je Sitzung und Prozess. Alle 15 Sekunden
nimmt er einen Schnappschuss der Prozesse, Sitzungen und Citrix-Werte, prüft die Gegenstellen und liest
einmal pro Minute die Ereignisse. Liegt ein Auslöser-Signal drei Takte in Folge über seiner Schwelle, verdichtet er
die Schnappschüsse, solange es darüber bleibt (und 60 Sekunden danach, je Signal
höchstens 5 Minuten; erneut erst, nachdem es 5 Minuten am Stück unter der Schwelle lag): mit den Standardwerten alle **6 Sekunden**,
denn ein Schnappschuss entsteht immer in einem schnellen Takt, also im ersten Takt nach Ablauf von
`-BurstIntervalSeconds` (5 s) – bei einem Takt von 2 s jeder dritte.

```powershell
# Messung über vier Stunden auf dem Server, in einer administrativen Konsole
.\src\Start-WorkerPerfCapture.ps1 -OutputPath D:\WorkerPerf -DurationMinutes 240
```

Beenden: automatisch nach `-DurationMinutes`, mit `Strg+C`, beim Erreichen von `-MaxSizeMB`, bei
weniger als 200 MB freiem Speicherplatz oder durch Anlegen einer Datei `stop.flag` im
Aufzeichnungsordner. Den Grund vermerkt `meta.json` (`EndReason`); endet die Aufzeichnung an einem
Fehler, steht dort `error` mit der Meldung (`EndMessage`), und der Bericht zeigt sie im Kopf.

Liefert die Datenquelle einmal einen Fehler (etwa ein Zeitlimit unter Last), endet die Aufzeichnung nicht:
Der betroffene Takt oder Schnappschuss entfällt, die Konsole warnt einmal je Quelle, und `meta.json` zählt
die Fehler je Quelle mit Zeit und Meldung des ersten (`SourceErrors`). Der Bericht führt sie unter
„Messqualität" auf.

**Ereignisse und Drucken:** Einmal pro Minute liest der Collector beim regulären Schnappschuss die neuen Ereignisse
der Protokolle aus `src\events.json` (mit einer Obergrenze je Abruf), bei jedem regulären Schnappschuss die Zähler der
Druckwarteschlangen. Jedes Ereignis behält seine eigene Zeit; nur sein Eintrag in `events.csv` folgt bis zu einer
Minute später. Die Abfrage kostet den Dienst EventLog auf einem echten Server den größten Teil der Zeit eines
Schnappschusses. Je
Ereignis speichert er Zeit, Protokoll, Quelle, Kennung, Stufe, Gruppe und Art, wo vorhanden Anwendung und Version,
fehlerhaftes Modul und Version, Fehlercode, Prozess, Sitzung, Benutzer, Drucker, Treiber und Dienst, und die erste
Zeile des Meldungstexts (höchstens 300 Zeichen). Die Felder kommen aus den Datenfeldern des Ereignisses, nicht aus
dem übersetzten Text. Beim Start liest er einmalig die Ereignisse der letzten `-EventLookbackDays` Tage (ohne
Sitzungsereignisse) in `events_before.csv` und die installierten Druckertreiber in `printdrivers.csv`. Erreicht ein
Protokoll beim Rückblick die Obergrenze, vermerkt `meta.json` das (`LookbackCapped`), und der Bericht sagt, dass der
Rückblick für dieses Protokoll unvollständig gelesen ist und ab wann er Ereignisse enthält. Ein regulärer Abruf liest
die Ereignisse bis 5 s vor dem Abruf, weil Windows ein Ereignis erst bis zu etwa einer Sekunde nach seinem
Zeitstempel sichtbar macht; beim Ende der Aufzeichnung (Dauer, `stop.flag`, Größengrenze, Fehler, Strg+C, soweit das
Aufräumen noch läuft) folgt ein letzter Abruf ohne diesen Abstand. Der Collector schaltet dafür kein Protokoll ein und
ändert keine Einstellung; ein abgeschaltetes Protokoll liest nur der Rückblick, für die Ereignisse, die es noch
enthält. **Stand:** Die Windows-Datenquelle liest das alles; auf dem Test-Server ist dieser Teil mitgelaufen (siehe
[Offene Punkte](#offene-punkte)).

**Rückblick auf nicht persistenten Servern:** Ein Server, der bei jedem Neustart neu aus dem Master-Image entsteht
(etwa mit Machine Creation Services, nicht persistent), verliert dabei seine Ereignisprotokolle: Sie liegen auf der
Platte des Image, nicht zentral. Der Rückblick reicht dort nur bis zum letzten Start des Servers, auch wenn
`-EventLookbackDays` mehr Tage nennt. Der Bericht kennt den letzten Start nicht; die Tage davor sehen im Abschnitt
„Vor der Messung" aus wie Tage ohne Ereignisse. Die Prüfschritte eines Vorfalls vor der Messung weisen darauf hin.
Daraus folgt für den Zeitpunkt:

- Die Messung (oder den Schnelllauf mit `-HealthOnly`, der ebenfalls den Rückblick liest) auf dem Server starten, auf
  dem das Problem gemeldet wurde, und zwar bevor er neu startet. Ein Neustart, der das Problem beheben soll, löscht
  auch die Ereignisse, die seine Ursache zeigen könnten.
- Was vor dem letzten Start geschah, zeigt kein Rückblick. Eine Störung aus dieser Zeit erfasst erst eine neue
  Messung, die läuft, wenn die Störung wieder auftritt.

Gegenstellen für die Verbindungsproben (Datenbank, Proxy, Dateiserver …) stehen in
`src\endpoints.json`; als Vorlage dient `src\endpoints.example.json`. Fehlt die Datei, entfallen die Proben.

> **Geplant, noch nicht beschrieben:** der Betrieb als geplante Aufgabe unter SYSTEM. Das Rezept folgt, sobald
> der Collector auf einem Server im Vordergrund gelaufen ist; bis dahin bitte interaktiv in einer administrativen
> Konsole messen, damit Warnungen sichtbar sind.

| Parameter | Bedeutung |
|---|---|
| `-OutputPath` | Basisordner; je Lauf entsteht `<COMPUTER>_<yyyyMMdd-HHmmss>`. Standard: `%ProgramData%\WorkerPerf` |
| `-FastIntervalSeconds` | schneller Takt für Server-Signale und Eingabeverzögerung, 1–60 s, Standard 2 s |
| `-IntervalSeconds` | Abstand der regulären Schnappschüsse (Prozesse, Sitzungen), 5–3600 s, Standard 15 s |
| `-BurstIntervalSeconds` | Mindestabstand der Schnappschüsse, solange ein Auslöser-Signal über der Schwelle liegt, Standard 5 s; wirksam wird der nächste schnelle Takt, mit den Standardwerten also 6 s |
| `-BurstHoldSeconds` | so lange nach dem letzten Auslöser bleibt die Verdichtung aktiv, Standard 60 s |
| `-DurationMinutes` | Laufzeit; 0 = bis zum manuellen Stopp |
| `-MaxSizeMB` | Höchstgröße des Aufzeichnungsordners, Standard 500 MB |
| `-MaxCpuPct` | Lastgrenze in Prozent der CPU des Servers: Verbraucht der Collector-Prozess im Mittel über 60 s mehr, werden die Schnappschüsse seltener. 0–100, Standard 2; 0 schaltet sie aus (siehe [Lastgrenze](#lastgrenze)) |
| `-ThresholdFile` | Schwellwerte und Auslöser-Signale, Standard `thresholds.json` neben dem Skript |
| `-EndpointFile` | Gegenstellen für die Proben, Standard `endpoints.json` neben dem Skript; fehlt sie, gibt es keine Proben |
| `-AppsFile` | Anwendungsliste für den Bereich „Anwendungen“ des Zustandsbilds, Standard `apps.json` neben dem Skript (siehe [Die Anwendungsliste](#die-anwendungsliste-appsjson)); der Collector legt eine Kopie in den Aufzeichnungsordner |
| `-IncludeCommandLine` | Befehlszeilen der Prozesse mitschreiben (können sensible Daten enthalten) |
| `-Skip` | Messkategorien weglassen, etwa `-Skip Prozesse,Rueckblick` (siehe [Kategorien weglassen](#kategorien-weglassen--skip)) |
| `-NoCitrix` | Citrix-ICA/EUEM-Messwerte nicht erfassen; dasselbe wie `-Skip Citrix` |
| `-CitrixMetricFilter` | Regex, welche numerischen Citrix-WMI-Eigenschaften erfasst werden |
| `-EventLookbackDays` | beim Start die Ereignisse so vieler Tage vor dem Start in `events_before.csv` lesen, 0–90, Standard 7; 0 schaltet den Rückblick ab, dasselbe wie `-Skip Rueckblick` |
| `-Health` | ohne Wirkung: das Zustandsbild wird ohne Schalter gelesen (der Schalter stammt aus der Zwischenversion, in der es aus war); nicht zusammen mit `-Skip Zustand` |
| `-HealthOnly` | Schnelllauf: liest nur das Zustandsbild, den Rückblick und die Treiberliste und endet, ohne Messung (siehe [Zustandsbericht ohne Messung](#zustandsbericht-ohne-messung-schnelllauf)) |
| `-Simulate` | spielt ein 60-minütiges Drehbuch mit acht Leistungsvorfällen, vier Vorfällen aus Ereignissen und einer Warnung zum Cache-Laufwerk ab statt das lokale System zu messen, mit einem simulierten Rückblick über sieben Tage, Treiberliste und Warteschlangen (läuft auch unter Linux/macOS, verlangt `-DurationMinutes 60` oder mehr) |

#### Kategorien weglassen (`-Skip`)

Im Standard misst der Collector alles. Wer den Messaufwand oder die Startzeit verringern will, lässt einzelne
Kategorien bewusst weg. Was der Collector nicht liest, belastet den Server nicht; nachholen lässt es sich aber auch
nicht. Der Standard bleibt deshalb der vollständige Lauf.

```powershell
.\src\Start-WorkerPerfCapture.ps1 -DurationMinutes 10 -Skip Prozesse,Rueckblick
```

| Wert | Kategorie | Kosten | Beim Weglassen fehlt |
|---|---|---|---|
| `Prozesse` | Prozess-Schnappschüsse, Eingabeverzögerung je Prozess | am höchsten; wächst mit der Zahl der Prozesse | Verursacher eines Vorfalls, Zuordnung von Abstürzen zu Sitzungen, Rollen |
| `Laufwerke` | Antwortzeiten je Laufwerk, Profilcontainer und Freigabe | mittel; wächst mit der Zahl der Container | Antwortzeiten je Laufwerk, Container und Freigabe; ein Engpass eines Laufwerks, einer Freigabe oder eines Profilcontainers fehlt ganz, wenn er keine Eingabeverzögerung verursacht, sonst steht er als „Verzögerung ohne erkannten Engpass" mit der Schwere der Verzögerung da |
| `Citrix` | ICA-Werte je Sitzung | mittel; wächst mit der Zahl der Sitzungen | ICA-Latenz und Laufzeit je Sitzung |
| `Ereignisse` | Ereignisse während der Messung | je regulärem Schnappschuss eine Abfrage je Protokoll; was sie kostet, ist nicht gemessen | Abstürze, Hänger, Dienst-, Druck-, Profil- und Dateiserver-Ereignisse im Messzeitraum, Sitzungsereignisse, die Ereignisse der Schutzsoftware (Virenscan, AppLocker) und mit ihnen der Hinweis, dass während eines Vorfalls ein Virenscan lief |
| `Rueckblick` | Ereignisse der Tage vor der Messung | einmalig beim Start | der Abschnitt „Vor der Messung" |
| `Drucken` | Treiberliste, Zähler der Warteschlangen | die Treiberliste einmalig beim Start, die Zähler der Warteschlangen je regulärem Schnappschuss | Druckzustand, Treiberbezug bei Druckvorfällen |
| `Gegenstellen` | Verbindungsaufbau zu den konfigurierten Zielen | ein Verbindungsaufbau je Ziel und regulärem Schnappschuss | Erreichbarkeit und Antwortzeit der Ziele |
| `Zustand` | das Zustandsbild des Servers (`health.json`) | einmalig beim Start, vor dem ersten Messtakt; Ziel unter einer Minute, geht nicht in die Messwerte ein | `health.json`: die Zeile „Zustand des Servers", ihre Bereichsansichten, der Reiter „Zustand" und der Hinweis „Dazu im Zustandsbild" bei Vorfällen |

Regeln:

- **Basis:** CPU, Wartezeit der VM, Arbeitsspeicher, Datenträger gesamt, Netzwerk, Sitzungen und die
  Eingabeverzögerung je Sitzung laufen immer und lassen sich nicht abschalten. Ohne sie werden keine Vorfälle erkannt,
  und sie sind der billigste Teil. Die Eingabeverzögerung je Sitzung gehört dazu, weil sie das Signal dafür ist, was
  Benutzer spüren.
- **Vorhandene Schalter:** `-NoCitrix` entspricht `-Skip Citrix`, `-EventLookbackDays 0` entspricht
  `-Skip Rueckblick`. Beide bleiben gültig, auch zusammen mit `-Skip`; was eine der beiden Schreibweisen weglässt,
  bleibt weggelassen (`-EventLookbackDays 7 -Skip Rueckblick` liest keinen Rückblick).
- **Werte:** Groß- und Kleinschreibung ist egal, doppelte Werte zählen einmal. Ein unbekannter Wert bricht den Start
  mit einer Meldung ab, die die gültigen Werte nennt; ebenso ein Kategoriename als `-OutputPath`, den ein Leerzeichen
  statt eines Kommas dorthin bringt (`-Skip Prozesse Rueckblick`; ein Ordner dieses Namens geht als `.\Rueckblick`).
- **`Zustand`** lässt das Zustandsbild weg, das der Collector beim Start einmal liest (`health.json`). Der Bericht
  hat dann keine Zeile „Zustand des Servers", keine Bereichsansichten und keinen Reiter „Zustand" mit Prüfungen;
  an ihrer Stelle steht „nicht gelesen" (das Zustandsbild wird gelesen, nicht gemessen). Der Bericht nennt es im Kopf
  unter „Weggelassen (-Skip): Zustandsbild", und `meta.json` führt `Zustand` unter `Skip`. Zusammen mit `-HealthOnly` ist `-Skip Zustand`
  nicht erlaubt.
- **Beim Start** schreibt der Collector auf die Konsole, welche Kategorien er misst und welche nicht
  („Gemessen: Basis, …" und „Nicht gemessen (-Skip): …").
- **Kombinationen:** Der Collector lehnt keine ab; der Bericht benennt, was fehlt. `Rueckblick` und `Ereignisse` sind
  unabhängig voneinander. Ohne `Ereignisse` gibt es während der Messung keine Sitzungsereignisse (Anmelden, Trennen);
  die Sitzungsliste der Basis bleibt. Ohne `Drucken` bleiben Druckereignisse sichtbar, der Bezug zu Treibern fehlt.
- **Ohne `Prozesse`** lässt sich die Sitzung eines abgestürzten Prozesses nicht ermitteln. Schon ein einzelner Absturz
  oder Hänger bildet dann einen Vorfall, auch von Hintergrunddiensten. Abstürze derselben Anwendung, zwischen denen
  jeweils höchstens 30 Minuten liegen (`eventGroupMinutes` in `thresholds.json`, Standard 30), bilden zusammen einen
  Vorfall, ebenso ihre Hänger; ein solcher Vorfall trägt „Nicht geprüft: Zuordnung zu Benutzern und Sitzungen".
  `Prozesse` spart am meisten und macht zugleich die Vorfälle unerklärbar (siehe
  [Was bei welcher Stufe zu tun ist](#was-bei-welcher-stufe-zu-tun-ist)). Befehlszeilen (`-IncludeCommandLine`)
  zeichnet der Collector ohne `Prozesse` nicht auf; er sagt es beim Start, und `meta.json` vermerkt
  `IncludeCommandLine: false`.
- **`-Skip Ereignisse`** ist der Schalter, wenn das Lesen der Ereignisprotokolle die regulären Schnappschüsse
  langsam macht (siehe [Welche Last das bedeutet](#welche-last-das-bedeutet), Ereignisabfragen, und die Messdauer je
  Schnappschuss unter „Messqualität").

Im Bericht steht an jeder Stelle, die von einer weggelassenen Kategorie abhängt, „nicht gemessen" mit dem Grund
(siehe [Der Bericht](#der-bericht)).

### 2. Auswerten (am besten auf einem anderen Rechner)

```powershell
.\src\New-WorkerPerfReport.ps1 -Path D:\WorkerPerf\VDA01_20260101-070000
# nur einen Ausschnitt bewerten:
.\src\New-WorkerPerfReport.ps1 -Path .\VDA01_20260101-070000 -From '2026-01-01 09:00' -To '2026-01-01 11:30'
# Meldung eines Benutzers: seine Vorfälle und die um die gemeldete Uhrzeit hervorheben
.\src\New-WorkerPerfReport.ps1 -Path .\VDA01_20260101-070000 -FocusUser 'CONTOSO\mmuster' -ReportedTime '2026-01-01 10:15'
# Benutzer und Clients im Bericht ersetzen:
.\src\New-WorkerPerfReport.ps1 -Path .\VDA01_20260101-070000 -Mask Personen
# auch Server, Freigaben, Domänen, Adressen und Drucker ersetzen, Bericht außerhalb des Aufzeichnungsordners ablegen:
.\src\New-WorkerPerfReport.ps1 -Path .\VDA01_20260101-070000 -Mask Alles -OutFile D:\Weitergabe\bericht.html
# dazu die Zuordnung der Ersatznamen zu den echten Namen behalten (nicht weitergeben):
.\src\New-WorkerPerfReport.ps1 -Path .\VDA01_20260101-070000 -Mask Alles -OutFile D:\Weitergabe\bericht.html -MaskMapFile D:\WorkerPerf\bericht.maskmap.json
```

Erzeugt `report.html` im Aufzeichnungsordner (oder `-OutFile`). Die Auswertung bewertet jede Messreihe
gegen die Schwellwerte, fasst die Befunde zu Vorfällen zusammen (Engpass auf dem Server, Verzögerung
ohne Engpass, Umfeld, Dauerzustand), nennt Betroffene und Verursacher im Klartext und stellt alle
Messwerte dem Soll gegenüber. Aus den Ereignissen bildet sie Vorfälle aus Ereignissen und gleicht sie mit der
Messung ab (siehe [Vorfälle aus Ereignissen](#vorfälle-aus-ereignissen)). Findet sie nichts, sagt der Bericht das
ausdrücklich. Zu jedem Vorfall stellt sie aus dem Katalog `src\guidance.de.json` die Anleitung zusammen, ordnet die
Vorfälle, bildet das Lagebild und schreibt die Texte zum Kopieren (siehe [Der Bericht](#der-bericht)). Die Seite
zeigt nur, was die Auswertung so vorbereitet hat.

**Uhrzeiten:** `-From`, `-To` und `-ReportedTime` sind Ortszeit des gemessenen Servers – dieselbe Zeit, die der
Bericht überall anzeigt –, auch wenn der auswertende Rechner in einer anderen Zeitzone steht.

**Wo auswerten:** Lange Aufzeichnungen besser auf einem anderen Rechner als dem gemessenen Server auswerten. Die
Auswertung belegt einen Kern und für acht simulierte Stunden rund 600 MB Arbeitsspeicher (gemessen unter
PowerShell 7); unter Windows PowerShell 5.1 kann sie dafür eine Minute oder länger brauchen.

| Parameter | Bedeutung |
|---|---|
| `-Path` | Aufzeichnungsordner, oder ein Ordner mit mehreren Aufzeichnungen; siehe [Mehrere Aufzeichnungen vergleichen](#mehrere-aufzeichnungen-vergleichen) |
| `-OutFile` | Zieldatei, Standard `<Path>\report.html` |
| `-From`, `-To` | nur Messungen in diesem Zeitraum bewerten, als Ortszeit des gemessenen Servers; liegt der Zeitraum außerhalb der Aufzeichnung, nennt die Meldung deren Zeitraum |
| `-ThresholdFile` | Schwellwerte, Standard `thresholds.json` neben dem Skript |
| `-RoleFile` | Rollen (Hauptanwendung, Sicherheit, Profil, Citrix, System, Drucken), Standard `roles.json` neben dem Skript |
| `-GuidanceFile` | Katalog der Anleitung (Situationen, Prüfschritte, Vorschläge, Texte des Berichts), Standard `guidance.de.json` neben dem Skript; siehe [Der Katalog der Anleitung](#der-katalog-der-anleitung) |
| `-SizingFile` | Katalog der Größe des Servers (Klassen der Einordnung, ihre Schwellen und Quellen), Standard `sizing.de.json` neben dem Skript; siehe [Größe des Servers](#größe-des-servers) |
| `-AppsFile` | Liste der Standardanwendungen mit den Namen ihrer Prozesse und den Proben des Zustandsbilds (für die Bedingungen `app.<Anwendung>` des Katalogs der Anleitung und den Bereich „Anwendungen“ des Zustandsbilds), Standard `apps.json` neben dem Skript; siehe [Die Anwendungsliste](#die-anwendungsliste-appsjson) |
| `-HealthFile` | Katalog des Zustandsbilds (Bereiche, Schwellen, Prüfungen, Texte), Standard `health.de.json` neben dem Skript; siehe [Der Katalog des Zustandsbilds](#der-katalog-des-zustandsbilds-healthdejson) |
| `-FocusUser` | gemeldeter Benutzer als `Benutzer` oder `Domäne\Benutzer` (Groß-/Kleinschreibung egal); unbekannte Namen brechen nicht ab |
| `-ReportedTime` | gemeldete Uhrzeit in der Ortszeit des gemessenen Servers; Vorfälle bis 15 Minuten davor oder danach werden hervorgehoben. Liegt sie vor Beginn der Messung, nennt der Block „Vor der Messung" die Ereignisse bis 15 Minuten um diese Uhrzeit |
| `-TopProcesses` | Zahl der Einzelprozesse je Rangliste (CPU-Zeit, Spitzenspeicher), Standard 150 |
| `-Mask` | Namen im Bericht ersetzen: `Personen` (Benutzer und Clients) oder `Alles` (auch Server, Freigaben, Domänen, Adressen, Drucker); siehe [Bericht maskiert weitergeben](#bericht-maskiert-weitergeben) |
| `-MaskMapFile` | nur mit `-Mask`: schreibt die Zuordnung der Ersatznamen zu den echten Namen in diese Datei; ohne den Parameter entsteht keine solche Datei |

Schwellwerte, Rollen, die Liste der Ereignisse (`events.json`), der Katalog der Anleitung (`guidance.de.json`) und
die Liste der Standardanwendungen (`apps.json`) werden erst bei der Auswertung gelesen. Eine Messung lässt sich
deshalb jederzeit mit geänderten Dateien neu auswerten, etwa nachdem die Prozessnamen der Hauptanwendung in
`roles.json` eingetragen sind. Katalog und Anwendungsliste prüft die Auswertung, bevor sie die Aufzeichnung liest;
ein Fehler bricht mit einer Meldung ab, die Eintrag und Feld nennt.

### Mehrere Aufzeichnungen vergleichen

Dasselbe Skript, nur ein anderer Ordner: Liegen darin mehrere Aufzeichnungen (direkt oder eine Ebene tiefer), entsteht ein
gemeinsamer Bericht `report.html` in diesem Ordner. Liegt nur eine darin, entsteht ihr Bericht wie gewohnt.

```powershell
.\src\New-WorkerPerfReport.ps1 -Path D:\WorkerPerf\Montag
```

Die Messungen startet man auf jedem Server wie gewohnt von Hand und kopiert die Ordner danach zusammen. Ob es **ein** Server
oder **mehrere** sind, erkennt das Skript am Computernamen in `meta.json`; der Name des Ordners spielt keine Rolle.

| Im Ordner | Bericht | Betrachteter Zeitraum |
|---|---|---|
| mehrere Server | „Vergleich“, eine Zeile je Server | nur die Zeit, die auf **allen** Servern gemessen ist; der Rest wird verworfen |
| ein Server, mehrere Aufzeichnungen | „Verlauf“, eine Zeile je Tag, gleiche Uhrzeiten untereinander | alles, was gemessen ist |

Der Bericht sucht, was die Vorfälle verbindet, und ordnet es nach Sicherheit:

- **A, gleichzeitig:** Vorfälle auf mehreren Servern, die sich überlappen oder höchstens 30 Sekunden auseinanderliegen.
- **B, zu anderer Zeit wieder:** dasselbe Merkmal zu mindestens zwei Zeitpunkten, dazu ein Rhythmus, wenn einer passt (volle
  Stunde, gleicher Abstand, täglich zur selben Uhrzeit, von Server zu Server).
- **C, Dauerzustand** auf mehreren Servern oder in mehreren Teilen des Verlaufs.

| Sicherheit | Bedeutung |
|---|---|
| belegt | dasselbe Ziel (Freigabe, Gegenstelle) war mehrfach über der Schwelle |
| wahrscheinlich | gleiches Muster, etwa derselbe Absturz oder derselbe Treiber; die gemeinsame Ursache selbst ist nicht gemessen |
| möglich | nur zeitgleich, oder nur dasselbe Programm als Hauptverursacher |

Zu jedem Zusammenhang stehen Zeiten, Server, Werte, ein erster Prüfschritt und die Server, die **nicht** betroffen waren; hat ein
Server den Wert nicht gemessen, steht dort „nicht gemessen“. Vorfälle ohne Zusammenhang stehen für sich: Ihre Ursache liegt eher
auf diesem einen Server.

- **Uhren:** Verglichen werden die Zeitstempel der Server in UTC. Ob die Uhren gleich gehen, prüft das Skript nicht; war der
  Windows-Zeitdienst eines Servers beendet, weist der Bericht darauf hin.
- **Kein gemeinsamer Zeitraum:** Das Skript bricht ab und nennt den Zeitraum jedes Servers. Unter 10 Minuten warnt der Bericht.
- **Ausgelassen** und genannt werden Schnellläufe und beschädigte Aufzeichnungen sowie kurze Abschnitte, die sich nicht auf
  jedem Server auswerten lassen.
- `-From` und `-To` begrenzen den Zeitraum weiter; `-Mask`, `-MaskMapFile` und die Dateien für Schwellen und Kataloge gelten wie
  gewohnt. `-FocusUser`, `-ReportedTime` und `-TopProcesses` gelten nur für eine einzelne Aufzeichnung.
- **Einzelheiten** (Kurven, Sitzungen, Prozesse) zeigt weiter der Einzelbericht; sein Befehl steht je Aufzeichnung auf der Seite.
- **Dauer:** etwa so lange wie die Einzelberichte zusammen. Die Werte für Abstand, Lücke und Rhythmus stehen im Block `group` der
  `thresholds.json`, die Texte in `compare.de.json`.

### Bericht maskiert weitergeben

Soll ein Bericht an jemanden gehen, der die Namen nicht sehen soll (zum Beispiel an einen Dienstleister), ersetzt
die Auswertung mit `-Mask` bestimmte Arten von Namen durch Ersatznamen. Es gibt zwei Stufen:

- `-Mask Personen` ersetzt die Namen von Benutzern und Clients, auch in Pfaden und Sitzungsnamen, und die
  Konten-SIDs.
- `-Mask Alles` ersetzt zusätzlich die Namen von Servern, Freigaben, Domänen, Adressen und Druckern.

Andere Namen und Angaben bleiben stehen (siehe Tabelle und „Grenzen" weiter unten).

| | `-Mask Personen` | `-Mask Alles` |
|---|---|---|
| Benutzernamen | Benutzer 01, 02 … | ebenso |
| Clientnamen | Client 01, 02 … | ebenso |
| Benutzer in Pfaden und Instanznamen (Profilordner, Containerpfade, Sitzungsnamen) | ersetzt | ebenso |
| Konten-SIDs | ersetzt | ebenso |
| Server- und Computernamen, auch der gemessene Server selbst | bleiben | Server 01, 02 … |
| Freigaben | bleiben | Freigabe 01, 02 … |
| Domänen | bleiben | Domäne 01 … |
| IP-Adressen | bleiben | Adresse 01 … |
| Namen von Druckern und Warteschlangen | bleiben | Drucker 01 … |
| Anwendungs-, Prozess-, Dienst-, Treiber- und Druckermodellnamen | bleiben | bleiben |
| Meldungstext von Ereignissen | entfällt; Art und Quelle bleiben | ebenso |
| Befehlszeilen, falls aufgezeichnet | entfallen | entfallen |

Ein maskierter Bericht nennt die Stufe oben auf der Seite, unter der Überschrift, zum Beispiel „Maskiert: alle Namen
(Benutzer, Clients, Server, Freigaben, Domänen, Adressen, Drucker ersetzt)". Der Hinweis erscheint auch im Ausdruck.
Fehlt er, ist der Bericht nicht maskiert.

**So wird ersetzt:**

- Derselbe Name hat überall im Bericht denselben Ersatznamen. Ersetzt werden nur ganze Namen, ohne Rücksicht auf
  Groß- und Kleinschreibung.
- Alle Berichte einer Aufzeichnung verwenden dieselben Ersatznamen: der ganze Bericht ebenso wie Ausschnitte mit
  `-From` und `-To`. Für eine andere Aufzeichnung gelten andere Ersatznamen.
- Ein Ordnername unter `<Laufwerk>:\Users\` gilt als Benutzername, auf jedem Laufwerk und auch für Konten ohne
  Sitzung in der Messung. Legt Windows einen zweiten Ordner für denselben Benutzer an (`name.DOMÄNE`,
  `name.DOMÄNE.001` oder `name.001`), gehört er zum Benutzer `name` und erhält dessen Ersatznamen; der Zusatz bleibt
  bei `-Mask Personen` stehen, bei `-Mask Alles` wird die Domäne darin ersetzt. Keine Benutzer sind die Ordner von
  Windows selbst (`Public`, `Default`, `Default User`, `All Users`), das vorübergehende Profil (`TEMP`,
  `TEMP.<Domäne>`), die Konten der Einrichtung (`defaultuser0` …), die Ordner von IIS-Anwendungspools
  (`DefaultAppPool`, `.NET v4.5` …) und Konten, die keine Person sind (`SYSTEM` und die anderen Konten aus
  `events.json`).
- Ein vollständiger Hostname wie `fs01.sim.local` und sein erster Teil `fs01` sind derselbe Server und erhalten bei
  `-Mask Alles` denselben Ersatznamen; der Rest (`sim.local`) gilt als Domäne. Ausgenommen ist ein erster Teil, der
  ein Wort des Berichts ist (etwa `proxy`) oder schon als Name anderer Art vorkommt (etwa als Domäne).
- Die Bezeichnungen, die Sie selbst vergeben (die Namen und Rollen der Gegenstellen in `endpoints.json`, die
  Bezeichnungen der Rollen in `roles.json`), schützen keinen Server, keine Freigabe, Domäne, Adresse und keinen
  Drucker: bei `-Mask Alles` wird ein solcher Name darin überall ersetzt, wo er nicht an Buchstaben oder Ziffern
  grenzt. Aus „Dateiserver fs01", „Dateiserver-fs01", „fs01 (Dateiserver)" und „FS01/Profile" wird jeweils
  „Server 02"; heißt der Host `oracle.sim.local`, wird aus „Oracle-Listener" „Server 03-Listener". Einen Benutzer-
  oder Clientnamen ersetzen sie nur, wo er darin als eigenes Wort steht; ein Benutzer `oracle` bleibt in
  „Oracle-Listener" stehen.
- Ein Personenname geht einem Produktnamen vor. Heißt ein Benutzer wie ein Programm, ein Dienst oder ein Hersteller
  (zum Beispiel `hp`), wird dieses Wort dort ersetzt, wo es allein steht. Mehrteilige Produktnamen, etwa der Name
  eines Druckertreibers, bleiben stehen.
- Meldungstexte von Ereignissen, Befehlszeilen und die Fehlermeldungen fehlgeschlagener Abfragen entfallen im
  maskierten Bericht. Sie können Namen enthalten, die die Auswertung nicht kennt. Art und Quelle der Ereignisse
  bleiben; wo sonst die Meldung stünde, steht „Meldung entfernt (maskiert)".
- Ein mit `-FocusUser` gemeldeter Benutzer, den die Aufzeichnung nicht kennt (Tippfehler, andere Schreibweise, ein
  anderer Server), erscheint im maskierten Bericht als „(Name entfernt)". Ein gefundener Benutzer erhält seinen
  Ersatznamen.
- Die Aufzeichnung selbst wird nie verändert und enthält immer die echten Namen. Die Maskierung betrifft nur den
  Bericht. Aus derselben Aufzeichnung lässt sich jederzeit auch ein Bericht ohne Maskierung erstellen.
- Die Anleitung, das Lagebild und die Texte zum Kopieren entstehen vor der Maskierung und werden mit den übrigen
  Daten des Berichts maskiert. Ein maskierter Bericht hat deshalb keinen Schalter „ohne Namen". Ein Bericht ohne
  `-Mask` bietet jeden Text zum Kopieren zusätzlich ohne Namen an: mit den Ersatznamen der Stufe `Alles`, also
  denselben wie ein Bericht derselben Aufzeichnung mit `-Mask Alles`, mit denselben Grenzen (siehe
  [Kopieren](#kopieren)). Dafür liest die Auswertung die Namen der ganzen Aufzeichnung ein zweites Mal aus deren
  Dateien, wie es `-Mask Alles` tut. Das kostet etwa eine Sekunde je Stunde Aufzeichnung (gemessen mit PowerShell 7:
  rund 7 Sekunden für eine simulierte Aufzeichnung über acht Stunden; Windows PowerShell 5.1 braucht länger). Aus den
  schon geladenen Messwerten lassen sich die Namen nicht gewinnen, ohne die Ersatznamen zu ändern: Diese halten nur den
  gewählten Ausschnitt (`-From`, `-To`) und je Sitzung einen Client, die Ersatznamen gelten aber für die ganze
  Aufzeichnung.

**Wohin mit den Dateien:**

- Bei `-Mask Alles` immer `-OutFile` angeben und eine Datei außerhalb des Aufzeichnungsordners wählen. Der Grund:
  Ohne `-OutFile` landet der Bericht im Aufzeichnungsordner. Dessen Name enthält den Namen des Servers, und die
  Konsole zeigt diesen Pfad an. Auch der Dateiname selbst darf den Server nicht nennen; sonst bricht die Auswertung
  mit einer Meldung ab.
- Die Ordner für `-OutFile` und `-MaskMapFile` müssen schon vorhanden sein; die Auswertung legt sie nicht an und
  bricht vor der Auswertung mit einer Meldung ab, wenn einer fehlt. `-MaskMapFile` darf keine vorhandene Datei im
  Aufzeichnungsordner nennen: die Aufzeichnung wird nie verändert.
- `-MaskMapFile` schreibt eine Zuordnungsdatei: welcher Ersatzname zu welchem echten Namen gehört. Damit lassen sich
  Rückfragen zum Bericht beantworten („Wer ist Benutzer 07?"). Die Datei enthält die echten Namen. Sie gehört nicht
  zum weitergegebenen Bericht: getrennt aufbewahren und nicht weitergeben. Sie entsteht nur, wenn der Parameter
  angegeben ist. Git schließt Dateien `*.maskmap.json` aus.

**Grenzen:**

- Ein Name in einem Feld, das die Auswertung nicht als Namen kennt, bleibt stehen. Deshalb entfallen Meldungstexte
  und Befehlszeilen ganz.
- Heißt ein Benutzer (bei `-Mask Alles` auch ein Server, eine Freigabe oder ein Drucker) wie ein Wort, das der Bericht
  selbst verwendet, etwa `soll`, `zeit`, `ms` oder `hp`, wird dieses Wort überall ersetzt, auch in den Sätzen des
  Berichts: aus „Soll unter 75 %" wird „Benutzer 15 unter 75 %". Solche Sätze sind entstellt, und wer den Wortlaut
  des Berichts kennt, kann den Namen erraten. Einheiten (`ms`, `%`) und Verweise auf Dokumentation bleiben stehen.
  Die Auswertung nennt dann auf der Konsole die betroffenen Ersatznamen, nie die echten Namen, zum Beispiel
  „Hinweis: 2 Namen gleichen Woertern des Berichts (Benutzer 01, Benutzer 15) …"; diese Stellen besonders sorgfältig
  durchsehen. Ebenso wird bei `-Mask Alles` eine Warteschlange, die genau wie ihr Druckertreiber heißt (so legt
  Windows sie an), auch in der Liste der Treiber ersetzt.
- Bei `-Mask Alles` wird ein maskierter Bericht schwer lesbar, wenn ein Server wie eine Anwendung oder wie ein
  gängiges Wort heißt (auch der erste Teil eines Hostnamens wie `mail`, `print`, `time`, `www`): Rollenbezeichnungen,
  Programmordner und solche Wörter werden dann zu „Server NN" oder entstellt, und aus dem Zusammenhang lässt sich der
  Name erraten.
- Ein Benutzer- oder Clientname, der in einer eigenen Bezeichnung nur Teil eines längeren Wortes ist, bleibt dort
  stehen: in „Oracle-Listener" ein Benutzer `oracle`. Heißen ein Benutzer und ein Server gleich, gilt der Name als
  Benutzer.
- Benutzer ohne Sitzung in der Messung erkennt die Auswertung nur in Ordnern unter `<Laufwerk>:\Users\`, in Pfaden
  der Citrix-Profilverwaltung (`…_UPM_local`), in FSLogix-Ordnern (`<SID>_<Name>`, `<Name>_<SID>`), in
  ICA-Sitzungsnamen und in den Konten der Ereignisse. In anderen Pfaden bleibt ihr Name stehen, etwa im
  Basisordner auf einer Freigabe (`\\fs01\home$\petra.klein\…`) oder in einem Gerätepfad.
- Eine IP-Adresse wird nur ersetzt, wenn sie als Host vorkommt (Gegenstelle, Verbindungsprobe, Dateiserver,
  UNC-Pfad) oder in einem Text der Aufzeichnung selbst. Steht sie nur in einem Pfad oder in einem Text des
  Berichts, bleibt sie stehen: dort lässt sie sich nicht sicher von einer Versionsnummer wie `8.2.0.114`
  unterscheiden. Eine IPv6-Adresse als Host wird als Server ersetzt („Server 03"), nicht als „Adresse".
- Andere Texte Ihrer eigenen Konfiguration, etwa die Hinweise in `thresholds.json`, sind keine Namen und bleiben,
  wie sie geschrieben sind; ein Name darin wird nur ersetzt, wenn er auch in der Aufzeichnung vorkommt.
- Ein Name, der mit dem türkischen großen I mit Punkt (`İ`) geschrieben ist, gilt nicht als derselbe Name wie seine
  Schreibweise mit kleinem `i`; die zweite Schreibweise bleibt dann stehen. Das betrifft nur Umgebungen, in denen
  solche Namen vorkommen.
- Aus dem Zusammenhang kann eine Person erkennbar bleiben, etwa als einziger Benutzer einer Anwendung oder durch die
  Uhrzeit ihrer Anmeldung.
- Deshalb den maskierten Bericht vor der Weitergabe einmal durchsehen.

Das Quellen-Prüfskript maskiert sein Ergebnis weiterhin immer, unabhängig von `-Mask`, und auf eigene Weise: mit
Platzhaltern wie `<user>` und `<server>` statt nummerierter Ersatznamen (siehe
[docs/vda-probe/README.md](docs/vda-probe/README.md#ergebnis-zurückgeben)). Der [Demo-Bericht](#demo-bericht) ist
nicht maskiert; er enthält nur die erfundenen Namen der Simulation.

### Ohne VDA ausprobieren

```powershell
$run = .\src\Start-WorkerPerfCapture.ps1 -Simulate -DurationMinutes 60 -OutputPath .\demo
.\src\New-WorkerPerfReport.ps1 -Path $run
```

Die Simulation legt zusätzlich `expected.json` ab: die Vorfälle und Muster, die die Auswertung finden soll. Sie liefert
auch ein erfundenes Zustandsbild mit mehreren auffälligen Werten. Den Zustandsbericht ohne Messung gibt es ebenfalls
ohne Server: `.\src\Start-WorkerPerfCapture.ps1 -Simulate -HealthOnly -OutputPath .\demo`.

## Zustandsbild

Die Messung zeigt, was während eines Vorfalls geschieht. Dauerzustände wie ein unübersichtlicher Treiberbestand,
doppelt prüfende Schutzprodukte oder eine knappe Größe erkennt man auch ohne Vorfall. Das Zustandsbild liest solche
Zustände **einmal beim Start** (vor dem ersten Messtakt, Ziel: zusammen unter einer Minute; Zeitgrenzen im Code: 10 Sekunden je
Bereich und 60 Sekunden insgesamt, auf einem echten Server noch nicht gemessen), speichert sie als Fakten in `health.json` und bewertet sie erst bei der
Auswertung gegen den Katalog `src/health.de.json`. Eine ältere Aufzeichnung lässt sich deshalb mit einem verbesserten
Katalog neu auswerten. Das Zustandsbild gehört zu jeder Messung, solange sie nicht mit `-Skip Zustand` läuft; als
Schnelllauf (`-HealthOnly`) entsteht es ohne Messung.

**Stand:** Das Lesen unter Windows ist auf einem echten Server gelaufen (zwei Läufe); die Texte der siebzehn Prüfungen,
die dort „Prüfen“ oder „Handeln“ ergaben, sind danach überarbeitet. Welche Werte sich auf einem anderen Server mit den
vorhandenen Rechten lesen lassen, zeigt dort der erste Lauf (siehe [Offene Punkte](#offene-punkte)).

### Was gelesen wird, und was nicht

Das Zustandsbild hat elf Bereiche, in dieser Reihenfolge:

| Bereich | Was gelesen wird |
|---|---|
| Größe und Reserve | Prozessoren, Arbeitsspeicher, Auslagerungsdatei, zugesagter Speicher, Zahl der Benutzersitzungen; VMware Tools sowie Netzwerk- und Speicheradapter der VM |
| Betrieb | letzter Start, Merker für einen ausstehenden Neustart, Datum des letzten installierten Updates, aktiver Energiesparplan, Belegung der Laufwerke |
| Sitzungen | Sitzungen mit Zustand und Trennzeitpunkt, Richtlinien für Zeitlimits bei Leerlauf und Trennung, lokale Profile ohne angemeldeten Benutzer |
| Citrix VDA | installierte Version, Dienste (auch der Agent von Workspace Environment Management), Registrierung am Controller, Transportart der Sitzungen, druckbezogene Citrix-Richtlinien |
| Profilverwaltung | Version, Einstellungen aus Richtlinie und Registrierung, eingebundene Container mit Größe, Belegung und Obergrenze, Zahl der Container je Benutzer |
| Drucken | Treiberliste aus der Aufzeichnung (Typ, Hersteller, wirksame Isolierung), Isolierungsrichtlinie, Universaltreiber, Zahl der Warteschlangen, Zustand des Betriebsprotokolls des Druckdienstes, der Client des Zuordnungswerkzeugs für Drucker (PrinTaurus SmartSpread) |
| Sicherheitsprodukte | Status und Ausschlüsse von Microsoft Defender, geladene Filtertreiber, erkannte Produkte aus der Rollenliste (`src/roles.json`), Umfang der AppLocker-Regeln |
| Netz und Dateiserver | SMB-Einstellungen des Servers, bestehende SMB-Verbindungen mit Protokollstand, Signierung und Verschlüsselung, DNS-Server, Netzwerkadapter, Zeitquelle |
| Ereignisbild | Zählungen aus dem Rückblick (Abstürze, Hänger, Dienst-, Datenträger-, Druck- und Dateiserver-Ereignisse je Tag), Größe und ältester Eintrag je Protokoll |
| Wartung in der Arbeitszeit | geplante Aufgaben mit Zeitplan, Zeitpläne für Scans und Updates, Zustand des Suchdienstes |
| Anwendungen | je Anwendung der Anwendungsliste (zum Start Microsoft Edge, Microsoft Office und Microsoft Teams): installierte Version, maschinenweite Richtlinien und Einstellungen, zugehörige Dienste und geplante Aufgaben |

**Der Collector liest nur.** Beim Lesen wird nichts geändert, gestartet, beendet oder angesprochen: kein Dienst, kein
externes Programm, kein Cmdlet eines Fachmoduls, keine Verbindung zu einem anderen Rechner. Gelesen wird über lokale
CIM-Abfragen, die Registrierung (nur lesend, nur `HKLM`), die Ereignisprotokolle, Dateiversionen und die lokale
Aufgabenplanung. **Nicht gelesen werden:** Inhalte von Benutzerdateien, Postfächern und Profilen; Kennwörter,
Schlüssel, Zertifikate; Dienstkonten; Befehlszeilen von Prozessen; nichts aus dem Active Directory und nichts von
anderen Servern. Auch **nichts je Benutzer**: weder Einstellungen unter `HKCU` noch geladene Benutzerzweige. Ein
Listener, dessen Zeitlimits je Benutzer gelten, erscheint deshalb mit dem Vermerk, dass diese Einstellungen der
Benutzerkonten nicht gelesen werden. Vorausgesetzt werden Administratorrechte wie für die Messung; ohne sie sind
einzelne Prüfungen „nicht prüfbar".

Jeder Bereich wird für sich gelesen; scheitert einer oder überschreitet er sein Zeitlimit, bleiben die anderen
unberührt, und `health.json` nennt den Grund. `health.json` enthält Fakten und Zustände, keine Einstufung, keine
Schwelle und keinen deutschen Text.

### Zielumgebung und was daraus folgt

Der Katalog geht von **nicht persistenten Servern aus, die über Machine Creation Services (MCS) bereitgestellt werden
und mehrere Sitzungen tragen** (Multi-Session). Was auf einem solchen Server selbst geändert wird, geht beim nächsten
Neustart verloren. Daraus folgt:

- Die Vorschläge zum Vorgehen nennen das **Master-Image** oder die **Richtlinie** als Ort einer Änderung, nie den
  einzelnen Server. Empfehlungen, die nur für Provisioning Services, persistente Maschinen oder Single-Session-Desktops
  gelten, stehen nicht im Katalog.
- **Ereignisprotokolle reichen nur bis zum letzten Start des Servers** und mit ihnen das Ereignisbild. Der Bericht nennt
  dazu den Zeitpunkt: „Die gelesenen Ereignisprotokolle reichen bis … zurück; letzter Start des Servers: …". Auch der
  Stand der Updates ist der Stand des Abbilds.
- Der Katalog bleibt allgemein formuliert („bei nicht persistenten Servern im Master-Image") und nennt keine Systeme
  des Auftraggebers.

### Die Anwendungsliste (`apps.json`)

Der Bereich „Anwendungen“ wächst, **ohne dass Code geändert wird**. Die Datei `src/apps.json` beschreibt je Anwendung:

| Feld | Bedeutung |
|---|---|
| `key` | Kennung aus Buchstaben und Ziffern, einmalig; der Katalog verweist mit ihr auf die Anwendung |
| `label` | Bezeichnung im Bericht |
| `processes` | Namen der Prozesse; der Bericht wählt damit bei einem Vorfall die Anleitung zur verursachenden Anwendung (Bedingung `app.<Kennung>`) |
| `installed` | Probe, an der sich erkennen lässt, ob die Anwendung installiert ist; ohne sie liest das Zustandsbild die Anwendung nicht |
| `probes` | die Werte, die das Zustandsbild für sie liest; je Probe `id` (Buchstaben und Ziffern, mit Kleinbuchstaben beginnend), `label`, `kind` und die Angaben der Leseart |

Eine Probe nutzt eine von **fünf festen Lesearten**; andere gibt es nicht, und nichts aus der Datei wird ausgeführt:

| `kind` | liest (`read`) | Angaben |
|---|---|---|
| `registryValue` | den Wert oder sein Vorhandensein | `path` unter `HKLM\`, `name`, `names` (`true`, wenn der Wert Text des Servers tragen kann) |
| `registryKey` | Vorhandensein (`exists`), Zahl der Werte (`valueCount`) oder der Unterschlüssel (`subKeyCount`) | `path` unter `HKLM\` |
| `service` | Zustand (`state`), Startart (`startMode`) oder Vorhandensein | `name` oder `displayName` |
| `scheduledTask` | Vorhandensein, Aktivierung (`enabled`), letzte oder nächste Ausführung (`lastRun`, `nextRun`) | `path` der Aufgabe, mit `\` beginnend |
| `file` | Vorhandensein oder Version (`version`) | lokaler Pfad; in genau einem Ordnernamen darf ein `*` stehen (das neue Teams liegt in einem Ordner, dessen Name die Version enthält) |

Ein Wert aus einer Quelle, die Microsoft oder der Hersteller nicht dokumentiert, trägt `"documented": false`: er
erscheint als Rohwert im Bericht, und keine Prüfung des Katalogs darf auf ihm beruhen.

**Eine Anwendung ergänzen:** erstens einen Eintrag in `src/apps.json` (oder in einer eigenen Datei, die `-AppsFile` an
beiden Skripten nennt), zweitens Prüfungen im Katalog `src/health.de.json` (oder `-HealthFile`), die die Werte der
Anwendung als `apps.<Kennung>.<id>` verwenden. Code ändert sich dabei nicht. Eine fehlerhafte Datei lehnt der
Collector beim Start und die Auswertung vor dem Lesen der Aufzeichnung ab; die Meldung nennt Anwendung, Probe und Feld.
Eine Anwendung, die nicht installiert ist, steht im Bereich als „nicht installiert", ihre Prüfungen haben das Ergebnis
„Trifft nicht zu", und sie zählt nicht in die Einstufung.

Der Collector legt eine Kopie der Liste in den Aufzeichnungsordner; gelesen wird bei der Auswertung die Datei aus
`-AppsFile` oder `apps.json` neben dem Skript. Die Texte der Datei (Bezeichnungen, Pfade ergänzter Anwendungen) sind
Konfiguration des Auftraggebers: in einem maskierten Bericht zählen sie als verfasster Text und werden nicht auf Namen
geprüft. Wer einen Server- oder Firmennamen in eine Bezeichnung oder einen Pfad schreibt, findet ihn im maskierten
Bericht wieder.

### Der Katalog des Zustandsbilds (`health.de.json`)

Die Bewertung steht in `src/health.de.json`, nicht im Code. Eine eigene Fassung übergibt `-HealthFile` (nur die
Auswertung liest den Katalog). Je Prüfung enthält er:

- Bereich, Titel und die Werte aus `health.json`, die sie braucht;
- die Regeln für „Prüfen" und „Handeln", mit Schwellen als Zahlen;
- die Befundsätze mit eingesetzten Zahlen, „Was bedeutet das?" (zwei bis drei Sätze in einfacher Sprache) und „Was
  tun?" (Prüfschritte und übliche Abhilfen als Vorschläge, ohne kopierbare Befehle);
- die **Quelle** mit Hersteller, Titel, Adresse und Datum, und die **Art** der Prüfung;
- den Bezug zu Arten und Mustern von Vorfällen, zu denen die Prüfung passt.

**Schwellen** stehen im Abschnitt `thresholds` des Katalogs, je mit Wert, ausgeliefertem Wert, Einheit und Bezeichnung.
Ändert jemand einen Wert, vermerkt der Bericht das im Kopf: „Geänderte Schwellen: … (ausgeliefert …)". Die Zahl der
nicht prüfbaren Prüfungen steht dort ebenfalls. Die Auswertung prüft den Katalog gegen die Anwendungsliste, bevor sie
die Aufzeichnung liest; ein Eintrag, dem Quelle, Art oder Texte fehlen oder der einen unbekannten Wert verlangt, bricht
mit einer Meldung ab, die Prüfung und Feld nennt.

**Die drei Arten einer Prüfung.** Jede Prüfung nennt, worauf sie sich stützt; keine steht ohne Quelle da.

| Art | Bedeutung |
|---|---|
| **Empfehlung des Herstellers** | steht in der Dokumentation des Herstellers des Produkts (Microsoft, Citrix, VMware, …) |
| **Empfehlung aus der Praxis** | stammt aus einer der Quellen, die der Auftraggeber zugelassen hat (etwa das Base Image Script Framework BIS-F oder die Anleitungen auf carlstalhood.com); sie heißt nie „Empfehlung des Herstellers" |
| **Faustregel** | weder Hersteller noch Praxisquelle nennen eine Zahl; der Katalog setzt eine vorsichtige Schwelle und nennt den Beleg, auf den sie sich bezieht |

Widerspricht eine Praxisquelle dem Hersteller, gilt der Hersteller, und der Katalog nennt den Widerspruch. **Eine
Ausnahme hat der Auftraggeber festgelegt: der Energiesparplan.** Dort gilt die Empfehlung der Praxisquellen
(„Höchstleistung") vor der des Herstellers, weil sich die Praxisquellen ausdrücklich auf Citrix-Terminalserver und
Betriebserfahrung beziehen und die Herstellerdokumentation nicht. Der Katalog führt die Ausnahme im Teil `precedence`
mit dieser Begründung und nennt den Widerspruch weiter. Jede Quelle steht mit Datum in
[docs/guidance/quellen.md](docs/guidance/quellen.md); Empfehlungen ändern sich, der Katalog braucht gelegentlich eine
Durchsicht.

**Die Einstufungen** erscheinen als Symbol und Wort, nie nur als Farbe:

| Einstufung | Bedeutung |
|---|---|
| `● In Ordnung` | entspricht der Empfehlung |
| `▲ Prüfen` | weicht von einer Empfehlung ab oder überschreitet eine Faustregel |
| `◆ Handeln` | nur in zwei Fällen: eine **harte Grenze** ist erreicht (etwa ein fast volles Laufwerk oder ein fast voller Profilcontainer), oder ein **Dauerzustand trifft mit beobachteten Ereignissen zusammen** (etwa nicht isolierte Druckertreiber und Druckfehler im Rückblick) |
| `○ Nicht prüfbar` | ein Wert, den die Prüfung braucht, ließ sich nicht lesen; der Grund steht dabei: die Rechte fehlten, das Produkt ist nicht installiert, das Zeitlimit war erreicht, das Lesen ist gescheitert, der Wert ist nicht gesetzt, die Kategorie fehlt wegen `-Skip`, oder die Aufzeichnung enthält die Daten nicht |
| `– Trifft nicht zu` | die Prüfung gilt für diesen Server nicht (zum Beispiel die Anwendung ist nicht installiert); der Grund steht dabei, und die Prüfung zählt nicht |

Jeder Bereich trägt die Einstufung seiner auffälligsten Prüfung. „Nicht prüfbar" allein macht einen Bereich nicht
auffällig, wird aber gezählt und im Kopf genannt. Eine Gesamtnote oder Punktzahl gibt es nicht. Ist das Ereignisbild
nicht gelesen (`-Skip Rueckblick`, `-Skip Ereignisse`), sagt der Bericht bei den Prüfungen, die Ereignisse brauchen,
dass nicht geprüft ist, ob dazu Ereignisse vorliegen.

### Was der Bericht zeigt

- **„Zustand des Servers"** steht in der Liste unter den Vorfällen: eine Zusammenfassung („2 Bereiche zum Handeln, 4 zum
  Prüfen, 5 in Ordnung") und darunter die Bereiche mit Befund, je mit Einstufung und Zählung. Die Bereiche ohne Befund
  stehen zugeklappt darunter („5 Bereiche ohne Befund"). Zusammen sind es immer elf, in fester Reihenfolge.
- **Die Bereichsansicht** öffnet ein Klick auf einen Bereich, an der Stelle des gewählten Vorfalls. Sie zeigt die
  Prüfungen des Bereichs, die auffälligen zuerst; je Prüfung Befund, Einstufung, „Was bedeutet das?", „Was tun?" und
  Quelle mit Art und Datum. Auffällige und nicht prüfbare Prüfungen sind aufgeklappt, „In Ordnung" und „Trifft nicht zu"
  eingeklappt. Am Ende steht „Nicht abgedeckt": was der Bereich nicht liest. Die Adresse hält den Bereich fest
  (`#a=<Bereich>`); Esc und die Zurück-Taste schließen die Ansicht, und der Fokus kehrt zum Bereich in der Liste zurück.
  Nennt eine Adresse einen Vorfall und einen Bereich, öffnet sie den Vorfall.
- **„Schon geprüft"** beim gewählten Vorfall nennt Prüfschritte, die das Zustandsbild schon mit „In Ordnung" beantwortet
  hat (siehe [Der gewählte Vorfall](#der-gewählte-vorfall)).
- **„Dazu im Zustandsbild"** steht beim gewählten Vorfall zwischen „Was ist zu tun" und „Wer war betroffen". Der
  Abschnitt nennt die Prüfungen, deren Bezug zur Art oder zum Muster des Vorfalls passt und die nicht „In Ordnung"
  sind. Sie **können beitragen**; ein Beleg für die Ursache sind sie nie, und der Bericht nennt sie nicht so. Passt
  keine, entfällt der Abschnitt. „Im Zustandsbild öffnen" führt in die Bereichsansicht; die Zurück-Taste kehrt zum
  Vorfall zurück.
- **Der Reiter „Zustand"** unter „Alle Messwerte" listet alle Prüfungen in einer Tabelle (Bereich, Prüfung, Wert,
  Einstufung, Art, Quelle), filterbar nach Einstufung und Bereich, darunter „Gelesene Werte": die Rohwerte, auch
  solche ohne Prüfung im Katalog. Das Zustandsbild ist ein Stand zum Lesezeitpunkt und gilt **unabhängig vom gewählten
  Zeitraum**; der Reiter trägt den Vermerk „unabhängig vom gewählten Zeitraum".
- **Kopieren:** jede Prüfung und jeder Bereich hat den Knopf „Kopieren" mit dem Schalter „ohne Namen" (siehe
  [Kopieren](#kopieren)). Der Text nennt Server und Lesedatum, Befund, „Was bedeutet das?", die Schritte und die
  Quelle. Ohne Namen stehen die Ersatznamen der Stufe `-Mask Alles` darin, mit Namen die echten Namen aus
  `health.json`. Ein maskierter Bericht hat den Schalter nicht.
- **Der Kopf** nennt Lesezeitpunkt und Dauer des Zustandsbilds, geänderte Schwellen und die Zahl der nicht
  prüfbaren Prüfungen.
- **Ältere Aufzeichnungen:** Fehlt `health.json`, und nennt `Skip` die Kategorie nicht, heißt das „Zustandsbild nicht
  erfasst"; der Bericht meldet es weder als gemessen noch als weggelassen. Ist das Lesen beim Start gescheitert, sagt
  er das; ist die Datei nicht lesbar, steht „Zustandsbild nicht lesbar". Alles andere am Bericht bleibt wie gewohnt.
- **Weggelassen** (`-Skip Zustand`): an Stelle des Abschnitts und des Reiters steht „nicht gelesen", der Kopf nennt die
  Kategorie unter „Weggelassen (-Skip)".

### Zustandsbericht ohne Messung (Schnelllauf)

Der Schnelllauf liest nur das Zustandsbild, den Rückblick und die Treiberliste und beendet sich. Er misst nichts und
braucht deshalb nur die Zeit des Lesens.

```powershell
# auf dem Server, in einer administrativen Konsole
.\src\Start-WorkerPerfCapture.ps1 -HealthOnly -OutputPath D:\WorkerPerf
# danach wie gewohnt auswerten, am besten auf einem anderen Rechner
.\src\New-WorkerPerfReport.ps1 -Path D:\WorkerPerf\VDA01_20260101-070000
```

Es entsteht ein Aufzeichnungsordner ohne Messreihen: `health.json`, `events_before.csv`, `printdrivers.csv`,
`apps.json` und `meta.json` (`EndReason` ist `healthonly`). Die Konsole nennt Bereiche und Dauer („Zustandsbild: …");
ließ sich das Zustandsbild nicht lesen oder schreiben, sagt die letzte Zeile „Schnelllauf beendet ohne Zustandsbild".

- **Beim Schnelllauf gelten:** `-OutputPath`, `-AppsFile`, `-EventLookbackDays` und `-Skip`. Mit `-Skip Rueckblick` und
  `-Skip Drucken` wird der Lauf kürzer; die übrigen Kategorien werden angenommen und haben keine Wirkung.
  `-Simulate` ist ebenfalls möglich und verlangt keine Dauer.
- **Der Collector lehnt ab:** `-Skip Zustand` (der Schnelllauf besteht aus dem Zustandsbild) und die Parameter der
  Messung `-FastIntervalSeconds`, `-IntervalSeconds`, `-BurstIntervalSeconds`, `-BurstHoldSeconds`,
  `-DurationMinutes`, `-MaxSizeMB`, `-MaxCpuPct`, `-ThresholdFile`, `-EndpointFile`, `-IncludeCommandLine`, `-NoCitrix`
  und `-CitrixMetricFilter`.
- **Das Auswertungsskript lehnt bei einem Schnelllauf ab:** `-From`, `-To`, `-FocusUser`, `-ReportedTime` und
  `-TopProcesses`. Alle anderen Parameter gelten: `-OutFile`, `-ThresholdFile` (für die Einstellungen der Ereignisse
  und die Bezeichnungen der Quellen), `-RoleFile`, `-GuidanceFile`, `-AppsFile`, `-HealthFile`, `-Mask` und `-MaskMapFile`.
  `-Mask` wirkt wie bei jedem Bericht.

Der Bericht trägt im Kopf „Zustandsbericht ohne Messung" und zeigt links „Zustand des Servers" mit den
Bereichen und den **Rückblick** auf die Tage „vor dem Lesen" (mit dem Hinweis, wie weit die Protokolle reichen),
rechts den ersten Bereich mit Handlungsbedarf und unter „Alle Messwerte" nur die Reiter „Drucken", „Vor dem Lesen", „Zustand" und „Quellen". **Er lässt jeden Messteil weg:** Lagebild, Messübersicht,
Vorfälle der Messung, Diagramme, Kacheln und Tabellen der Messwerte, Zeitraumleiste, Sitzungen, Anwendungen, Prozesse,
Messqualität. Es steht nirgends „keine Vorfälle", weil nichts gemessen wurde.

### Maskierung des Zustandsbilds

`-Mask` wirkt auf das Zustandsbild wie auf die übrige Aufzeichnung. Die Namenssammlung liest `health.json` mit: Werte,
die Namen tragen (Pfade, Server, Freigaben, Konten), werden nach den Stufen `Personen` und `Alles` ersetzt, ebenso in
den Kopiertexten ohne Namen. Freier Text des Servers (Meldungen von Ausnahmen, Werte, die eine Probe mit `names: true`
liest) entfällt; der Hinweis zur Maskierung im Kopf des Berichts nennt das. Anwendungs-,
Dienst- und Produktnamen bleiben. Sonst gilt, was unter [Bericht maskiert weitergeben](#bericht-maskiert-weitergeben)
steht.

### Grenzen

- **Stand zum Startzeitpunkt:** Änderungen während der Messung sieht das Zustandsbild nicht.
- Es zeigt **Abweichungen von Empfehlungen, keine Ursachen**, und ist kein Sicherheits- oder Lizenzaudit und nicht
  vollständig. Jeder Bereich sagt unter „Nicht abgedeckt", was er nicht liest.
- Empfehlungen ändern sich; die Quellen tragen ein Datum, der Katalog braucht gelegentlich eine Durchsicht.
- Für Arctic Wolf Aurora und Nexus KIS wird nur geprüft, was allgemein lesbar ist: Vorhandensein, Dienste,
  Filtertreiber.
- **Ein Produkt der Rollenliste ohne Dienst und ohne Filtertreiber, etwa die Fachanwendung, erkennt das Zustandsbild
  nicht.** Es kann nur erkennen, was sich über Dienst oder Filtertreiber zeigt.
- Nur der Server selbst: Dateiserver, Controller, VMware-Host (Virtualisierungshost) und Netzwerk erscheinen nur aus
  seiner Sicht.
- Das Prüfskript `Test-WorkerPerfSources.ps1` bleibt unverändert.

## Größe des Servers

Zeigt der Bericht einen CPU- oder Arbeitsspeicher-Engpass, muss der Administrator entscheiden, woran es liegt: an einer
Anwendung, an einem einmaligen Vorgang, am VMware-Host, an der Leistung je Kern – oder ob der Server schlicht zu klein
ist. Die Antwort bestimmt, ob er Ressourcen ändert und welche. Mehr Kerne helfen nicht, wenn eine Anwendung nur einen
Kern nutzt; mehr vCPU helfen nicht, wenn der VMware-Host die Rechenzeit nicht liefert; mehr Arbeitsspeicher hilft nicht
gegen ein Speicherleck. Der Baustein liefert zweierlei:

1. **Einordnung je Vorfall** im normalen Bericht: jeder CPU- und Arbeitsspeicher-Vorfall bekommt eine Ursachenklasse,
   begründet mit Messwerten.
2. **Größenbericht** aus mehreren Aufzeichnungen desselben Servers (etwa fünf Arbeitstage): welche Ursache wiederkehrt,
   die typische Spitzenlast und je Ressource eine Empfehlung als Richtung mit einer **als Schätzung gekennzeichneten
   Hochrechnung**.

### Die Einordnung eines Vorfalls

Eine Klasse bekommen Vorfälle mit einem CPU- oder Arbeitsspeicher-Befund und Eingabeverzögerungen ohne Engpass (bei
ihnen kommen nur „VMware-Host“ und „Leistung je Kern“ in Frage). Ein Vorfall kann mehrere Klassen tragen. Sie stehen in
der Reihenfolge ihres Vorrangs; der VMware-Host steht vorn, weil er jede andere Empfehlung entwertet.

| | Klasse | Erkennbar an | Was hilft (Richtung) |
|---|---|---|---|
| 1 | VMware-Host | entzogene CPU-Zeit je vCPU über „auffällig“ (5 %) in mindestens drei Takten und mindestens 10 % der Takte des Vorfalls | VMware-Host prüfen lassen (CPU Ready, Co-Stop, Auslastung); keine zusätzlichen vCPU |
| 2 | Leistung je Kern | der Prozess mit der meisten CPU-Zeit läuft anhaltend auf etwa einem vollen logischen Prozessor, der stärkste Kern ist voll, die CPU insgesamt liegt unter „kritisch“; nicht bei breiter Last über dem Ziel (dann gilt „Kapazität“) | schnellere Kerne; Energiesparplan und Energierichtlinie des VMware-Hosts prüfen; mehr vCPU helfen dieser Anwendung nicht |
| 3 | Anwendung | eine Anwendung in **einer** Sitzung (oder ein Systemprozess) trägt mindestens 50 % der genutzten CPU | Anwendung, Aufgabe oder Benutzer klären; keine Größenänderung |
| 4 | Einmalig | der Hauptverursacher ist ein Virenscan (Rolle „Sicherheit“ und ein Scan im Zeitraum) oder ein Update (Rolle „Wartung“) | Zeitplan ändern; keine Größenänderung |
| 5 | Kapazität | keine der Klassen 2 bis 4, die Last liegt breit verteilt über dem Ziel (75 %); „deutlich“ bei Warteschlange ab 2 je CPU und CPU ab 90 %, sonst „knapp“ | mehr vCPU oder mehr Server (Hochrechnung im Größenbericht) |
| 6 | Arbeitsspeicher: Kapazität | zugesichert über RAM **und** anhaltend ausgelagerte Seiten, bei breit verteilter Last | mehr Arbeitsspeicher oder weniger Sitzungen je Server |
| 7 | Arbeitsspeicher: Commit-Grenze | zugesichert über 90 % der Commit-Grenze, **ohne** anhaltendes Auslagern | Auslagerungsdatei vergrößern oder vom System verwalten lassen; mehr RAM ist dafür nicht nötig |
| 8 | Arbeitsspeicher: Anwendung | eine Anwendung trägt mindestens die Hälfte des belegten Speichers oder wächst um mindestens 10 % des RAM | Anwendung klären, Verdacht auf Speicherleck |
| 9 | Arbeitsspeicher: genutzt, kein Mangel | ein Arbeitsspeicher-Vorfall ohne die Klassen 6 bis 8 | nichts nötig: Windows nutzt freien Speicher, ein Mangel zeigt sich erst am Auslagern |
| 10 | Nicht entscheidbar | eine Messung fehlt (ältere Aufzeichnung, `-Skip Prozesse`, keine VMware Tools) oder die Werte widersprechen sich | der Bericht nennt die fehlende Messung |

Im Bericht steht die Einordnung beim gewählten Vorfall unter „Wer oder was hat es verursacht“ (mit der Richtung und den
Quellen je Klasse), in der Liste der Vorfälle und als eigene Zeile im Kopiertext. Die Klassen
„VMware-Host“ und „Leistung je Kern“ stellen einen eigenen Prüfschritt an den Anfang der Anleitung. Die Bildung der
Vorfälle bleibt, wie sie ist; es gibt keinen neuen Auslöser.

### Die neuen Messwerte

Der Collector zeichnet im schnellen Takt fünf Werte mehr auf. Sie gehören zur Grundmessung (keine neue Kategorie für
`-Skip`):

| Signal | Inhalt | Zweck |
|---|---|---|
| `cpu.coreMax` | Auslastung des am stärksten belasteten logischen Prozessors | ein Kern voll, die anderen frei |
| `cpu.coreBusy` | Zahl der logischen Prozessoren über der Kern-Schwelle (90 %) | wie viele Kerne gleichzeitig voll sind |
| `cpu.perf` | `% Processor Performance` | Anzeige ohne Bewertung |
| `cpu.utility` | `% Processor Utility` | Anzeige ohne Bewertung |
| `mem.pagesout` | `Pages Output/sec` | entscheidet, ob ein hoher zugesicherter Speicher wirklich fehlt |

- Die Kern-Schwelle steht im Katalog (`coreBusyPct`) und wird beim Aufzeichnen angewandt; ihr Wert steht deshalb als
  `CoreBusyPct` in `meta.json`.
- Fehlt einem Server ein Zähler (`% Processor Utility`, `Pages Output/sec`), läuft die Messung weiter; nur dieses Signal
  steht in den Datenquellen als nicht verfügbar.
- Eine ältere Aufzeichnung ohne die fünf Spalten bleibt lesbar. Die Einordnung sagt dann, welche Unterscheidung ohne
  diese Werte nicht möglich ist.
- `cpu.perf` und `cpu.utility` tragen keine Klasse: kein Hersteller belegt, was sie in einer VMware-VM bedeuten. Der
  Bericht zeigt sie unter „Alle Messwerte“ in der Kachel „Leistungsanteil“ ohne Bewertung, daneben die Kacheln
  „Stärkster Kern“ und „Kerne voll“.

### Der Größenbericht

```powershell
.\New-WorkerPerfSizingReport.ps1 -Path D:\WorkerPerf\SIM-VDA01_20260101-080000, D:\WorkerPerf\SIM-VDA01_20260102-080000, D:\WorkerPerf\SIM-VDA01_20260103-080000
```

| Parameter | Bedeutung |
|---|---|
| `-Path` | die Ordner der Aufzeichnungen, in beliebiger Reihenfolge; mindestens eine mit Messung, sinnvoll sind mehrere Arbeitstage |
| `-OutFile` | Zieldatei, Standard `groesse-<Datum-Uhrzeit>.html` im Ordner über der ersten Aufzeichnung |
| `-Mask`, `-MaskMapFile` | wie im normalen Bericht (`Personen` oder `Alles`); die Namen aller Aufzeichnungen bekommen ihre Ersatznamen in der angegebenen Reihenfolge |
| `-SizingFile` | Katalog der Größe, Standard `sizing.de.json` neben dem Skript |
| `-ThresholdFile`, `-RoleFile`, `-GuidanceFile`, `-AppsFile` | wie im normalen Bericht; eine angegebene Datei steht auch im Befehl, den der Größenbericht je Aufzeichnung nennt |

- **Derselbe Server:** alle Aufzeichnungen müssen denselben Computernamen tragen (Groß- und Kleinschreibung egal). Sonst
  bricht das Skript ab und nennt die abweichende Aufzeichnung. Der Vergleich verschiedener Server ist ein späterer
  Baustein. Dieselbe Aufzeichnung zweimal wird abgelehnt.
- **Schnelllauf:** ein Schnelllauf (`-HealthOnly`) zählt nicht für die Last; sein Zustandsbild dient als Beleg
  (Energiesparplan, vCPU, RAM). Nur Schnellläufe ergeben keinen Bericht.
- **Jede Aufzeichnung** wird gelesen wie im normalen Bericht (Lader, Befunde, Vorfälle, Einordnung). Der Größenbericht
  ersetzt den normalen Bericht nicht; er nennt je Aufzeichnung den Befehl, der ihren Bericht erzeugt.
- **Wiederkehrend** heißt: dieselbe Klasse in mindestens der Hälfte der Aufzeichnungen mit Messung.
- **Wechsel der Größe:** wechselt die Größe zwischen den Aufzeichnungen (etwa 8 → 10 vCPU), nennt der Kopf das; Last und
  Hochrechnung stammen dann nur aus den Aufzeichnungen mit der letzten Größe, die Ursachen zählen über alle.
- **Maskiert** nennt der Bericht von jedem Ordner und jeder Datei nur den letzten Teil des Pfads.
- **Wenig Messzeit:** unter drei Aufzeichnungen oder unter zwölf Stunden Hauptzeit entsteht der Bericht trotzdem; jede
  Empfehlung trägt dann den Hinweis „wenig Messzeit“.

Die Seite zeigt: Kopf, das Ergebnis in einem Satz, die Empfehlungen je Ressource (CPU, Arbeitsspeicher, dazu
VMware-Host und Leistung je Kern, wo erkannt), den Verlauf über die Aufzeichnungen, Sitzungen gegen CPU, Sitzungen je
vCPU im Vergleich mit Microsofts Obergrenzen (6/4/2/1 je vCPU für leichte, mittlere, schwere und Power-Nutzer – eine
Einordnung, keine Bewertung), Belege aus dem Zustandsbild, die Liste der Aufzeichnungen, die Quellen und einen
Kopiertext mit und ohne Namen.

### Hochrechnung

- **Hauptzeit:** die Takte, in denen mindestens halb so viele Sitzungen angemeldet sind wie in der Spitze derselben
  Aufzeichnung. Das braucht keinen Kalender und passt zu Tagbetrieb wie zu Schichtbetrieb.
- **Maßgebliche Last L:** P95 der CPU-Auslastung über die Hauptzeit aller Aufzeichnungen.
- **Ziel T:** die Schwelle „auffällig“ der CPU-Auslastung aus `thresholds.json` (75 %).
- **Nicht linear:** doppelt so viele Kerne tragen laut Microsoft das 1,5- bis 1,9-Fache. Mit k = log₂(f) ist die
  benötigte Größe n₂ = n₁ · (L / T)^(1/k); für f = 1,9 und f = 1,5 ergibt das eine Spanne, aufgerundet auf eine gerade
  Zahl an vCPU. **Beispiel:** 8 vCPU, L = 92 %, T = 75 % → etwa 10 bis 12 vCPU.

Eine vCPU-Spanne steht nur, wenn sie trägt. Geprüft wird in dieser Reihenfolge:

1. „VMware-Host“ ist wiederkehrend → **keine** Zahl: „Erst den VMware-Host klären; mehr vCPU verschärfen das.“
2. L liegt bei oder unter T → „Die Größe reicht für die gemessene Last.“
3. „Kapazität“ ist wiederkehrend → **Spanne**. Liegt ihre obere Grenze über 16 vCPU, steht zusätzlich „mehr Server statt
   größerer Server“; liegt sie über 24, steht nur noch „mehr Server“ mit der Sitzungszahl, die der Server bei gleicher
   Größe unter T trägt (Sitzungen × T / L).
4. Sonst → keine Zahl: „Last über dem Ziel, aber nicht aus breiter Last; erst <Ursache> klären.“

**Arbeitsspeicher:** mehr RAM empfiehlt der Bericht nur bei wiederkehrender Klasse „Arbeitsspeicher: Kapazität“, also mit
anhaltendem Auslagern. Die Schätzung: der höchste zugesicherte Speicher der Hauptzeit soll höchstens 80 % des RAM
belegen (C ÷ 0,8), aufgerundet auf volle 4 GB; eine Zahl steht nur, wenn sie über dem heutigen RAM liegt. Bei der Commit-Grenze ohne Auslagern heißt die Empfehlung
„Auslagerungsdatei vergrößern“, nicht „mehr RAM“.

**Kennzeichnung:** jede Zahl einer Hochrechnung trägt das Wort „Schätzung“ und ihre Annahmen (gleiche Last je Sitzung;
Skalierung 1,5- bis 1,9-fach je Verdopplung; der VMware-Host liefert die zusätzliche Rechenzeit; Hyper-Threading nicht
eingerechnet) und den Satz „Vor einem Umbau mit einem Pilot oder Lasttest bestätigen.“ Eine feste Zielgröße gibt der
Bericht nicht vor.

### Der Katalog der Größe (`sizing.de.json`)

Die Regeln stehen als Daten in `src/sizing.de.json`: Klassen mit Begründung und Richtung, eigene Werte (Kern-Schwelle,
Anteil des Hauptverursachers, Mindestmesszeit, Skalierung, Obergrenzen), die Texte des Größenberichts und die Quellen.
Jede Regel nennt ihre Art (Herstellerangabe, Praxisquelle oder Faustregel des Katalogs) und ihre Quellen; alle Quellen
stehen mit Adresse und Datum in [docs/guidance/quellen.md](docs/guidance/quellen.md). Die Schwellen von CPU-Auslastung,
Warteschlange, entzogener CPU-Zeit und Commit kommen nur aus `thresholds.json`; der Katalog führt keinen zweiten Satz.
Eine eigene Fassung übergibt `-SizingFile`. Die Datei wird vor dem Lesen der Aufzeichnung geprüft; ein Fehler nennt
Teil, Kennung und Feld. Auch der Collector liest den Katalog (für die Kern-Schwelle) und startet mit einem fehlerhaften
Katalog nicht.

### Grenzen der Einordnung und der Hochrechnung

- Die Hochrechnung rechnet mit der Spanne von Microsoft (1,5- bis 1,9-fach). Reale Last kann abweichen, etwa durch
  Speicherbandbreite oder Grenzen der Anwendung. Ein Wachstum der Benutzerzahl rechnet der Bericht nicht ein.
- Der VMware-Host ist nur über die entzogene CPU-Zeit sichtbar. Co-Stop, Auslastung des VMware-Hosts und Ballooning
  sind es nicht; der Bericht nennt, wo dort nachzusehen ist und welche Werte auffällig wären.
- Eine Aufzeichnung mit wenigen Sitzungen sagt wenig über die Spitzenlast.
- „Leistung je Kern“ stützt sich auf Prozess-Schnappschüsse (alle 6 bis 15 s) und den stärksten Kern, nicht auf Threads.
- Im maskierten Größenbericht sind die Namen aller Aufzeichnungen ersetzt; Prozessnamen bleiben.

## Auswirkung der Messung auf den Server

Der Collector ist ein einzelner Prozess `powershell.exe`, der nur liest und in den Ausgabeordner schreibt. Was er auf
einem Windows-Server kostet, zeigten bisher drei Läufe im November 2026: im längsten (rund drei Stunden) etwa **3 % der
CPU**, mit häufiger Verdichtung. Seitdem ist die Verdichtung begrenzt, die Prozessliste kommt direkt von Windows, die
Zähler rechnet übersetzter Code, und bei hoher eigener Last macht der Collector seltener Schnappschüsse ([Lastgrenze](#lastgrenze)). **Wie viel das spart, ist
auf einem echten Server noch nicht nachgemessen.** Dieser Abschnitt beschreibt, was der Collector wann tut, was das Prüfskript auf dem geprüften VDA
(6 vCPUs, 11 Sitzungen, rund 800 Prozesse) dazu gemessen hat, und woran man die Last während einer Messung abliest.
Zahlen ohne Messung sind als Schätzung gekennzeichnet.

### Was der Collector wann tut

| Wann | Was | Umfang auf dem geprüften VDA |
|---|---|---|
| jeder schnelle Takt (Standard 2 s) | je eine Lesung von zehn Leistungsindikator-Kategorien über .NET: `Processor Information`, `System`, `VM Processor`, `Memory`, `PhysicalDisk`, `Network Interface`, `LogicalDisk`, `SMB Client Shares`, `User Input Delay per Session`, `User Input Delay per Process` | rund 760 Instanzen der Eingabeverzögerung je Prozess, 27 Laufwerke (`LogicalDisk`), 11 Freigaben; die übrigen Kategorien haben nur wenige Instanzen |
| jeder Schnappschuss (Standard 15 s) | Prozessliste mit einem Aufruf direkt von Windows (`NtQuerySystemInformation`; ist er nicht möglich, wie früher über CIM, `Win32_Process`), Sitzungen über die WTS-Schnittstelle, ICA-Zähler (`ICA Session`, eine Lesung) und Citrix-EUEM-Werte (CIM), Schreiben der geänderten Prozesse | über `Win32_Process` für 800 Prozesse: 0,39–0,41 s je Abfrage; direkt von Windows: nicht gemessen |
| jeder reguläre Schnappschuss zusätzlich | einmal pro Minute die Ereignisprotokolle aus `events.json` seit dem letzten Abruf bis 5 s vor dem Abruf (eine Abfrage je Protokollname, mit dem mitgelieferten Katalog acht; je Quelle eine Auswahl mit höchstens 12 Kennungen; höchstens die ältesten 200 Ereignisse je Protokoll, bis zu 1000 weitere werden nur gezählt), die Zähler der Druckwarteschlangen (eine Lesung; eine Zeile nur bei einer neuen Warteschlange oder einem geänderten Wert); Verbindungsproben, nur mit `endpoints.json` | Dauer der Ereignisabfragen nicht gemessen |
| einmal beim Start, vor dem ersten Takt | das Zustandsbild (`health.json`): je Bereich lokale CIM-Abfragen, Registrierungswerte, Dateiversionen und die Aufgabenplanung, lesend; Zeitgrenzen im Code: 10 s je Bereich, 60 s insgesamt; zusätzlich der Rückblick und die Treiberliste | Dauer auf einem echten Server nicht gemessen; steht im Kopf des Berichts |
| jeder Stützpunkt (jeder 20. reguläre Schnappschuss, Standard alle 5 min) | Dienstliste (`Win32_Service`); Abfrage der Profilcontainer (`MSFT_Disk`, `MSFT_Partition`, je höchstens 10 s), ebenso beim ersten regulären Schnappschuss, nachdem ein neues Laufwerk eingehängt wurde (meist bei einer Anmeldung) | `Win32_Service`: 0,29 s |
| Verdichtung | sobald ein Auslöser-Signal drei Takte in Folge über seiner Schwelle liegt, solange es darüber bleibt, und 60 s danach (eine einzelne Spitze verdichtet nicht): Schnappschüsse alle 6 s statt alle 15 s, je Signal höchstens 5 Minuten und erneut erst nach 5 Minuten am Stück unter der Schwelle | – |

Alles läuft nacheinander in einer Schleife: Ein Schnappschuss entsteht innerhalb eines schnellen Takts. Dauert er
länger als der Takt, fällt der nächste Takt aus (er wird nicht nachgeholt).

### Welche Last das bedeutet

- **CPU:** Die Arbeit verteilt sich auf den Collector selbst (`powershell.exe`), den WMI-Anbieterhost
  (`WmiPrvSE.exe`, er beantwortet die CIM-Abfragen), den Ereignisprotokolldienst (`EventLog`, ein `svchost.exe`; er
  beantwortet die Ereignisabfragen) und die Anbieter der Leistungsindikatoren.
  *Schätzung für den geprüften VDA:* Eine Prozessabfrage über WMI dauerte dort 0,4 s. Belegt sie so lange einen Kern,
  sind das alle 15 s 2,7 % eines Kerns, auf 6 vCPUs **rund 0,4 % des Servers**; während einer Verdichtung (alle 6 s)
  **rund 1,1 % des Servers**. Diesen Anteil soll die direkte Abfrage weitgehend einsparen. Hinzu kommt der schnelle Takt;
  was er seit den Änderungen unter Windows PowerShell 5.1 kostet, zeigt die nächste Messung (siehe unten).
- **Arbeitsspeicher:** ein PowerShell-Prozess. Seine Größe ist nicht gemessen; der Bericht führt ihn in der
  Prozessliste als Collector, mit Working Set und CPU-Zeit.
- **Datenträger:** Die Dateien werden fortlaufend angehängt. Die simulierte Stunde (25 Sitzungen, rund 280
  Prozesse) belegt etwa 5 MB; ob 8 Stunden mit vielen Prozessen unter 100 MB bleiben, ist offen
  (siehe [Offene Punkte](#offene-punkte)).
- **Netzwerk:** keine Last, außer den optionalen Verbindungsproben (ein TCP-Verbindungsaufbau je Gegenstelle alle
  15 s, ohne Daten).
- **Ereignisabfragen:** Jeder reguläre Schnappschuss stellt je Protokollname eine Abfrage mit unterer Zeitgrenze.
  Was das den Ereignisprotokolldienst kostet, ist **nicht gemessen**. Bei Protokollen in der Standardgröße ist wenig
  zu erwarten; ist das Anwendungs- oder Systemprotokoll auf mehrere hundert MB vergrößert, kann jede Abfrage viel
  lesen. Diese Arbeit erscheint beim `svchost.exe` des Ereignisprotokolldienstes, nicht bei „WorkerPerf selbst".
  `-Skip Ereignisse` stellt die Ereignisabfragen während der Messung ab (der Rückblick beim Start bleibt, außer mit
  `-Skip Rueckblick`); seltener machen lassen sie sich nicht. Ob sie zu teuer sind, zeigt der Unterschied zwischen
  regulären und verdichteten Schnappschüssen (siehe [Orientierungswerte](#orientierungswerte)).

### Lastgrenze

Der Collector misst einmal je Minute seine eigene CPU-Zeit und vergleicht sie mit `-MaxCpuPct` (Standard 2 % der CPU des
ganzen Servers).

- **Über der Grenze** verdoppelt sich der Abstand der regulären Schnappschüsse, nach einer weiteren Minute darüber noch
  einmal (höchstens das Vierfache, also alle 60 s statt alle 15 s), und die Verdichtung ruht.
- **Zurück** geht es in denselben Schritten: sofort, wenn die Last unter die Hälfte der Grenze fällt, sonst nach fünf
  ruhigen Minuten auf Probe. Führt die Probe wieder über die Grenze, wartet der Collector doppelt so lange bis zur
  nächsten (höchstens 40 Minuten).
- **Unverändert bleiben** der schnelle Takt, die Citrix-Werte, die Verbindungsproben und die Druckwarteschlangen. Aus
  ihnen entstehen die Vorfälle; gröber wird nur die Zuordnung zu Prozessen und Sitzungen in dieser Zeit.

Die Grenze ist deshalb keine harte Obergrenze: Kosten allein der schnelle Takt und diese Werte mehr, bleibt die Last
darüber. Dann hilft `-FastIntervalSeconds 3` oder `5`.

Der Bericht sagt unter „Messqualität" und in der Fußzeile, ob und wie lange gedrosselt wurde; `meta.json` hält jede Stufe
mit Uhrzeit fest (`LoadGuard`). Mitgezählt wird nur der Prozess des Collectors, nicht die Arbeit von `WmiPrvSE.exe` und
des Ereignisprotokolldienstes. `-MaxCpuPct 0` schaltet die Grenze aus.

### Was die Messung über ihre eigenen Kosten aufzeichnet

Der Bericht zeigt im Block **„Messqualität"**:

| Angabe im Bericht | woraus sie berechnet wird |
|---|---|
| Verspätete oder ausgelassene Takte | Takte, deren Abstand zum vorigen Takt mehr als das 1,5-Fache des schnellen Takts beträgt (`ElapsedSec` in `ticks.csv`) |
| Messdauer je Takt (Ø, Max) | Dauer der Lesung aller Leistungsindikatoren eines Takts (`CollectMs` in `ticks.csv`) |
| je Schnappschuss (Ø, Max) | Dauer eines Schnappschusses von der Abfrage bis zum Schreiben der Zeilen, am Stützpunkt mit der Dienstliste und der Abfrage der Profilcontainer, beim regulären Schnappschuss mit dem Abruf der Ereignisse und der Zähler der Druckwarteschlangen (`CollectMs` in `snapshots.csv`); die Verbindungsproben zählen nicht mit. Der Unterschied zwischen regulären (`R`) und verdichteten (`B`) Schnappschüssen ist ungefähr die Zeit der Ereignis- und Warteschlangenabrufe |
| Verdichtung | Dauer, Zahl der Takte und der zusätzlichen Schnappschüsse und ihr gemessener Abstand |
| WorkerPerf selbst … % der CPU-Zeit (Spitze … % des Servers) | CPU-Zeit des Collector-Prozesses (PID in `meta.json`) als Anteil an der CPU-Zeit **aller aufgezeichneten Prozesse**, nicht an der Kapazität des Servers; die Spitze ist der höchste Anteil an der Kapazität des Servers in einem Schnappschuss-Intervall. Die Arbeit von `WmiPrvSE.exe` (CIM-Abfragen) und des Ereignisprotokolldienstes (`svchost.exe` mit dem Dienst `EventLog`, Ereignisabfragen) für den Collector ist darin nicht enthalten; sie steht in der Prozessliste bei diesen Prozessen |
| Lastgrenze | die Grenze und ob sie erreicht wurde: „2 % · nie erreicht“, sonst wie lange gedrosselt wurde, seit wann und wie selten die Schnappschüsse wurden (`LoadGuard` in `meta.json`); „aus“ bei `-MaxCpuPct 0` |
| Übersprungene unlesbare Zeilen | nur, wenn `ticks.csv`, `snapshots.csv`, `events.csv`, `events_before.csv`, `printdrivers.csv` oder `printqueues.csv` unlesbare Zeilen enthalten; `ticks.csv` und `snapshots.csv` stehen dann immer, die übrigen Dateien nur mit übersprungenen Zeilen |
| Rückblick unvollständig gelesen | nur, wenn ein Protokoll beim Rückblick die Obergrenze erreichte, nicht lesbar war oder das Zeitbudget ablief (`LookbackCapped` in `meta.json`) |
| Ereignisprotokolle: nicht vollständig aufgezeichnet | nur, wo eine Zahl über null liegt: je Protokoll die Ereignisse über der Obergrenze eines Abrufs („mindestens", weil höchstens 1000 je Abruf gezählt werden), die übersprungenen nicht lesbaren Datensätze und die Meldungstexte, die sich nicht formatieren ließen (`EventReadCounts` in `meta.json`); Aufzeichnungen ohne diese Zähler zeigen nichts |
| Fehlgeschlagene Abfragen während der Aufzeichnung | je Quelle Anzahl, Zeitpunkt und Meldung des ersten Fehlers (`SourceErrors` in `meta.json`); ein nicht lesbares Ereignisprotokoll steht mit seinem Namen für sich |
| Tabelle der Quellen | welche Quellen beim Start verfügbar waren, mit Hinweis; ein Ereignisprotokoll, das sich während der Aufzeichnung einmal nicht lesen ließ, trägt „▲ beim Lesen fehlgeschlagen", ein abgeschaltetes, das nur der Rückblick las, „im Rückblick gelesen" |

### Orientierungswerte

Startwerte, noch nicht an echten Messungen geeicht. Maßgeblich ist der schnelle Takt (Standard 2 s): Ein Schnappschuss läuft
innerhalb der Schleife, also entscheidet seine Dauer im Vergleich zum Takt, ob Takte ausfallen.

| Angabe in „Messqualität" | unkritisch | beobachten | Messung anpassen |
|---|---|---|---|
| je Schnappschuss, Max | unter der Hälfte des Takts (unter 1 s) | bis zum Takt (1–2 s) | über dem Takt (über 2 s): dann fällt mindestens ein Takt aus |
| Messdauer je Takt, Ø | unter 10 % des Takts (unter 200 ms) | 10–25 % (200–500 ms) | über 25 % (über 500 ms): der Collector ist dann ein Viertel der Zeit beschäftigt |
| Verspätete oder ausgelassene Takte, Anteil an allen Takten | unter 1 % | 1–5 % | über 5 % |
| WorkerPerf selbst, Spitze in % des Servers | unter 2 % | 2–5 % | über 5 % |
| Fehlgeschlagene Abfragen | keine | einzelne | dieselbe Quelle wiederholt |
| je Schnappschuss, Ø der regulären (`R`) gegen den der verdichteten (`B`) in `snapshots.csv` | Unterschied unter 100 ms | 100–500 ms | über 500 ms: die Ereignisabfragen sind teuer (Schätzung, nicht gemessen) |

### Was bei welcher Stufe zu tun ist

- **unkritisch:** nichts; die Messung kann über Stunden laufen.
- **beobachten:** die Messung weiterlaufen lassen und die Angaben nach einer Stunde erneut ansehen; bei
  Messungen über viele Stunden die erste Maßnahme unten erwägen.
- **Messung anpassen:** neu starten mit einer oder mehreren dieser Änderungen. Jede kostet Aussagekraft:

| Änderung | spart | kostet |
|---|---|---|
| `-IntervalSeconds 30` | die Hälfte der Schnappschüsse | gröbere Zuordnung zu Prozessen; kurzlebige Prozesse fehlen öfter |
| `-BurstIntervalSeconds 10`, `-BurstHoldSeconds 30` | Schnappschüsse während der Vorfälle | weniger Einzelheiten zum Verursacher genau dann, wenn es zählt |
| `-Skip Prozesse` | den teuersten Teil: Prozess-Schnappschüsse und Eingabeverzögerung je Prozess | Verursacher der Vorfälle, Zuordnung von Abstürzen zu Sitzungen, Rollen, Anwendungen und Prozesse; nur weglassen, wenn die Messung selbst spürbar stört |
| `-Skip Laufwerke` | Zähler je Laufwerk, Profilcontainer und Freigabe | Antwortzeiten von Laufwerken, Containern und Freigaben; eine Verzögerung heißt dann „ohne erkannten Engpass" |
| `-Skip Citrix` (wie `-NoCitrix`) | ICA- und EUEM-Abfragen | ICA Round Trip und Latenz „nicht gemessen" |
| `-Skip Ereignisse` | die Ereignisabfragen jedes regulären Schnappschusses | Vorfälle aus Ereignissen und Sitzungsereignisse während der Messung |
| `-Skip Rueckblick` (wie `-EventLookbackDays 0`) | das Lesen der Tage vor der Messung beim Start | der Abschnitt „Vor der Messung" |
| `-Skip Drucken` | Treiberliste beim Start und Zähler der Warteschlangen | Druckzustand und Treiberbezug bei Druckvorfällen |
| `-Skip Gegenstellen` | die Verbindungsproben | Erreichbarkeit und Antwortzeit der Gegenstellen (wie ohne `endpoints.json`) |
| `-CitrixMetricFilter 'Latency\|Round'` | Zeilen in `citrix.csv` | keine Bandbreiten je Sitzung |
| `-FastIntervalSeconds 3` oder `5` | ein Drittel bzw. drei Fünftel der Zählerlesungen | gröbere Zeitauflösung; kurze Spitzen erscheinen gemittelt |
| `-MaxCpuPct 1` | was der Collector über 1 % des Servers verbraucht | Schnappschüsse seltener, sobald die Grenze erreicht ist |
| `-IncludeCommandLine` weglassen (Standard) | eine WMI-Abfrage je Schnappschuss mit neuen Prozessen | – |
| keine `endpoints.json` | die Verbindungsproben | keine Aussage über Gegenstellen |

Wie viel eine Kategorie auf einem bestimmten Server kostet, zeigt erst die Messung dort: im Block „Messqualität" die
Messdauer je Takt und je Schnappschuss. Die Kosten in der Tabelle unter
[Kategorien weglassen](#kategorien-weglassen--skip) sind Größenordnungen. Den größten Effekt hat `Prozesse`; genau
diese Kategorie macht Vorfälle erklärbar. Deshalb `Prozesse` nur weglassen, wenn die Messung selbst spürbar stört.

Den Ausgabeordner auf ein lokales Datenlaufwerk legen, nicht auf eine Freigabe und nicht in das Benutzerprofil
oder einen Profilcontainer: Sonst gehen die eigenen Schreibzugriffe über das Netz und verfälschen die gemessenen
Antwortzeiten von Freigabe oder Profil. Schon eingebaut sind: Höchstgröße `-MaxSizeMB` (Standard 500 MB), Abbruch
unter 200 MB freiem Speicherplatz (Warnung beim Start unter 1 GB), Ende über eine Datei `stop.flag` im
Ausgabeordner und über `-DurationMinutes`.

### Nebenwirkungen

- Die Skripte lesen nur; sie ändern keine Einstellungen.
- Microsoft Defender prüft die Dateien, die der Collector schreibt. Eine Ausnahme für den Ausgabeordner ist möglich,
  aber nicht nötig; die Entscheidung liegt beim Betreiber.
- Die CIM-Abfragen laufen im WMI-Anbieterhost (`WmiPrvSE.exe`) und erscheinen dort in Prozessliste und CPU-Zeit.
- Für die Prozessliste, die Zähler, die WTS-Schnittstelle und die Verbindungsproben übersetzt PowerShell beim Start
  kleine C#-Klassen (Add-Type); dabei entstehen kurz temporäre Dateien im Temp-Ordner des Benutzers.
- Es wird nichts installiert, kein Dienst und keine Aufgabe eingerichtet; nach dem Ende läuft nichts weiter.

### Empfehlung für den ersten Einsatz

Zuerst eine Kurzmessung von 10 Minuten auf einem Testserver mit angemeldeten Benutzern, in einer administrativen
Konsole (`-DurationMinutes 10`), danach den Bericht erstellen und den Block „Messqualität" mit der Tabelle oben
vergleichen. Erst dann eine Messung über mehrere Stunden starten.

Als Erstes dabei die Kosten der Ereignisabfragen ansehen, denn sie sind nicht gemessen; sind sie zu teuer, stellt
`-Skip Ereignisse` sie ab (siehe [Kategorien weglassen](#kategorien-weglassen--skip)): vorher die Größe des
Anwendungs- und des Systemprotokolls notieren (Ereignisanzeige, Eigenschaften des Protokolls); während der
Kurzmessung die CPU des `svchost.exe` beobachten, in dem der Dienst `EventLog` läuft (Task-Manager, Registerkarte
Dienste, „Gehe zu Details"); danach in `snapshots.csv` die Spalte `CollectMs` der regulären (`R`) gegen die der
verdichteten (`B`) Schnappschüsse vergleichen.

## Demo-Bericht

**[➜ Demo-Vergleich öffnen](https://kaimunko2.github.io/WorkerPerf/gemeinsam.html)** – drei erfundene Server mit vier Aufzeichnungen
(siehe [Mehrere Aufzeichnungen vergleichen](#mehrere-aufzeichnungen-vergleichen)). Es sind bearbeitete Kopien einer simulierten
Stunde; neu erzeugen: `pwsh -File tests/New-GroupDemo.ps1`.

**[➜ Demo-Größenbericht öffnen](https://kaimunko2.github.io/WorkerPerf/groesse.html)** – der Größenbericht aus fünf simulierten
Arbeitstagen desselben erfundenen Servers (siehe [Größe des Servers](#größe-des-servers)): an vier Tagen ein
CPU-Engpass aus Kapazität, an einem Tag entzieht zusätzlich der VMware-Host Rechenzeit, der fünfte Tag bleibt ruhig.

**[➜ Demo-Bericht öffnen](https://kaimunko2.github.io/WorkerPerf/)** – der Bericht einer simulierten Stunde auf dem
erfundenen Server `SIM-VDA01`: acht Leistungsvorfälle (CPU, Arbeitsspeicher, Datenträger, Dateiserver,
Profilcontainer, zwei Verzögerungen ohne Engpass auf dem Server, ein Dauerzustand der Netzstrecke eines Benutzers)
und vier Vorfälle aus Ereignissen (eine Anwendung stürzt bei drei Benutzern im selben Modul ab, ein Absturz
unmittelbar nach dem Arbeitsspeicher-Engpass, ein Ausfall der Druckwarteschlange in einem Treibermodul, ein
Profilfehler bei einer Anmeldung), ab Minute 40 ein Cache-Laufwerk, das voll läuft (erst Warnung, kurz vor dem Ende
kritisch), dazu sieben simulierte Tage vor der Messung, der Zustand des Druckens und ein
erfundenes Zustandsbild (zwei Bereiche zum Handeln, vier zum Prüfen, fünf in Ordnung). Alle Namen und Werte stammen
aus der Simulation; echte Messdaten enthält die Seite nicht. Die simulierten Abstürze vor der
Messung nennen fast alle einen Benutzer, deshalb zeigt die Demo dort die Muster „ein Benutzer" und „gemeinsames
Modul"; ein echter Rückblick kann Benutzer nur nennen, wenn die Ereignisse ein Konto tragen (siehe
[Vorfälle aus Ereignissen](#vorfälle-aus-ereignissen)). Ein simulierter Absturz ohne Sitzung und Konto zeigt, wie der
Bericht das sagt.

Die Demo öffnet mit dem Lagebild und dem wichtigsten Vorfall; der Kopf nennt „(simulierte Daten)". Ein Klick in der
Liste oder in der Messübersicht wählt einen anderen Vorfall, „Messwerte im Zeitraum" zeigt seine Messwerte. Die Adresse hält
jede Stelle fest; <https://kaimunko2.github.io/WorkerPerf/#m=1> öffnet zum Beispiel gleich „Alle Messwerte". Die
Anleitung der Demo stammt aus dem mitgelieferten Katalog, genau wie bei einer echten Messung. Namen von Servern,
Benutzern und Freigaben sind erfunden (`fs01`, `user003`, `sim.local`).

Die Seite liegt als `pages/index.html` im Repository. Der Workflow `.github/workflows/pages.yml` veröffentlicht bei
jedem Push auf `main`, der diesen Ordner ändert, **nur den Ordner `pages/`** auf GitHub Pages – nichts sonst aus dem
Repository. Einmalig einzurichten:

1. *Settings → Pages → Build and deployment → Source*: **GitHub Actions** wählen.
2. Den Branch nach `main` übernehmen (oder den Workflow unter *Actions* von Hand starten). Danach ist die Demo unter
   <https://kaimunko2.github.io/WorkerPerf/> erreichbar.

Zu beachten: Für ein privates Repository setzt GitHub Pages einen bezahlten Plan voraus (GitHub Pro, Team oder
Enterprise), und die veröffentlichte Seite ist **öffentlich**, auch wenn das Repository privat bleibt.

Demo neu erzeugen (zum Beispiel nach Änderungen am Bericht):

```powershell
$run = .\src\Start-WorkerPerfCapture.ps1 -Simulate -DurationMinutes 60 -OutputPath .\demo
.\src\New-WorkerPerfReport.ps1 -Path $run -OutFile .\pages\index.html
```

## Der Bericht

Der Bericht ist eine einzelne HTML-Datei ohne nachgeladene Inhalte. Er läuft ohne Netz, auch von einer Freigabe
(`file://`). Er hat **eine Ansicht**: links die Vorfälle in der Reihenfolge ihrer Wichtigkeit, rechts der gewählte
Vorfall mit Ursache und nächstem Schritt.

```text
SIM-VDA01 · 60 min                 [Benutzer, Anwendung oder Uhrzeit suchen …]
◆ kritisch  Handlungsbedarf wegen …     Zuerst: <wichtigster Vorfall>
Vorfälle    ──◆──◆───◆────◆──      Ø      Max    Soll
CPU         ▁▁█▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁    38 %   97 %   unter 75 %  ◆ kritisch
…           (Speicher, Datenträger, Freigaben, Eingabe, Sitzungen)
Vorfälle (nach Wichtigkeit)      │ Gewählter Vorfall
Zustand des Servers              │ Verursacher → Was ist zu tun → Betroffene
Vor der Messung                  │ ▸ Alle Messwerte
```

| Bereich | Wofür |
|---|---|
| **Kopf** | Server, Zeitraum, Größe, Hinweise zum Zustandsbild; rechts die Suche |
| **Lagebild** | Was ist los? Ein Satz, der Zustand und mit „Zuerst: …“ der wichtigste Vorfall |
| **Messübersicht** | Wie ging es dem Server über die ganze Messung, und wann war etwas? Auch [als Bild](#die-messübersicht) |
| **Liste** | alle Vorfälle, der Zustand des Servers, die Tage vor der Messung |
| **Gewählter Vorfall** | Wer war es, was ist zu tun, wer war betroffen, womit ist es belegt |
| **Alle Messwerte** (zugeklappt) | Kacheln, Diagramme und neun Reiter mit Tabellen für einen gemeinsamen Zeitraum |

Beim Öffnen ist der wichtigste Vorfall schon gewählt. Anleitung, Rangfolge, Lagebild und Texte zum Kopieren stellt die
Auswertung zusammen; die Seite zeigt sie nur an.

Der Zustand steht überall als Symbol und Wort, nie nur als Farbe: `◆ kritisch`, `▲ auffällig`, `● normal`,
`○ nicht gemessen`. Zeiten erscheinen in der Ortszeit des gemessenen Servers. Ein Ereignis erscheint in der Ortszeit
seines eigenen Zeitstempels; liegt zwischen einem Tag vor der Messung und der Messung eine Umstellung auf Sommer- oder
Winterzeit, zeigt der Bericht beide jeweils in ihrer eigenen Ortszeit.

### Lagebild

Das Lagebild nennt den Zustand als Symbol und Wort und in einem Satz, zum Beispiel „Handlungsbedarf wegen Engpass auf
dem Server (5), Verzögerung (2), Absturz oder Fehler (4), Dauerzustand (1); 12,9 min mit spürbarer Störung." Eine Art
von Vorfall, die nicht vorkam, fehlt im Satz.

| Band | Zustand | wann |
|---|---|---|
| rot | `◆ kritisch` | mindestens ein Engpass, eine kritische Verzögerung ohne Engpass, ein Vorfall aus Ereignissen in einer Benutzersitzung oder ein fast volles Cache-Laufwerk |
| gelb | `▲ auffällig` | andere Vorfälle, etwa Auffälligkeiten im Umfeld oder Dauerzustände |
| grün | `● normal` | kein Vorfall: „Keine Störung erkannt." |

Die Minuten mit spürbarer Störung sind die Dauer der Zeitfenster aller Vorfälle außer den Dauerzuständen; überlappende
Fenster zählen einmal. Vorfälle aus den Tagen vor der Messung zählen im Satz nicht mit.

Darunter steht „Zuerst: …" mit dem wichtigsten Vorfall (ein Klick wählt ihn), daneben „Zusammenfassung kopieren" und
der Schalter „ohne Namen" (siehe [Kopieren](#kopieren)). Es folgen Hinweise, wenn sie die Aussage einschränken: nicht
gemessene Werte, mit `-Skip` weggelassene Kategorien, ein Ereignisprotokoll, das während der Messung nicht gelesen
werden konnte oder Ereignisse verlor, eine Aufzeichnung, die nicht regulär, vorzeitig oder mit einem Fehler endete.
Eine Aufzeichnung ohne Ereignisprotokolle zählt Abstürze und Fehler nicht als 0: Der Satz nennt sie unter „Nicht
gemessen".

### Suche

Das Feld oben rechts sucht nach einem **Benutzer**, einer **Anwendung**, einem Wort aus Titel, Ursache oder Schwere eines
Vorfalls oder einer **Uhrzeit** (`14:35` oder `14.35`: die Vorfälle bis 15 Minuten davor und danach). Eine Anwendung wird
auch als Begleiter gefunden, ab 5 % Anteil an der Last des Vorfalls. Die Liste zeigt dann nur die Treffer und nennt ihre
Zahl. Darunter führen Knöpfe zu den Messwerten der gefundenen Sitzungen und Anwendungen. So lässt sich ein
Benutzer auch dann ansehen, wenn er in keinem Vorfall vorkommt. Die Eingabetaste öffnet den ersten Treffer, ↓ springt in
die Liste, Esc leert das Feld.

### Die Liste

- **Vorfälle:** Zuerst stehen Engpässe, kritische Verzögerungen und Vorfälle aus Ereignissen, dann die übrigen
  Vorfälle, zuletzt die Dauerzustände. Innerhalb dieser Gruppen entscheidet die Zahl der betroffenen Sitzungen, dann die
  Dauer, dann die Uhrzeit; ein Vorfall aus Ereignissen ohne bekannte Sitzung steht hinter den anderen seiner Gruppe. Ein
  Eintrag nennt Zustand, Uhrzeit und Dauer (bei einer Messung über Mitternacht am zweiten Tag mit Datum), einen Titel in
  Alltagssprache, den Verursacher oder einen Hinweis, die Wirkung für die Benutzer („Spürbar für 8 Sitzungen, 1,5 Minuten
  lang.") und die Nummer. Vorfälle derselben Art mit demselben Verursacher stehen zusammen („6-mal Prozessor des Servers
  ausgelastet durch EXCEL.EXE von user003") und klappen auf.
- **Zustand des Servers:** die Bereiche des Zustandsbilds mit Befund; die Bereiche ohne Befund stehen zugeklappt darunter
  (siehe [Zustandsbild](#zustandsbild)). Bei einer Aufzeichnung ohne Zustandsbild steht dort, warum es fehlt.
- **Vor der Messung:** die Vorfälle aus den Tagen vor der Messung in eigener Rangfolge, mit dem Hinweis „Für diese Zeit
  liegen keine Messwerte vor."

Ganz unten steht zugeklappt **Was wurde gemessen, was nicht**. Ohne Vorfall steht dieser Inhalt an der Stelle des
gewählten Vorfalls. Gibt es keinen Vorfall, aber eine gemeldete Uhrzeit (`-ReportedTime`), zeigt der Bericht dort
zusätzlich CPU, Arbeitsspeicher und Eingabeverzögerung 15 Minuten vor und nach dieser Uhrzeit.

### Der gewählte Vorfall

Im Kopf stehen der Titel in Alltagssprache, darunter klein die Fachbezeichnung, Zustand, Nummer, Zeit, Dauer und die
Wirkung für die Benutzer. Knöpfe: „Zusammenfassung kopieren" mit dem Schalter „ohne Namen", „Messwerte im Zeitraum"
(klappt „Alle Messwerte" auf und setzt den Zeitraum auf den Vorfall) und „Nächster Vorfall" in der Rangfolge. Dann folgen
immer dieselben Abschnitte, das Wichtigste zuerst:

| Abschnitt | Inhalt |
|---|---|
| **Wer oder was hat es verursacht** | Hauptverursacher mit Anwendung, Benutzer, Anteil und üblichem Wert, Begleiter, „Kein einzelner Hauptverursacher", wo das gilt; bei einer Verzögerung ohne Engpass, dass die Ursache vermutlich außerhalb des Servers oder in der Anwendung liegt, und was dafür spricht |
| **Was ist zu tun** | nummerierte Prüfschritte mit „Wo:" und „Woran erkennbar:", die naheliegendsten zuerst. Sichtbar sind höchstens drei; der Rest steht hinter „Weitere … Prüfschritte anzeigen". Darunter **„Schon geprüft"**: Schritte, die das Zustandsbild derselben Aufzeichnung schon beantwortet hat, mit dem Ergebnis. Abgesetzt „Mögliche Abhilfe – Vorschlag" als „Wenn …, dann: …" (höchstens drei, der Rest zugeklappt) und „An wen wenden". Unter jedem Element steht seine Quelle, wo es eine hat |
| **Dazu im Zustandsbild** | nur wenn Prüfungen des Zustandsbilds zur Art des Vorfalls passen und nicht „In Ordnung" sind |
| **Wer war betroffen** | die betroffenen Sitzungen mit Benutzer, Client und höchster Verzögerung; bei einem Vorfall im Umfeld die Sitzungen mit eigenem Messwert über dem Soll; bei einem Vorfall aus Ereignissen dessen Sitzungen und Benutzer; ohne gemessene Eingabeverzögerung der Satz, dass die Betroffenen nicht bestimmbar sind. Der Kopiertext zählt dieselben Sitzungen |
| **Was war los** | zwei bis drei Sätze, was passiert ist, und die Wirkung auf die Benutzer; daneben ein kleines Diagramm des auslösenden Messwerts mit den Schwellen und dem Vorfall getönt, mit Vor- und Nachlauf. Ein Vorfall aus Ereignissen hat kein Diagramm; ein Vorfall vor der Messung sagt, dass für diese Zeit keine Messwerte vorliegen |
| **Belege** (eingeklappt) | der Fachsatz des Vorfalls und alles, was ihn stützt (siehe [Inhalte im Einzelnen](#inhalte-im-einzelnen)), am Ende, was nicht gemessen wurde |

Fachbegriffe sind unterlegt. Ihre Erklärung aus dem Katalog erscheint beim Überfahren mit der Maus, beim Antippen und
mit der Tastatur. Hat der Katalog für eine Art von Vorfall keine eigene Anleitung, sagt ein Hinweis über den
Schritten das, und es folgen nur allgemeine Schritte.

**Die Anleitung ist ein Vorschlag.** Ein Element erscheint nur, wenn die Messung seine Bedingung stützt. Ob die
Voraussetzung eines Vorschlags zutrifft, entscheidet, wer den Bericht liest. Eine Ursache, die die Messung nicht
belegen kann, nennt der Bericht als Vermutung („vermutlich", „wahrscheinlich", „spricht für").

**„Schon geprüft" gilt nur für „In Ordnung".** Ein Schritt gilt nur dann als erledigt, wenn die zugehörige Prüfung des
Zustandsbilds „In Ordnung" ergab. Ist sie auffällig oder nicht prüfbar, bleibt der Schritt in der Liste. Welche Prüfung
zu welchem Schritt gehört, steht im Katalog (Feld `health` des Schritts).

### Kopieren

| Knopf | Text |
|---|---|
| „Zusammenfassung kopieren" im Lagebild | Kopf mit Server und Zeitraum (über Mitternacht mit beiden Tagen; ein Vorfall am zweiten Tag mit Datum), das Lagebild in einem Satz, die Hinweise des Lagebilds als je ein Absatz, alle Vorfälle der Messung in Kurzform, danach die Vorfälle vor der Messung |
| „Zusammenfassung kopieren" beim gewählten Vorfall | Kopfzeile mit Server und Datum; Zeit, Dauer und Titel; Einordnung in Benutzersicht; Wirkung; höchster Messwert mit Soll; Ursache; betroffene Sitzungen; die ersten drei Prüfschritte und drei Vorschläge, dann „Weitere … stehen im Bericht."; an wen wenden |

Die Texte sind reiner Text mit höchstens 78 Zeichen je Zeile und stimmen mit der Anzeige des Vorfalls überein. Wie viele
Prüfschritte und Vorschläge ein Text enthält, steht im Katalog (`copy.maxChecks`, `copy.maxRemedies`).

**Ohne Namen:** Mit dem Schalter „ohne Namen" kopiert der Bericht dieselben Texte mit den Ersatznamen der Stufe
`-Mask Alles` („Benutzer 12", „Server 01"); es sind dieselben wie in einem maskierten Bericht derselben Aufzeichnung.
Anwendungs- und Prozessnamen bleiben. Was sonst bleibt, steht unter
[Bericht maskiert weitergeben](#bericht-maskiert-weitergeben). Ein maskierter Bericht hat den Schalter nicht; seine
Texte sind schon maskiert.

Der Bericht kopiert über die Zwischenablage des Browsers, sonst über den älteren Kopierbefehl. Gelingt beides nicht,
öffnet sich ein Feld mit dem markierten Text zum Kopieren von Hand. Nach Erfolg zeigt der Knopf kurz „✓ Kopiert".

### Alle Messwerte

Der Knopf „Alle Messwerte" unter dem gewählten Vorfall klappt die Messwerte auf, ebenso „Messwerte im Zeitraum" und ein
Treffer der Suche. Sind sie aufgeklappt, setzt jeder gewählte Vorfall auch den Zeitraum.

- **Zeitraumleiste** oben: nennt den geltenden Zeitraum („Zeitraum 14.11.2026 12:34:52–12:37:22 (2,5 min) ·
  Vorfall 7: …" oder „gesamte Messung") und hat den Knopf „Gesamte Messung". Stützen sich die Werte der Tabellen auf
  weniger als drei Schnappschüsse, steht die Zahl dabei („▲ Tabellenwerte gestützt auf 1 Schnappschuss").
- **Kacheln** je Messwert: Maximum, Ø und P95, Zustand als Symbol und Wort mit dem Zeitanteil über dem Soll, das Soll
  und die am stärksten betroffene Instanz, alles für den geltenden Zeitraum.
- **Diagramme** mit gemeinsamer Zeitachse: CPU und Arbeitsspeicher nach Verursacher (aufteilbar „Server | nach Sitzung
  | nach Anwendung"), CPU, Prozessor-Warteschlange, Arbeitsspeicher, Eingabeverzögerung (auch der Hauptanwendung),
  Antwortzeiten von Datenträgern, Freigaben und Gegenstellen, Durchsatz, IOPS, Netzwerk und Sitzungen. Ein Fadenkreuz
  nennt Uhrzeit und Wert, bei Messwerten mit Soll auch den Zustand. Ein Eintrag der Liste unter der Maus zeigt sein
  Zeitfenster in den Diagrammen; die Maus über einem Diagramm hebt die Vorfälle dieser Zeit in der Liste hervor.
- **Schreibcache (MCS):** Auf Servern aus MCS mit Speicheroptimierung (MCS I/O) steht unter der Größe des Servers ein
  eigener Abschnitt: eine Kachel mit dem freien Platz des Cache-Laufwerks am Ende der Messung und der Größe der
  Überlaufdatei `mcsdif.vhdx`, darunter beide als Kurve. Ist die Überlaufdatei während der Messung um mindestens 100 MB
  gewachsen, sagt die Kachel, dass Schreibvorgänge auf das Cache-Laufwerk gingen (der Cache im Arbeitsspeicher reichte
  nicht oder ist nicht eingerichtet). Wurde das Laufwerk im Lauf der Messung unlesbar, nennt die Kachel die Uhrzeit des
  letzten gemessenen Takts statt „am Ende der Messung“. Mit einem gewählten Zeitraum zeigt die Kachel den Stand am
  Ende dieses Zeitraums und das Wachstum der Überlaufdatei darin; liegt im Zeitraum kein gemessener Takt, bleibt die
  Kachel der ganzen Messung stehen. Der Abschnitt selbst ist eine Anzeige ohne
  Bewertung; auf Servern ohne MCS I/O und bei älteren Aufzeichnungen fehlt er.
- **Meldung zum Cache-Laufwerk:** Wird der Platz auf dem Cache-Laufwerk knapp, meldet der Bericht das als eigenen
  Vorfall „Warnung aus Messwerten“ mit Prüfschritten, Abhilfen und Ansprechpartnern. Er hat zwei Stufen:
  - *auffällig* („Cache-Laufwerk läuft voll“): beim Wachstum der letzten 30 Minuten wäre das Laufwerk in unter
    60 Minuten voll. Die Stufe gilt frühestens nach 10 Minuten Messung und nur, wenn der freie Platz abnimmt.
  - *kritisch* („Cache-Laufwerk fast voll“): weniger als 10 % oder weniger als 2 GB frei.

  Die Zahlen stehen in `thresholds.json` im Block `cache` (`forecastWindowMinutes`, `forecastMinMinutes`,
  `forecastFullMinutes`, `critFreePct`, `critFreeGB`; `groupMinutes` ist die Lücke, nach der ein neuer Vorfall
  beginnt) und lassen sich dort ändern. `forecastMinMinutes` muss kleiner sein als `forecastWindowMinutes`; sonst
  bricht jeder Bericht einer Messung mit einer Meldung ab, auch auf Servern ohne MCS I/O; eine Soll-Ist-Zeile gibt es dafür nicht. Der Vorfall nennt den freien Platz
  an seinem Ende, die Abnahme, die Uhrzeit, zu der das Laufwerk bei diesem Tempo voll gewesen wäre, und seit wann welche
  Grenze unterschritten ist. Im Lagebild steht er als eigener Teil „Platzmangel auf dem Cache-Laufwerk“; er färbt das
  Band gelb, in der kritischen Stufe rot. Er zählt nicht zu den Abstürzen und Fehlern und nicht zu den Minuten mit
  spürbarer Störung, weil die Benutzer erst etwas merken, wenn das Laufwerk voll ist. Der Vorfall entsteht aus den
  Messwerten und deshalb auch ohne Ereignisprotokolle (`-Skip Ereignisse`). Auch `-Skip Laufwerke` lässt den
  Schreibcache nicht weg: Abschnitt und Meldung bleiben, weil diese Messung nichts kostet. Auf Servern ohne MCS I/O und bei älteren
  Aufzeichnungen gibt es keine Meldung und keinen Hinweis.
- **Reiter** mit den Tabellen:

| Reiter | Inhalt |
|---|---|
| **Soll-Ist** | je Messwert Soll, Bewertung, Ø, P95, Maximum, Zeitanteile, am stärksten betroffene Instanz, Herkunft des Sollwerts |
| **Sitzungen** | je Sitzung: Benutzer, Client, Dauer, Aktiv-Anteil, CPU-Anteil/-Zeit/Ø/P95/Max, RAM, Commit, I/O, Zahl der Prozesse, Eingabeverzögerung, ICA RTT. Detail: Sitzungsereignisse (Anmeldung, Abmeldung, Trennen, Wiederverbinden) mit Uhrzeit, Verläufe, Anwendungen und Prozesse der Sitzung, Citrix-Messwerte |
| **Anwendungen** | je Prozessname über alle Sitzungen: Sitzungen, Instanzen, CPU, RAM gesamt und je Instanz, I/O. Detail: Verläufe und betroffene Sitzungen |
| **Prozesse** | die ressourcenintensivsten Einzelprozesse mit Verlauf (CPU, Working Set), Handles, Threads |
| **Messqualität** | wie unter [Was die Messung über ihre eigenen Kosten aufzeichnet](#was-die-messung-über-ihre-eigenen-kosten-aufzeichnet), dazu „Grenzen der Aussage" |
| **Ereignisse** | die Ereignisse des Zeitraums (die ersten 200); eine Zeile setzt den Zeitraum auf eine Minute vor bis eine Minute nach dem Ereignis |
| **Drucken** | Druckertreiber, Warteschlangen und Druckprozesse |
| **Vor der Messung** | die Ereignisse und Vorfälle der Tage vor der Messung |
| **Zustand** | alle Prüfungen des Zustandsbilds mit Filtern und die gelesenen Rohwerte; gilt unabhängig vom gewählten Zeitraum (siehe [Zustandsbild](#zustandsbild)) |

**Ein gemeinsamer Zeitraum.** „Messwerte im Zeitraum" eines Vorfalls, Ziehen mit gedrückter Maustaste in einem Diagramm, eine
Zeile der Ereignisse oder „Gesamte Messung" setzt ihn. Diagramme, Kacheln, Soll-Ist und alle Tabellen beziehen sich
immer auf denselben Zeitraum; die Reiter nennen die Zahl ihrer Zeilen darin. Wer im Zeitraum ohne Last war, fehlt in
den Tabellen; ein Hinweis über der Tabelle sagt, wie viele von wie vielen Last hatten. Ein Messwert ohne Messpunkt im
Zeitraum steht als „○ nicht gemessen – keine Messwerte im gewählten Zeitraum", nie als „normal". Die Tabellen im
Detail einer Sitzung oder Anwendung, die Paare aus Sitzung und Anwendung zeigen, bleiben Werte der ganzen Messung und
sagen das. Alle Tabellen sind sortier- und filterbar.

Bekannte Grenze: Bei Laufwerken und Freigaben zählt ein gewählter Zeitraum auch Messpunkte mit, an denen zu wenige
Zugriffe für eine Bewertung stattfanden. Die Bewertung der ganzen Messung zählt solche Punkte nicht. Für ein Laufwerk
oder eine Freigabe kann ein Zeitraum deshalb einen Anteil über dem Soll zeigen, den die ganze Messung nicht zählt.

### Adresse, Zurück-Taste und Tastatur

- **Adresse:** Sie hält Vorfall oder Bereich, die aufgeklappten Messwerte und den Zeitraum fest, etwa
  `report.html#i=7&m=1&t0=…&t1=…` (`i` Vorfall, `a` Bereich des Zustandsbilds, `m=1` „Alle Messwerte" aufgeklappt, `t0`
  und `t1` in Millisekunden). Ein Lesezeichen oder ein Link öffnet dieselbe Stelle. Eine unbekannte Nummer oder ein
  ungültiger Zeitraum öffnet das Lagebild oder die gesamte Messung, ohne Fehler. Adressen aus früheren Berichten
  (`v=expert`, `v=guided`) öffnen weiter die passende Stelle.
- **Zurück-Taste:** Sie führt innerhalb des Berichts zurück: einen Vorfall oder Bereich öffnen und schließen, „Nächster
  Vorfall", „Alle Messwerte" auf- und zuklappen und ein gesetzter Zeitraum sind je ein Schritt. Der Fokus kehrt zu dem
  Element zurück, das den Schritt ausgelöst hat.
- **Tastatur:** Alles ist mit der Tastatur erreichbar, der Fokus ist sichtbar. Esc schließt zuerst die Erklärung eines
  Fachbegriffs, dann den geöffneten Vorfall oder Bereich; im Suchfeld leert es das Feld. In der Liste wechseln ↑, ↓,
  Pos1 und Ende zwischen den Vorfällen, Enter öffnet einen. Die Reiter wechseln mit ← und →, Pos1 und Ende. In einer
  Tabelle sortiert Enter oder die Leertaste auf einer Spaltenüberschrift, Enter auf einer Zeile öffnet ihr Detail.
- **Schmale Breite (Tablet, iPhone):** Unter 1100 Pixel stehen Liste und Vorfall nicht nebeneinander: erst Lagebild und
  Liste, nach dem Antippen der Vorfall in voller Breite mit „Zurück". Die Seite scrollt nie seitlich; breite Tabellen
  scrollen in sich, die erste Spalte bleibt stehen.
- **Bewegung:** Überblenden beim Wechsel, Gleiten der Diagramme bei neuem Zeitraum, Bestätigung an Knöpfen; jede
  Bewegung dauert unter 250 ms. Meldet das Betriebssystem „Bewegung reduzieren", bewegt sich nichts.
- **Farben:** Die Farben der aufgeteilten Diagramme sind rechnerisch auf Unterscheidbarkeit geprüft, auch bei
  Farbfehlsichtigkeit (simulierte Rot-, Grün- und Blaublindheit), und auf Kontrast zum Hintergrund. Im gewählten
  Zeitfenster behält jede Fläche die Farbe ihrer Legende.
- **Drucken:** Der Druck zeigt, was auf dem Bildschirm steht; eingeklappte Bereiche sind dabei offen, aufgeklappte
  „Alle Messwerte" drucken alle Reiter.

### Der Katalog der Anleitung

Alle Texte der Anleitung stehen in `src/guidance.de.json`, nicht im Code: Titel, Erklärungen, Wirkung, Prüfschritte,
Vorschläge, Kontakte, Fachbegriffe, die Sätze des Lagebilds, die Hinweise und die Bausteine der Texte zum Kopieren.
Eine eigene Fassung übergibt `-GuidanceFile`. Die Auswertung prüft die Datei vor dem Lesen der Aufzeichnung: Aufbau,
Pflichtfelder, bekannte Bedingungen und Platzhalter. Ein Fehler bricht mit einer Meldung ab, die Eintrag und Feld
nennt. Die verwendete Fassung steht in den Daten des Berichts.

- **Situationen:** Jeder Vorfall gehört zu genau einer Situation, etwa `cpu`, `memory`, `share`, `delay.many`,
  `chronic.network`, `crash`, `print`; was nicht passt, zu `fallback`. Ein Eintrag hat `title`, `short`, `meaning`,
  `impact`, `checks` (Text, `where`, `sign`), `remedies` (Text, `precondition`) und `contacts`.
- **Bedingungen (`when`):** Ein Element erscheint nur, wenn alle seine Bedingungen zutreffen; ein Element ohne
  Bedingung gilt immer. Bedingungen sind Tatsachen, die die Auswertung aus dem Vorfall ableitet, etwa `cause.app`
  (ein Hauptverursacher ist benannt), `cause.security`, `scan`, `endpoint.slow`, `role.<Rolle>`, `app.<Anwendung>`
  (aus `src/apps.json`), `unmeasured.<Signal>`, `skipped.<Kategorie>`, `pattern.<Muster>`, `driver.v3`,
  `driver.vendor.<Hersteller>`, `spooler.crash` oder `before` (Vorfall vor der Messung).
- **Reihenfolge:** Elemente mit zutreffender Bedingung stehen vor den allgemeinen, sonst gilt die Reihenfolge der
  Datei. Hinweise auf nicht Gemessenes und auf ein zeitliches Zusammentreffen mit einem anderen Vorfall stehen nach
  den allgemeinen Schritten. Allgemeine Elemente aus der Praxis stehen nach diesen Hinweisen.
- **Platzhalter** wie `{user}`, `{app}`, `{value}`, `{target}`, `{from}`, `{duration}`, `{endpoint}` füllt die
  Auswertung aus dem Vorfall. Fehlt ein Wert, entfällt das ganze Element; der Bericht zeigt keinen Text mit Lücke.
- **`health`** (freiwillig, an Prüfschritten und Vorschlägen): die Prüfung des Zustandsbilds, die dieselbe Frage beantwortet. Ergab
  sie „In Ordnung", steht der Schritt mit dem Ergebnis unter „Schon geprüft" statt in der Liste.
- **`impactVariants`** (freiwillig): andere Fassungen der Wirkung mit Bedingungen. Die erste, deren Bedingungen alle
  zutreffen, ersetzt `impact`; so behauptet der Satz keine Verzögerung, die nicht gemessen wurde.

**Kennung (`id`).** Ein Element darf eine feste Kennung tragen: `<Situation>.<Stichwort>`, das Stichwort aus
Kleinbuchstaben, Ziffern und Bindestrichen, höchstens 40 Zeichen, im ganzen Katalog nur einmal. Der Quellennachweis
verweist über sie auf das Element; sie bleibt dieselbe, wenn sein Text oder sein Platz in der Liste sich ändert. Im
mitgelieferten Katalog hat jedes Element mit Quelle eine Kennung. Ein eigener Katalog braucht keine, und in der
Anleitung eines Vorfalls erscheint sie nicht.

**Herkunft der Empfehlungen.** Jedes Element der Situation `print`, jedes Element aus einer Quelle der Praxis und die
Schritte zu den Standardanwendungen und zu Workspace Environment Management nennen in `source` ihre Quelle; der
Bericht zeigt sie beim Element. Die Druckempfehlungen stammen aus der Dokumentation von Microsoft, Citrix, HP,
Kyocera und Brother, die zu PrinTaurus aus den Versionshinweisen von AKI. Dazu kommen Elemente aus der Praxis (Thomas
Kötzing, Trentent Tye) und eigene Hinweise von WorkerPerf zur Auswertung. Der Nachweis
[docs/guidance/quellen.md](docs/guidance/quellen.md) nennt je Hersteller und Quelle die Dokumente mit Adresse und
Abrufdatum, welches Element sie stützen und was nicht aufgenommen wurde. Eine Empfehlung ohne belegbare Quelle steht
nicht im Katalog. Vorschläge, die eine Einstellung ändern, nennen das Master-Image oder die Richtlinie als Ort der
Änderung, weil die Zielumgebung aus nicht persistenten Servern besteht.

Zwölf Quellen aus der Praxis ergänzen die Hersteller. Ihre Elemente nennen in `source` den Zusatz „Empfehlung aus der
Praxis" und sind nie als Empfehlung eines Herstellers formuliert. Widerspricht eine Quelle aus der Praxis dem
Hersteller, gilt der Hersteller; die eine Ausnahme ist der Energiesparplan „Höchstleistung". Ein Element aus der
Praxis steht hinter den Elementen der Hersteller derselben Bedingung. Ein Element der zehn später aufgenommenen
Quellen verdrängt keinen Schritt, der vorher unter den ersten fünf Prüfschritten oder drei Vorschlägen eines Vorfalls
stand; ein Test prüft das an jedem Vorfall der Testberichte. Eine Aussage, die ein vorhandenes Element nur stützt,
steht als Satz mit dem Namen der Quelle darin.

| Quelle aus der Praxis | Thema | Grenze |
|---|---|---|
| Carl Stalhood | Anleitungen zu Citrix | Citrix-Versionen bis 2411 |
| BIS-F | Skripte zum Versiegeln des Master-Image | dokumentiert bis Windows Server 2019 |
| GO-EUC | Laborvergleiche von Einstellungen | Zahlen nur unter den Testbedingungen und in ihrem Jahr; meist ohne Schutzsoftware, viele Tests mit einer Sitzung je Maschine |
| James Kindon | Workspace Environment Management, Profilverwaltung | Zahlen nur aus einem Kundenfall, keine im Katalog; jüngste Beiträge mit eigenem Inhalt von 2023 |
| James Rankin | Messreihen zur Dauer der Anmeldung | Labor mit Windows Server 2019 oder Windows 10, nicht unter Last |
| Thomas Kötzing | Drucken, Anmeldung, Profile | meist ohne Messung; Druckregeln aus der Zeit von Windows Server 2008 R2 |
| Manuel Winkel | einzelne Themen: Teams, WEM, Beobachtungen aus Projekten | keine Messungen, oft ein einzelner Kundenfall |
| Aaron Parker | einzelne Themen: Größe und Inhalt von Profilcontainern | für FSLogix geschrieben; nur Pfade und Gründe übertragbar |
| Trentent Tye | einzelne Themen: langsame Anmeldungen | Messungen auf Windows Server 2008 R2, Mechanismus übertragbar, nicht die Zahl |
| John Billekens | einzelne Themen: Scan-Ausschlüsse der Hersteller | Sammlung, jeder Eintrag gegen das Dokument des Herstellers zu lesen |
| Guy Leech | einzelne Themen: Fehlersuche | Methode, keine Messung auf Windows Server 2022 |
| Benny Tritsch | einzelne Themen: Messung der Benutzererfahrung | nennt keine Schwellen, keine Einstellungen |

Eine Zahl aus einer Quelle der Praxis steht im Katalog nur mit ihren Bedingungen und ihrem Jahr; sie ist nie ein
Sollwert. Eine Quelle kommt nur mit Zustimmung des Auftraggebers hinzu. Der Katalog ist ein Startstand: Seine Texte
sind erst an echten Aufzeichnungen zu bewerten.

### Die Messübersicht

Unter dem Lagebild steht der Zustand des Servers über die ganze Messung: oben die Vorfälle, Dauerzustände und Ereignisse,
darunter je eine Zeile für CPU, Arbeitsspeicher, Datenträger, Dateifreigaben, Eingabeverzögerung und Zahl der Sitzungen.
Alle Zeilen teilen sich eine Zeitachse; die Zeit des gewählten Vorfalls ist in allen getönt.

- **Kurve:** der höchste Wert zu jedem Zeitpunkt (über alle Laufwerke, Freigaben oder Sitzungen). Grau liegt unter dem
  Soll, gelb und rot darüber; die gestrichelte Linie ist die Grenze zu `▲ auffällig`. Eine Lücke in der Messung ist eine
  Lücke in der Kurve. Antwortzeiten mit weniger Zugriffen als `minOps` werden nicht bewertet und nicht gezeichnet.
- **Zahlen:** Mittel, Maximum, Soll und Bewertung sind die des Soll-Ist-Vergleichs. Bewertet werden anhaltende
  Überschreitungen: Eine kurze Spitze färbt die Kurve, die Bewertung bleibt `● normal`. Die Zahl der Sitzungen hat kein
  Soll.
- **Nicht Gemessenes** steht als `○ nicht gemessen` da, ohne Kurve. Unter der Übersicht steht, wie viele der fälligen
  Takte gemessen wurden.
- **Beim Überfahren** erscheinen alle Werte dieses Zeitpunkts.

**„Messübersicht als Bild speichern"** legt Lagebild und Messübersicht als PNG ab, immer 2800 Pixel breit, gleich auf welchem Gerät. Im
Bild stehen auch Server, Zeitraum, Größe, Sollgrenzen, Vollständigkeit der Messung und das Datum des Berichts; es taugt
damit als Beleg für Ticket oder Bericht. Hinweise des Lagebilds stehen mit im Bild. Auf Telefon und Tablet öffnet sich dafür das Teilen-Menü, wo der Browser es
anbietet (nur über `https`), sonst lädt der Browser die Datei herunter. Mit dem Schalter „ohne Namen" im Lagebild
enthält das Bild weder den Namen des Servers noch den eines Benutzers, auch nicht im Dateinamen; die Meldung einer
abgebrochenen Aufzeichnung bleibt weg.

### Inhalte im Einzelnen

- **Vorfälle in der Messübersicht:** Jeder Vorfall ist eine Markierung von Beginn
  bis Ende mit Symbol und Farbe der Schwere (`▲ auffällig`, `◆ kritisch`); überlappende Vorfälle liegen in eigenen
  Zeilen. Neben der Markierung eines Vorfalls aus Ereignissen steht das Wort seiner Art (Absturz, Hänger, Dienst,
  Drucken, Profil, System); ein Vorfall aus einem einzigen Ereignis ist eine schmale Markierung an seinem Zeitpunkt.
  Dauerzustände stehen als schmale Linie darunter, Ereignisse als kleine Striche in einer gemeinsamen Zeile (Zeit und
  Text im Tooltip, die Uhrzeit dort in der Ortszeit des Ereignisses), die gemeldete Uhrzeit als senkrechte Linie. Ein
  Klick auf eine Markierung öffnet den Vorfall. Als Liste mit ihrer Gruppe stehen die Ereignisse unter „Alle Messwerte"
  im Reiter „Ereignisse". Wertet der Bericht nur einen Ausschnitt aus (`-From`, `-To`), sagt er, wie viele Ereignisse der
  Aufzeichnung außerhalb liegen.
- **Vorfallstypen:** *Engpass* – eine Ressource des Servers (CPU, Arbeitsspeicher, Datenträger, Freigabe,
  Profilcontainer) lag über dem Soll und Benutzer spürten es. *Verzögerung ohne Engpass* – Benutzer warteten,
  ohne dass der Server ausgelastet war; die Ursache liegt vermutlich in der Anwendung oder dahinter (Datenbank,
  Proxy, Netz). Ohne `Laufwerke` (`-Skip Laufwerke`) ist nicht geprüft, ob Laufwerke, Profilcontainer oder Freigaben
  langsam waren; eine solche Verzögerung heißt dann *Verzögerung ohne erkannten Engpass*, im Satz und
  im Typ. *Umfeld* – auffällig ist die Strecke zum Benutzer oder eine
  Gegenstelle, nicht der Server.
  *Vorfall aus Ereignissen* – ein Absturz, Hänger, Dienstausfall, Druck-, Profil- oder Systemfehler aus den
  Ereignisprotokollen (siehe [Vorfälle aus Ereignissen](#vorfälle-aus-ereignissen)).
- **Belege eines Vorfalls:** der Fachsatz des Vorfalls, Betroffene mit ihrer höchsten Eingabeverzögerung,
  Hauptverursacher, Verlauf der beteiligten Messwerte, je Ressource die Ranglisten der Prozesse, Anwendungen und
  Sitzungen mit Anteil und Normalwert, Prozesse mit der höchsten Eingabeverzögerung, Gegenstellen, ICA Round Trip,
  Anteil der Schutzprodukte, Ereignisse und Dauerzustände im Hintergrund. Vorfälle im Umfeld und Dauerzustände zeigen
  nur Belege ihrer eigenen Befunde (eigene Sitzung, eigene Gegenstelle), keine Ereignisse des Zeitraums. Ein
  Leistungsvorfall verweist auf die Vorfälle aus Ereignissen in seinem Zeitraum. Ein Vorfall aus Ereignissen zeigt in
  den Belegen Anzahl, Zeitraum, Benutzer und Sitzungen, Anwendung und Version, fehlerhafte Module und Fehlercodes, die
  zutreffenden Muster (oder „Kein Muster erkannt"), seine Ereignisse und die zeitgleichen Leistungsvorfälle; bei mehr
  als 50 Ereignissen stehen die ersten 49 und das letzte in der Liste, und der Bericht sagt das. Ein Klick auf einen
  Benutzer, eine Anwendung oder einen Prozess öffnet ihn unter „Alle Messwerte", ein Klick auf einen anderen
  Vorfall diesen Vorfall.
- **Fokus:** mit `-FocusUser` und `-ReportedTime` nennt der Kopf den Benutzer und die gemeldete Uhrzeit. Die
  Vorfälle des Benutzers und die Vorfälle bis 15 Minuten um die gemeldete Uhrzeit sind in der Liste und im Vorfall
  gekennzeichnet; über der Liste führen Knöpfe direkt zu den Vorfällen des Benutzers. Die Rangfolge bleibt. Liegt die gemeldete Uhrzeit in
  der Aufzeichnung, aber außerhalb des mit `-From`/`-To` gewählten Zeitraums, sagt der Kopf das und, wenn der Zeitraum
  Ereignisse der Aufzeichnung auslässt, wie viele. Ohne `Ereignisse` oder `Prozesse` sagt der Satz zum Benutzer, dass
  Abstürze und Hänger nicht gezählt sind, mit dem Grund der Kategorie.
- **Vor der Messung** (Reiter unter „Alle Messwerte"; die Vorfälle auch in der Liste): die
  Ereignisse der Tage vor dem Start, mit dem Hinweis „Für diese Zeit liegen keine Messwerte vor." Der Block nennt zwei
  Zahlen: alle Ereignisse aus diesen Tagen und davon die mit einer Vorfallsart (Absturz, Hänger, Dienst, Drucken,
  Profil, System); die Balken je Tag zählen die zweiten. Darunter stehen die Vorfälle dieser Tage mit Datum und
  Mustern (nach 20 Vorfällen gefaltet, der Rest auf Klick), ein Hinweis, wenn der Rückblick eines Protokolls
  unvollständig gelesen ist (Obergrenze, Lesefehler oder Zeitbudget), mit der Zeit seines ältesten gelesenen
  Ereignisses, damit die Tage davor nicht als ruhige Tage gelesen werden, ein Hinweis auf Datensätze und
  Meldungstexte, die der Rückblick nicht lesen konnte, und mit `-ReportedTime` vor Beginn der Messung die Ereignisse
  bis 15 Minuten um diese Uhrzeit, wenn es solche gibt. Der erste und der letzte Tag der Balken sind als „Teil des
  Tages" gekennzeichnet: Der Rückblick beginnt zur Uhrzeit des Messbeginns und endet mit ihm. Der Block sagt, was
  gelesen wurde: War der Rückblick abgeschaltet (`-Skip Rueckblick` oder `-EventLookbackDays 0`), steht nur das da,
  mit „nicht gemessen" und dem Grund; fehlt die Datei `events_before.csv`, sagt er das; konnte der Rückblick nicht
  gelesen werden, weil die Ereignisquellen nicht verfügbar waren, ebenso, jeweils ohne
  Zahlen. Waren nur einige Protokolle verfügbar, nennt er die gelesenen und die nicht gelesenen, und Zahlen, Balken
  und Vorfälle gelten nur für die gelesenen. Wurden alle Protokolle gelesen und enthalten sie keine Ereignisse, sagt
  der Block, dass in diesen Tagen keine Ereignisse der erfassten Arten in den Protokollen stehen. Aufzeichnungen im
  Format 2 haben keinen Rückblick; dort erscheint der Block nur mit Ereignissen um eine gemeldete Uhrzeit vor der
  Messung. Auf nicht persistenten Servern reicht der Rückblick nur bis zum letzten Start (siehe [1.
  Aufzeichnen](#1-aufzeichnen)).
- **Drucken** (Reiter unter „Alle Messwerte"): die Druckertreiber mit Hersteller, Version, Bauart (Typ 3 oder Typ 4),
  Isolierung und ob sie an einem Vorfall beteiligt waren („beteiligt" oder, wenn das fehlerhafte Modul zu mehreren
  Treibern gehört, „möglicherweise beteiligt"); die Druckwarteschlangen mit der höchsten Zahl wartender Aufträge und
  dem Zuwachs der Auftrags- und „nicht bereit"-Fehler während der Messung; die Prozesse der Rolle „Drucken" mit
  CPU-Höchstwert und Arbeitsspeicher am Anfang, am Ende und höchstens, ohne Bewertung. Wurde ein Druckprozess neu
  gestartet, steht er in einer Zeile: Anfang des ersten, Ende des letzten Prozesses. Ohne Treiber und Warteschlangen
  sagt der Reiter, dass die Aufzeichnung dazu nichts enthält; wurde `Drucken` weggelassen, steht bei Treibern und
  Warteschlangen „nicht gemessen".
- **Soll-Ist-Tabelle** (Reiter unter „Alle Messwerte", für den gewählten Zeitraum): je Messwert Soll, Bewertung, Ø, P95,
  Maximum, die Zeitanteile normal / auffällig / kritisch als Balken und in Zahlen, die am stärksten betroffene Instanz
  und die Herkunft des Sollwerts mit Link auf die Quelle. Nicht gemessene Werte stehen mit `○ nicht gemessen` und dem
  Grund darin. Bei Messwerten mit mehreren Instanzen (Sitzungen, Laufwerke, Freigaben, Gegenstellen) gelten Ø, P95 und
  Maximum für die jeweils schlechteste Instanz je Zeitpunkt.
- **Bewertung von Kacheln und Tabellenzeilen:** eine Regel für Kacheln, Tabelle und Vorfälle. `◆ kritisch` oder
  `▲ auffällig` ist ein Messwert nur, wenn er einen Befund hat, also die Schwelle so lange überschritten war, wie
  `minTicks` verlangt. Einzelne Überschreitungen darunter lassen die Bewertung bei `● normal` und stehen als
  „einzelne Überschreitungen" dabei; die Zeitanteile und das Maximum zeigen sie weiterhin.
- **Ohne Vorfall** sagt der Bericht das ausdrücklich: im Lagebild „Keine Störung erkannt.", in „Was wurde gemessen, was
  nicht" und über den Kacheln „Keine Schwelle wurde überschritten." oder, wenn einzelne Werte
  über einer Schwelle lagen, ohne einen Befund zu bilden, „Kein Vorfall. Einzelne Überschreitungen ohne Befund …"
  mit Messwert und Maximum. Dazu listet er die gemessenen und die nicht gemessenen Werte; unter „Nicht gemessen"
  stehen zuerst die mit `-Skip` weggelassenen Kategorien. Ohne `Ereignisse` heißt der Satz im Lagebild „In den gemessenen
  Werten keine Störung erkannt; Vorfälle aus Ereignissen wurden nicht erfasst. …" und die Zählung über der
  Liste „Keine Vorfälle aus den gemessenen Werten; Vorfälle aus Ereignissen wurden nicht erfasst (-Skip
  Ereignisse)."; mit Vorfällen hängt sie den zweiten Teil an die Zählung an.
- **Nicht gemessen:** Fehlt die Eingabeverzögerung, sagt ein Vorfall „Eingabeverzögerung nicht gemessen; betroffene
  Sitzungen sind nicht bestimmbar." Die Wirkung eines Engpasses sagt dann nur, dass Benutzer verzögert gewesen sein
  können. Fehlt der Messwert einer Ressource des Servers, schließt eine „Verzögerung ohne Engpass" einen Engpass dort
  nicht aus und nennt die fehlenden Messwerte.
- **Weggelassene Kategorien (`-Skip`):** Der Kopf nennt sie unter dem Untertitel („○ Nicht gemessen (-Skip): Prozesse,
  Rückblick"), ein Hinweis unter dem Lagebild ebenso. Der Satz im Lagebild nennt keine Zahl einer weggelassenen
  Kategorie und endet mit „Nicht gemessen: …". Die Liste sagt beim
  Verursacher „○ nicht gemessen", wo er von der Kategorie abhängt. An jeder Stelle, die von einer weggelassenen
  Kategorie abhängt, steht „○ nicht gemessen – <Grund> (-Skip <Kategorie>)" statt einer leeren Tabelle, eines leeren
  Diagramms oder „keine": ohne `Prozesse` die Reiter Anwendungen und Prozesse, die gestapelten Diagramme, die
  Hauptanwendung, die Ressourcen der Sitzungen (in der Tabelle „–", im Detail einer Sitzung CPU, Arbeitsspeicher, I/O,
  Anwendungen und Prozesse), in einem Vorfall die Schutzprodukte und die Prozesse mit der höchsten Eingabeverzögerung
  (den Verursacher nennt der Satz), die Prozesse der Rolle Drucken und im Fuß die Prozesszahlen und der Anteil von
  WorkerPerf; ohne `Laufwerke` die Diagramme der Laufwerke und der Freigaben und im Detail einer Sitzung die
  Antwortzeit des Profilcontainers; ohne `Citrix` im Detail einer Sitzung ICA Round Trip und die Citrix-Messwerte und
  in einem Vorfall den ICA Round Trip; ohne `Gegenstellen` das Diagramm der Gegenstellen und die Gegenstellen eines
  Vorfalls; ohne `Ereignisse` eine Zeile der Messübersicht, die Sitzungsereignisse, „Ereignisse im Fenster" und die
  Ereignisprotokolle unter „Messqualität"; ohne `Rueckblick` den Reiter und den Bereich „Vor der Messung"; ohne
  `Drucken` im Reiter „Drucken" Treiber und Warteschlangen. Ob ein Druckertreiber an einem Vorfall beteiligt war,
  prüft der Bericht an den Vorfällen während und vor der Messung: Fehlt `Ereignisse`, heißt es „nein (vor der
  Messung)", fehlt `Rueckblick`, „nein (während der Messung)", fehlen beide, steht statt „nein" ein „–", jeweils mit
  dem Grund unter der Tabelle. Unter „Grenzen der Aussage" entfallen die Sätze zu Kategorien, die nicht gemessen
  wurden. Nichts davon zählt als unauffällig: In der Soll-Ist-Tabelle und den Kacheln stehen die Messwerte einer
  weggelassenen Kategorie als „○ nicht gemessen" mit dem Vermerk `abgeschaltet (-Skip <Kategorie>)`; sie gelten weder
  als erfüllt noch als verletzt. Der Hauptverursacher eines Engpasses heißt ohne `Prozesse` „Kein Hauptverursacher
  ermittelt: Prozesse wurden bei dieser Messung nicht erfasst." Ein Muster eines Vorfalls aus Ereignissen, das eine
  weggelassene Kategorie bräuchte, steht als „nicht geprüft: …" (etwa „Bezug zu einem Druckertreiber (Drucken nicht
  gemessen)") und nie als „Kein Muster erkannt"; fehlen mehrere der Kategorien, mit deren Vorfällen ein Absturz
  zusammentreffen könnte, nennt eine Aussage sie zusammen („Zusammentreffen mit Vorfällen der Kategorien Laufwerke,
  Citrix, Gegenstellen (nicht gemessen)"). Ohne `Prozesse` sagt ein Absturz nichts über seine Sitzung, auch nicht
  „Sitzung nicht ermittelt".
- **Messqualität** (Reiter unter „Alle Messwerte"): verspätete oder ausgelassene
  Takte, Messdauer, Zeit im Verdichtungsmodus, Anteil des Collectors, Lastgrenze, übersprungene unlesbare Zeilen (auch der
  Ereignis- und Druckdateien), ein unvollständig gelesener Rückblick, je Ereignisprotokoll nicht aufgezeichnete
  Ereignisse, übersprungene Datensätze und nicht lesbare Meldungstexte, und fehlgeschlagene Abfragen der Datenquelle.
  Der Kopf des Berichts und ein Hinweis unter dem Lagebild sagen, wenn eine Aufzeichnung nicht regulär oder mit einem
  Fehler endete.

### Vorfälle aus Ereignissen

Die Auswertung bildet aus den Ereignissen eigene Vorfälle:

| Art | entsteht, wenn |
|---|---|
| Anwendungsabsturz | eine Anwendung stürzt in einer Benutzersitzung ab; ein einzelner Absturz genügt, auch wenn die Sitzung nicht ermittelt ist (in der Messzeit und in den Tagen davor); in Sitzung 0 ab dem zweiten Absturz derselben Anwendung |
| Anwendungshänger | eine Anwendung reagierte in einer Benutzersitzung nicht und wurde beendet; sonst wie beim Absturz |
| Dienstausfall | ein wichtiger Dienst endete unerwartet (Liste in `events.json`), oder ein beliebiger Dienst mindestens zweimal |
| Druckproblem | Treiberfehler, fehlgeschlagene Aufträge oder Ausfall der Druckwarteschlange; ein Absturz der Druckwarteschlange zählt hierher |
| Profilproblem | ein Profil ließ sich nicht laden oder entladen, oder die Profilverwaltung von Citrix meldet einen Fehler |
| Systemfehler | Datenträger- oder Dateisystemfehler, Speichermangel-Warnung, Verbindungsabbruch zum Dateiserver (jeweils ab der Ebene Warnung) |

Ohne Vorfall, nur in der Ereignisliste, stehen: fehlgeschlagene Namensauflösung eines Dateiservers (SMB-Client
30800, „Namensauflösung fehlgeschlagen"; sie sagt, dass ein Name nicht auflösbar war, nicht, dass eine Verbindung
abbrach), fehlgeschlagene Treiberimporte (Druckdienst 600, 601) und Warnungen der Citrix-Profilverwaltung („Warnung
der Profilverwaltung"). Sie sind auch kein Begleitereignis („zeitnah") eines Vorfalls.

Zur Sitzung eines Absturzes oder Hängers kennt die Auswertung drei Fälle: Sitzung 0 (die Dienste; der Satz sagt
„Ohne Benutzersitzung."), eine bekannte Sitzung, und eine unbekannte: das Ereignis nennt weder Sitzung noch Konto,
und in der Messzeit fand sich kein Prozess mit seiner PID. Dann sagt der Satz „Sitzung nicht ermittelt." Ist die
Sitzung nicht ermittelt, bildet schon der einzelne Absturz oder Hänger einen Vorfall (`▲ auffällig`), in der
Messzeit wie in den Tagen davor, je Anwendung zusammengefasst wie die anderen. In der Messzeit geschieht das bei einem
Prozess, der zwischen zwei Schnappschüssen startete und abstürzte, und ohne `Prozesse` bei jedem. In den Tagen vor
der Messung ist es der Normalfall, wenn die Absturzereignisse kein Konto tragen (das klassische `Application Error`
1000 schreibt keines). **Auf solchen Servern können die Muster „viele Benutzer" und „ein Benutzer" für die Tage vor
der Messung nicht anschlagen**, weil kein Benutzer bekannt ist.

Abstürze und Hänger in Sitzung 0 (ohne Benutzersitzung) bilden erst ab dem zweiten Mal derselben Anwendung einen
Vorfall, in der Messzeit wie davor; ein einzelner steht in der Messzeit nur als Ereignis in der Messübersicht. Konten,
die keine Person sind, gelten dabei nie als Benutzer: System- und Dienstkonten wie `SYSTEM`, `DWM-1` oder
Computerkonten `NAME$` (`nonPersonAccounts` in `events.json`) und die Konten virtueller Domänen wie `NT
SERVICE\MSSQLSERVER` oder `IIS APPPOOL\DefaultAppPool` (`nonPersonDomains`). Ereignisse derselben Art und desselben
Schlüssels (Anwendung, Dienst, Treiber oder Drucker, Quelle, betroffenes Laufwerk oder Server) gehören zu einem
Vorfall, solange zwischen zwei aufeinanderfolgenden höchstens 30 Minuten liegen (`eventGroupMinutes` in
`thresholds.json`). Ein Vorfall nennt Anzahl, Zeitraum, Benutzer, Versionen der Anwendung, fehlerhafte Module mit
Anzahl und ob es immer dasselbe war („immer dasselbe" nur, wenn mehr als ein Ereignis das Modul nennt), und die
Fehlercodes mit einer Erklärung in Alltagssprache. In einer Benutzersitzung gilt er als `◆ kritisch`, sonst als `▲
auffällig`. Sitzungsereignisse bilden keine Vorfälle; sie stehen in der Messübersicht und bei der Sitzung.

Für jeden Vorfall prüft die Auswertung diese Muster und nennt alle, die zutreffen:

| Muster | trifft zu, wenn | Aussage im Bericht |
|---|---|---|
| Speichermangel | nur bei Absturz, Hänger, Dienstausfall und dem Druckproblem eines Druckprozesses: Arbeitsspeicher oder zugesagter Speicher lag so viele Takte in Folge über der kritischen Schwelle, wie der Messwert für einen Befund verlangt (`minTicks`), der letzte davon in den 5 Minuten vor einem Ereignis, oder Windows warnte im selben Zeitraum vor Speichermangel | „Kann Folge des Speichermangels sein."; „Wahrscheinlich Folge des Speichermangels." nur, wenn der Fehlercode selbst Speichermangel sagt (`memory` in `errorCodes` von `events.json`, heute `0xc0000017`); trifft es nicht auf alle Ereignisse zu, mit dem Anteil („2 von 5 bei Speichermangel: …") |
| nach Hänger | dieselbe Anwendung hing in derselben Sitzung höchstens 2 Minuten vor dem Absturz | „Wurde nach Nichtreagieren beendet." |
| gemeinsames Modul | mindestens zwei verschiedene Anwendungen stürzen im selben Modul ab, und das Modul ist kein allgemeines Systemmodul (Liste in `events.json`) | „Ursache liegt wahrscheinlich im Modul … (betrifft …)."; steht daneben Speichermangel: „Das Modul … spricht für eine gemeinsame Ursache (betrifft …)." |
| Druckertreiber | das fehlerhafte Modul ist eine Datei eines installierten Druckertreibers und kein allgemeines Systemmodul (eine Laufzeitbibliothek, die ein Treiber mitbringt, macht ihn nicht beteiligt) | „Das Modul … gehört zum Druckertreiber …"; gehört es zu mehreren Treibern, sagt der Bericht, dass nicht bestimmbar ist, welcher beteiligt war |
| Schutzsoftware | das fehlerhafte Modul gehört laut `roles.json` zur Schutzsoftware und ist kein allgemeines Systemmodul | „Das Modul … gehört zur Schutzsoftware …" |
| viele Benutzer | mindestens drei Benutzer, dieselbe Anwendung | „… Benutzer betroffen: spricht für Installation oder Update." |
| ein Benutzer | ein Benutzer, mindestens drei Ereignisse | „Nur … betroffen, …-mal: spricht für Profil oder Daten dieses Benutzers." |
| zeitnah | ein Datenträger-, Dateiserver-, Profil- oder Schutzsoftware-Ereignis höchstens 2 Minuten vor oder nach einem Ereignis des Vorfalls | „Zeitnah: …" mit Uhrzeit |
| zeitgleich | ein Ereignis des Vorfalls liegt im Zeitraum eines Leistungsvorfalls (ein Vorfall über Stunden ist nicht schon deshalb zeitgleich, weil sein Zeitraum einen Leistungsvorfall umspannt) | „Zeitgleich mit Vorfall …"; beide Vorfälle verweisen aufeinander |

Trifft kein Muster zu, sagt der Bericht „Kein Muster erkannt." und nennt keine Ursache. **Die Muster sind Hinweise,
kein Beweis:** Sie zeigen, was in den Daten zusammentrifft, und formulieren vorsichtig („wahrscheinlich",
„spricht für"); die Auswertung wählt unter mehreren zutreffenden Mustern keines aus. Für die Tage vor der Messung
gelten nur die Muster ohne Messwerte (alle außer Speichermangel und zeitgleich). Die Zeitabstände stehen in
`thresholds.json`, die Listen der Protokolle, Kennungen, wichtigen Dienste, Systemmodule und Fehlercodes in
`events.json`.

### Lesehilfe zu den Messwerten

- **CPU %** ist immer auf die gesamte Kapazität des Servers bezogen (alle logischen CPUs = 100 %).
  Die Werte aller Prozesse summieren sich damit zur Auslastung des Servers.
- **CPU-Zeit s** sind tatsächlich verbrauchte CPU-Sekunden; **CPU-Anteil %** ist der Anteil an der
  von allen Prozessen zusammen verbrauchten CPU-Zeit.
- **RAM** ist die Summe der Working Sets. Gemeinsam genutzte Seiten (DLLs) werden dabei mehrfach
  gezählt – die Summe über alle Sitzungen kann über dem physisch belegten Speicher liegen.
  **Commit** (Private Bytes) ist die belastbarere Größe für Sizing-Fragen.
- **Von Datenträger gelesene Seiten** (`Pages Input/sec`) steigen auch bei freiem Speicher stark, wenn Programme
  starten oder Dateien über das Speicherabbild gelesen werden (etwa Ereignisprotokolle). Allein bilden sie deshalb
  keinen Engpass; ein Arbeitsspeicher-Engpass entsteht nur, wenn zugleich RAM- oder Commit-Auslastung auffällig ist.
  In der Tabelle der Signale bleiben sie sichtbar.
- **I/O** umfasst alle Lese-/Schreibvorgänge eines Prozesses (Datei, Netzwerk, Geräte).
- **Ø (Mittelwert über die Zeit):** In den Tabellen der Sitzungen, Anwendungen und Prozesse ist Ø ein Mittelwert
  über die Zeit. Jeder Schnappschuss steht für die Zeit seit dem vorigen. Während eines Vorfalls folgen die
  Schnappschüsse dichter aufeinander (alle 6 statt alle 15 Sekunden); ein einfacher Mittelwert der Schnappschüsse
  würde die Vorfälle deshalb zu stark gewichten. So gerechnet sind CPU Ø, RAM Ø, die Zahl der Prozesse oder
  gleichzeitigen Instanzen und ICA RTT Ø, bei Sitzungen über die Zeit ihrer Anwesenheit, bei Prozessen über ihre
  Laufzeit. P95 und Max sind Werte der Schnappschüsse, CPU-Zeit und I/O Summen. Für einen gewählten Zeitraum rechnet
  die Seite dieselben Werte aus den Verläufen; für die gesamte Messung ergeben sich die Werte der Auswertung.
- **Eingabeverzögerung** ist die Zeit, die eine Eingabe des Benutzers (Taste, Maus) wartet, bis die Anwendung
  sie verarbeitet – die Messgröße für „alles war zäh". Prozesse, die als SYSTEM laufen, sind nicht enthalten.
- **Dauerzustand** ist ein Befund, der länger als 15 Minuten anhält, etwa eine dauerhaft langsame Netzstrecke
  eines Benutzers. Er steht als eigener Vorfall am Ende der Rangfolge und als Hintergrund bei den Vorfällen, in deren
  Zeitraum er fortbesteht (der Dauerzustand einer Sitzung nur bei Vorfällen dieser Sitzung).
- **Hauptverursacher** ist die Anwendung in einer Sitzung mit dem größten Anteil an der führenden Ressource des
  Vorfalls – genannt erst ab einem Anteil von 10 %. Erreicht ihn niemand, sagt der Bericht das („Kein einzelner
  Hauptverursacher …"). Beim Arbeitsspeicher zählt der höchste Stand des Working Set im Fenster, sodass auch ein
  Prozess genannt wird, der mit dem Vorfall endet.
- **Begleiter** ist ein Schutzprodukt (etwa Microsoft Defender), das in einem Vorfall mindestens 10 % der
  Last trägt, weil es die Dateien des eigentlichen Verursachers prüft. Der Bericht nennt dann auch den größten
  I/O-Erzeuger im Fenster; meist hilft ein Scan-Ausschluss. Hat das Schutzprodukt selbst den größten Anteil, heißt
  es **größter Verbraucher**: Lief im Fenster ein Virenscan, rät der Bericht, Zeitplan und Umfang des Scans zu
  prüfen, sonst die Scan-Ausschlüsse. Ohne `Ereignisse` ist kein Virenscan bekannt; dann sagt er, dass nicht erfasst
  ist, ob einer lief, und rät zu beidem.
- **Ursache als Vermutung:** Was die Messung nicht belegen kann, sagt der Bericht als Vermutung. Bei einer
  Verzögerung ohne Engpass liegt die Ursache „vermutlich außerhalb des Servers oder in der Anwendung selbst"; die
  Muster der Vorfälle aus Ereignissen sagen „wahrscheinlich" oder „spricht für". Ein zeitliches Zusammentreffen ist
  kein Beweis für Ursache und Wirkung.
- **Normalwert** („sonst … %") ist der Anteil desselben Prozesses, derselben Anwendung oder Sitzung außerhalb
  der Vorfälle (Dauerzustände ausgenommen); ohne solche Messungen steht ein Strich. Ein hoher Anteil mit
  niedrigem Normalwert zeigt einen Ausreißer, ein hoher Anteil mit gleich hohem Normalwert einen gewohnten
  Großverbraucher.
- Prozesse, die zwischen zwei Schnappschüssen starten *und* enden, werden nicht erfasst; für einen beendeten
  Prozess fehlt der Verbrauch seit dem letzten Schnappschuss. Ein Prozess, der im Intervall startet, bekommt
  seine bis dahin verbrauchte CPU-Zeit diesem Intervall zugerechnet.
- **Schwellwerte** stehen mit Herkunft und Quelle in `src\thresholds.json`. Alle Werte sind Startwerte. Die
  Citrix-Werte (CPU- und RAM-Auslastung, ICA Round Trip, ICA-Netzwerklatenz) stammen aus Suchtreffern zur
  Citrix-Dokumentation, nicht aus deren Volltext; sie sind dort und im Bericht entsprechend gekennzeichnet und
  vor produktiver Nutzung zu prüfen.

## Datenformat

Je Lauf ein Ordner mit (Format 3):

| Datei | Zeilen | Inhalt |
|---|---|---|
| `meta.json` | – | Formatversion, Name des Servers (`Computer`), Betriebssystem, CPUs, RAM, Takte, Start/Ende, Endegrund (`EndReason`, bei `error` mit `EndMessage`), Collector-PID, Lastgrenze (`LoadGuard`: `LimitPct`, `ThrottledSeconds`, `Changes` mit Zeit, Faktor und gemessener CPU; `null` beim Schnelllauf), Gegenstellen, verfügbare Datenquellen (`Sources`; bei `process` nennt `Method` den Weg der Prozessliste, `native` oder `wmi`; ein Ereignisprotokoll, das während der Aufzeichnung nicht lesbar war, mit `ReadFailed`, ein abgeschaltetes, das nur der Rückblick las, mit `LookbackRead`), Fehler der Datenquelle je Quelle (`SourceErrors`; ein nicht lesbares Ereignisprotokoll als `events.<Protokoll>` bzw. `eventsbefore.<Protokoll>`), Tage des Rückblicks (`EventLookbackDays`) und die Protokolle, deren Rückblick unvollständig ist (`LookbackCapped`), und je Protokoll die Zähler `EventReadCounts` (`SkippedRecords`: nicht lesbare Datensätze, `UnformattedMessages`: Meldungstexte, die sich nicht formatieren ließen, `DroppedEvents`: Ereignisse über der Obergrenze eines Abrufs, je Abruf bis 1000 gezählt, also mindestens so viele) und dieselben Zähler nach dem Rückblick (`LookbackReadCounts`). Die Felder nach `EventLookbackDays` sind beim Lesen freiwillig; dazu die mit `-Skip` weggelassenen Kategorien (`Skip`, eine Liste von Kategorienamen, ohne `-Skip` leer; fehlt das Feld, gilt die Aufzeichnung als vollständig gemessen) |
| `thresholds.json` | – | Kopie der Schwellwerte, mit denen aufgezeichnet wurde |
| `ticks.csv` | je Takt | CPU %, Warteschlange, entzogene CPU-Zeit, Speicher, Commit, Paging, Datenträger, Netzwerk, Verdichtung; am Ende acht Spalten, die einer älteren Aufzeichnung fehlen dürfen: stärkster logischer Prozessor, Zahl der vollen logischen Prozessoren, Leistungsanteil, geleistete Arbeit, ausgelagerte Seiten; Überlaufdatei des Schreibcaches von MCS, freier Platz und Größe des Cache-Laufwerks (MB) |
| `volumes.csv` | je Takt × Laufwerk | Antwortzeiten, Operationen und Durchsatz je Laufwerk und Profilcontainer |
| `shares.csv` | je Takt × Freigabe | Antwortzeiten, Operationen und Durchsatz je SMB-Freigabe |
| `inputdelay.csv` | je Takt × Sitzung | höchste Eingabeverzögerung der Sitzung |
| `inputdelay_proc.csv` | je Takt × Prozess | Eingabeverzögerung je Prozess (ab 50 ms) |
| `snapshots.csv` | je Schnappschuss | Nummer `P`, Takt `T`, Art (`K` Stützpunkt, `R` regulär, `B` verdichtet), Sitzungs- und Prozesszahl |
| `sessions.csv` | je Schnappschuss × Sitzung | Benutzer, Domäne, Zustand, Client, Anmeldezeit, Leerlauf |
| `procinfo.csv` | je Prozessinstanz | Schlüssel `K`, PID, Name, Sitzung, Startzeit, Pfad, Dienste, optional Befehlszeile |
| `processes.csv` | je Schnappschuss × geändertem Prozess | CPU-ms, Working Set, Private Bytes, I/O im Intervall, Handles, Threads; im Stützpunkt alle Prozesse |
| `procend.csv` | je beendetem Prozess | Schnappschuss und Schlüssel `K` |
| `citrix.csv` | je Schnappschuss × Sitzung × Messwert | Citrix-WMI-Werte (z. B. `RoundtripTime`) |
| `probes.csv` | je Probe | Verbindungszeit je Gegenstelle; bei einem Fehler die Fehlerklasse und die Dauer bis zum Abbruch |
| `events.csv` | je Ereignis der Messzeit | `Timestamp`, `Log`, `Source`, `EventId`, `Level`, `Group`, `Kind`, `App`, `AppVersion`, `Module`, `ModuleVersion`, `Code`, `Pid`, `SessionId`, `User`, `Printer`, `Driver`, `Service`, `Object`, `Text` (erste Zeile, höchstens 300 Zeichen) |
| `events_before.csv` | je Ereignis der Tage vor der Messung | dieselben Spalten wie `events.csv`; ohne Sitzungsereignisse |
| `printdrivers.csv` | je Druckertreiber, einmal beim Start | `Name`, `Manufacturer`, `Version`, `Type` (3 oder 4), `Isolation` (`none`, `shared`, `isolated`), `Files` (nur Dateinamen, mit `;` getrennt) |
| `health.json` | einmal beim Start | das Zustandsbild: Lesezeitpunkt, Dauer und je Bereich Status und gelesene Werte mit Zustand (gelesen, nicht vorhanden, nicht lesbar mit Grund); Fakten, keine Einstufung. Fehlt die Datei und nennt `Skip` die Kategorie nicht, gilt die Aufzeichnung als „Zustandsbild nicht erfasst". Pfade, Server-, Freigaben- und Kontonamen stehen unverändert darin |
| `apps.json` | einmal beim Start | Kopie der Anwendungsliste, mit der aufgezeichnet wurde (ohne `-Skip Zustand`) |
| `printqueues.csv` | je Warteschlange beim ersten Auftreten und bei jedem regulären Schnappschuss, an dem sich ein Wert geändert hat | `Timestamp`, `Queue`, wartende Aufträge (`Jobs`), Zählerstände der Auftragsfehler (`JobErrors`) und der „nicht bereit"-Fehler (`NotReadyErrors`); eine Zeile gilt bis zur nächsten derselben Warteschlange. Höchstwert und Zuwachs der Fehler sind dieselben wie aus einer Zeile je Schnappschuss; für einen Ausschnitt nimmt die Auswertung die letzte Zeile davor als Ausgangsstand |

Die Dateien einer mit `-Skip` weggelassenen Kategorie werden nicht angelegt (etwa `processes.csv`, `procinfo.csv`,
`procend.csv` und `inputdelay_proc.csv` ohne `Prozesse`, `health.json` und `apps.json` ohne `Zustand`). Ein Schnelllauf
(`-HealthOnly`) schreibt nur `health.json`, `events_before.csv`, `printdrivers.csv`, `apps.json` und `meta.json`. Eine
Messung legt die Basis (`ticks.csv`, `inputdelay.csv`, `snapshots.csv`, `sessions.csv`, `meta.json`,
`thresholds.json`) immer an. Das Format bleibt 3.

`T` ist die laufende Nummer des Takts, `P` die des Schnappschusses, `K` verweist auf `procinfo.csv`.
Die CSVs lassen sich auch direkt in Excel, Power BI o. ä. weiterverwenden – in Excel über den Import (*Daten → Aus
Text/CSV*), nicht per Doppelklick: Ein Wert, der mit `=`, `+`, `-` oder `@` beginnt (das kann auch ein Meldungstext
eines Ereignisses sein), würde sonst als Formel gelesen. Die Auswertung liest die Formate 2 und 3
und nennt bei einem anderen die gelesenen Versionen. Aufzeichnungen im Format 2 bleiben damit auswertbar: Ihre
`events.csv` hat nur die Spalten Zeit, Quelle, Kennung, Art und Text; die neuen Spalten gelten dort als leer, und es
gibt keinen Rückblick, keine Treiberliste und keine Warteschlangen. Defender- und AppLocker-Ereignisse erscheinen
wie bisher.

**Größenordnung:** Die simulierte Stunde (25 Sitzungen, rund 280 Prozesse) belegt etwa 5 MB;
Prozesszeilen entstehen nur für Prozesse, die sich seit dem letzten Schnappschuss verändert haben.

## Datenquellen

| Bereich | Quelle | Stand |
|---|---|---|
| Alle Signale | Simulation: festes 60-Minuten-Drehbuch mit acht Leistungsvorfällen, vier Vorfällen aus Ereignissen und einer Warnung zum Cache-Laufwerk, dazu Sitzungs- und Defender-/AppLocker-Ereignisse, ein Rückblick über sieben Tage mit vier Vorfällen (einer davon ein Absturz ohne Sitzung), Treiberliste und Warteschlangen (`-Simulate`) | vorhanden, in den Tests geprüft |
| Verfügbarkeit der Quellen auf einem VDA | Quellen-Prüfskript `Test-WorkerPerfSources.ps1` | auf einem VDA gelaufen (Windows Server 2022, de-DE, VMware, Citrix), zweimal: mit angemeldeten Benutzern und fast leer |
| Windows-Datenquelle des Collectors | `src/WorkerPerf.Sources.Windows.ps1`, Quellen in der Tabelle unten | unter Linux mit nachgestellten Windows-Aufrufen getestet; **auf dem Test-Server gelaufen** (drei Läufe), siehe [Offene Punkte](#offene-punkte) |
| Ereignisprotokolle, Rückblick, Druckertreiber, Druckwarteschlangen | Windows-Datenquelle, Quellen in der Tabelle unten | nach Prüfergebnis; auf dem Test-Server mitgelaufen, im Einzelnen nicht nachgeprüft |
| Zustandsbild (elf Bereiche, siehe [Zustandsbild](#zustandsbild)) | Windows-Datenquelle: lokale CIM-Abfragen, Registrierung (`HKLM`, lesend), Ereignisprotokolle, Dateiversionen, lokale Aufgabenplanung; Anwendungen nach `src/apps.json`; die Simulation liefert ein erfundenes Zustandsbild | mit nachgestellten Windows-Aufrufen getestet; **auf dem Test-Server gelesen** (zwei Läufe) |

Die Windows-Datenquelle liest die Leistungsindikatoren über die .NET-Schnittstelle
`System.Diagnostics.PerformanceCounterCategory` mit den **englischen** Namen. Das funktioniert unabhängig von
der Sprache der Oberfläche; auf dem geprüften deutschen VDA lieferte dieser Weg für jede Kategorie Werte. Die
Werte des schnellen Takts entstehen aus zwei Lesungen im Abstand eines Takts (`CounterSample.Calculate`); die
Zähler der Kategorie `ICA Session` sind Momentanwerte und werden einmal je Schnappschuss gelesen.

| Signal | Quelle (Kategorie / Zähler, Klasse) | Ergebnis des Prüfskripts |
|---|---|---|
| CPU-Auslastung | `Processor Information` / `% Processor Time`, Instanz `_Total` | vorhanden |
| Prozessor-Warteschlange | `System` / `Processor Queue Length` | vorhanden |
| Entzogene CPU-Zeit | `VM Processor` / `CPU stolen time` (VMware Tools), einzige Instanz `_Total` | vorhanden; Zählertyp `Timer100Ns`, der Rohwert wächst aber wie Millisekunden. Der Collector rechnet ihn als Millisekunden entzogener Zeit je Sekunde Laufzeit in Prozent um und teilt `_Total` durch die Zahl der logischen Prozessoren (Prozent je vCPU). Einheit und Bezug sind nicht bestätigt (siehe Offene Punkte) |
| Arbeitsspeicher | `Memory` / `Available Bytes`, `Committed Bytes`, `Commit Limit`, `Pages Input/sec` | vorhanden |
| Datenträger gesamt | `PhysicalDisk` / Bytes, Zugriffe und Warteschlange, Instanz `_Total` | vorhanden |
| Netzwerk | `Network Interface` / `Bytes Received/sec`, `Bytes Sent/sec`, Summe aller Adapter | vorhanden |
| Antwortzeit je Laufwerk | `LogicalDisk` / `Avg. Disk sec/Read`, `Avg. Disk sec/Write`, Zugriffe, Bytes, Warteschlange | vorhanden; eingebundene Profilcontainer erscheinen als eigene Instanz unter ihrem Einhängepfad |
| Antwortzeit je Freigabe | `SMB Client Shares` / `Avg. sec/Read`, `Avg. sec/Write`, Anfragen, Bytes | vorhanden; Instanzen heißen `\server\freigabe` mit einem Schrägstrich, `shares.csv` schreibt `\\server\freigabe` |
| Eingabeverzögerung je Sitzung | `User Input Delay per Session` / `Max Input Delay`, Instanz = Sitzungs-ID | vorhanden; Zählertyp `AverageCount64` (siehe unten) |
| Eingabeverzögerung je Prozess | `User Input Delay per Process` / `Max Input Delay`, Instanz `<Sitzung>:<PID> <Name>` | vorhanden |
| ICA-Latenz | `ICA Session` / `Latency - Last Recorded` (und weitere Zähler nach `-CitrixMetricFilter`), Instanz `<WinStation> (<Benutzer>)` | vorhanden; ohne verbundene ICA-Sitzung hat die Kategorie keine Instanzen |
| ICA Round Trip | `root\citrix\euem` / `Citrix_Euem_RoundTrip` (`RoundtripTime`, `NetworkLatency`) | Klasse vorhanden; Werte zeigte das Prüfskript nicht |
| Profilcontainer | `MSFT_Disk` mit `BusType` 15, Partitionen und Zugriffspfade | vorhanden: Citrix Profile Management, drei Container je Benutzer; Speicherort und Einhängepfad nennen beide den Benutzer |
| Schreibcache von MCS (`mcs.cache`) | Datei `mcsdif.vhdx` im Stammverzeichnis eines fest eingebauten Laufwerks: Größe aus dem Verzeichniseintrag (die Datei wird nicht geöffnet), freier Platz und Größe des Laufwerks; je Takt | auf einem Server mit MCS I/O geprüft (30.11.2026): Datei auf `D:` (Bezeichnung `MCSWCDisk`), Größe bei laufendem Server lesbar; Leistungsindikatoren „Citrix MCS“ hatte der Server nicht. Ohne die Datei ist die Quelle nicht verfügbar, und der Bericht zeigt nichts dazu |
| Prozesse, Dienste, Sitzungen | `NtQuerySystemInformation` (Ersatz: `Win32_Process`; Befehlszeilen immer von dort), `Win32_Service`, WTS-Schnittstelle | `Win32_Process`, `Win32_Service` und WTS vorhanden; die Prozessabfrage über WMI dauerte bei 800 Prozessen etwa 0,4 s. Die direkte Abfrage ist auf einem echten Server noch nicht gelaufen: Der Collector prüft sie beim Start am eigenen Prozess und weicht sonst auf WMI aus |
| Ereignisprotokolle | die Protokolle, Quellen und Kennungen aus `events.json` (Tabelle unten) über `EventLogReader` (wie das Prüfskript): je Protokollname eine strukturierte XML-Abfrage, darin je Quelle eine Auswahl mit ihren Kennungen (höchstens 12 je Auswahl, also höchstens 20 Ausdrücke) und, wo der Eintrag sie nennt, ihren Ebenen, und den Zeitgrenzen als UTC-Zeitpunkte (`Get-WinEvent -FilterHashtable` würde die Zeitgrenzen als Ortszeit lesen); die Felder aus `ToXml()`, der Meldungstext aus `FormatDescription()`, der Benutzer aus den Datenfeldern, sonst aus dem Konto im Systemteil des Ereignisses. Ein Protokoll, für das `events.json` keinen Eintrag hat, wird nicht geöffnet | nach Prüfergebnis; auf dem Test-Server mitgelaufen, im Einzelnen nicht nachgeprüft. Ein vorhandenes, aber abgeschaltetes Protokoll ist für die Messzeit „Protokoll abgeschaltet"; der Rückblick liest die Ereignisse, die es noch enthält (dass das bei einem abgeschalteten Protokoll geht, ist nicht auf einem Server geprüft); der Collector schaltet es nicht ein. Scheitert die Abfrage eines vorhandenen Protokolls oder schlagen drei Datensätze in Folge fehl, endet das Lesen dieses Protokolls; das steht einmal je Protokoll mit der Fehlerklasse in `meta.json` (`SourceErrors`) und auf der Konsole. Ein einzelner nicht lesbarer Datensatz wird übersprungen, ein nicht formatierbarer Meldungstext bleibt leer; beides zählt `EventReadCounts` |
| Rückblick | dieselben Abfragen über `-EventLookbackDays` Tage, ohne Sitzungsprotokoll, die neuesten höchstens 2000 Ereignisse je Protokoll; ein Zeitbudget von 60 s, geprüft vor jedem Protokoll und zwischen seinen Datensätzen. Überschreiten kann es nur, was zwischen zwei Prüfungen liegt: das Öffnen einer Abfrage und das Lesen und Formatieren eines Datensatzes. Ein Protokoll, das die Obergrenze erreicht, nicht lesbar war oder wegen des Budgets nicht zu Ende gelesen wurde, gilt im Bericht als unvollständig | nach Prüfergebnis; auf dem Test-Server mitgelaufen, im Einzelnen nicht nachgeprüft |
| Druckertreiber | `root/StandardCimv2` / `MSFT_PrinterDriver` (`Name`, `Manufacturer`, `MajorVersion`, `DriverVersion`, Treiber-, Konfigurations-, Daten- und abhängige Dateien); Isolierung aus `PrintDriverIsolationGroups`, sonst aus den Richtlinien `PrintDriverIsolationExecutionPolicy` und `PrintDriverIsolationOverrideCompat` und dem Attribut 0x4 (`PrinterDriverAttributes`) im Registrierungsschlüssel des Treibers | nach Prüfergebnis; auf dem Test-Server mitgelaufen, im Einzelnen nicht nachgeprüft. Die Isolierung ist die wirksame, wie Windows sie ableitet (dieselbe Regel wie im Prüfskript); ohne gesetzten Wert `PrintDriverIsolationGroups` entscheiden Richtlinie und Attribut. Lässt sich das Attribut nicht lesen und entscheiden die Richtlinien nicht, bleibt `Isolation` leer |
| Druckwarteschlangen | `Print Queue` / `Jobs`, `Job Errors`, `Not Ready Errors` (Momentanwerte), alle Instanzen außer `_Total` | nach Prüfergebnis; auf dem Test-Server mitgelaufen, im Einzelnen nicht nachgeprüft |
| Verbindungsproben | TCP-Verbindungsaufbau zu den Gegenstellen aus `endpoints.json`, Zeitlimit 2 s | nicht geprüft (beim Prüflauf keine Datei mit Gegenstellen) |

**Ereignisquellen.** Die Liste der Protokolle, Quellen und Kennungen steht in `src/events.json`: je Eintrag
Protokoll, Quelle, Kennungen, Gruppe, Art und welche Datenfelder des Ereignisses zu lesen sind. Neue Kennungen und
Quellen einer **vorhandenen Art** lassen sich ergänzen, ohne Code zu ändern. Eine **neue Art** braucht Code: ihren
Namen in der Liste der Arten (`src/WorkerPerf.EventConfig.ps1`), ihr Wort in der Worttabelle der Seite
(`src/report-template.html`) und, wenn sie Vorfälle bilden soll, die Regeln der Auswertung
(`src/WorkerPerf.Events.ps1`). Die Windows-Datenquelle, die Auswertung und die Simulation lesen die Liste. Ein
Datenfeld ist ein Name, eine Position (`#0` für das erste Datenfeld) oder `binary:utf16`, oder eine Liste davon: der
erste Eintrag mit einem Wert gilt. So liest `Application Error` 1000 die benannten Felder, wo Windows sie benennt,
und sonst die klassischen Positionen. Statt Kennungen kann ein Eintrag `"ids": "*"` mit `"levels"` (`critical`,
`error`, `warning`, `information`) nennen: dann gilt jedes Ereignis der Quelle auf diesen Ebenen; ein Eintrag mit
Kennungen geht vor, und mehrere solche Einträge einer Quelle dürfen sich in den Ebenen nicht überschneiden. Auch ein
Eintrag mit Kennungen kann `"levels"` nennen; die Abfrage liest dann nur diese Ebenen. So nehmen die Einträge für
Datenträger, Speicher und Dateiserver nur die Ebenen kritisch, Fehler und Warnung (ein informatives „Volume ist
fehlerfrei" wird nicht gelesen). Ein Fehlercode in `errorCodes` kann `"memory": true` tragen, wenn er selbst
Speichermangel sagt. Der Dienstname von `Service Control Manager` kommt aus dem Binärteil des Ereignisses
(`binary:utf16`), ist also der Kurzname des Dienstes in jeder Sprache; `importantServices` nennt deshalb Kurznamen.

| Gruppe | Inhalt | Windows-Protokoll |
|---|---|---|
| Anwendungen (`app`) | Absturz, Hänger, .NET-Laufzeitfehler, Fehlerberichte | Anwendung |
| Dienste (`service`) | unerwartet beendete oder neu gestartete Dienste | System |
| Datenträger (`storage`) | Datenträger-, Dateisystem- und Controllerfehler | System |
| Speicher (`memory`) | Warnung vor knappem virtuellem Speicher | System, Ressourcenerschöpfung |
| Dateiserver (`fileserver`) | Verbindungsabbrüche und Zeitüberschreitungen; fehlgeschlagene Namensauflösung als eigene Art ohne Vorfall | SMB-Client |
| Profile (`profile`) | Fehler beim Laden und Entladen von Profilen, Fehler der Citrix-Profilverwaltung; ihre Warnungen als eigene Art ohne Vorfall | Anwendung (das Betriebsprotokoll des Benutzerprofildienstes steht im Katalog, hat aber noch keine Einträge) |
| Drucken (`print`) | Fehler des Druckdienstes, Treiberfehler, fehlgeschlagene Aufträge, Citrix-Druckverwaltung | Druckdienst (Verwaltung), Anwendung, System |
| Sitzungen (`session`) | Anmelden, Abmelden, Trennen, Wiederverbinden | Terminaldienste (Sitzungsverwaltung) |
| Schutzsoftware (`security`) | Defender und AppLocker | Defender, AppLocker |

Die Profilverwaltung von Citrix (`Citrix Profile Management`) liest der Collector nach Ebene: kritische Meldungen und
Fehler als Profilproblem, Warnungen als „Warnung der Profilverwaltung" ohne Vorfall (siehe Offene Punkte). Für die
Citrix-Druckverwaltung steht keine Quelle in `events.json`; ihr Dienst `cpsvc` zählt zu den wichtigen und zu den
Druckdiensten. Vom Druckdienst liest er die fehlgeschlagene Treiberinstallation (215) als Druckfehler und die
fehlgeschlagenen Treiberimporte (600, 601) als eigene Art ohne Vorfall, beide mit dem Treibernamen; Wechsel des
Standarddruckers und Meldungen ohne bekannte Felder bleiben draußen.

Auf dem geprüften VDA fehlte keine der Quellen. Fehlt eine Kategorie, Klasse oder ein Protokoll auf einem
anderen Server, meldet der Collector das Signal beim Start als nicht verfügbar (`meta.json`, `Sources`); es
erscheint im Bericht als „nicht gemessen". Die CIM-Klassen `Win32_PerfRawData_*` nutzt der Collector nicht; für
`VM Processor` gab es auf dem VDA keine.

**Schneller Takt 2 s und Eingabeverzögerung:** `Max Input Delay` ist ein fortlaufender Zähler (`AverageCount64`). Im
Prüfergebnis wuchs sein Basiswert bei Abfragen im Abstand von 1 s und von 2 s jeweils um genau eins, und jeder
berechnete Wert war der Zuwachs des Rohwerts. Daraus folgt – als Schluss aus dieser Rechnung, nicht gemessen –, dass
eine Abfrage alle 2 s die höchste Verzögerung seit der vorigen Abfrage liefert, also das Maximum beider Sekunden; ein
2-s-Abstand mit zwei verschiedenen Spitzen kam im Prüfergebnis nicht vor. Der Standard von `-FastIntervalSeconds`
bleibt deshalb 2 s; die erste echte Messung soll das bestätigen (siehe Offene Punkte). Liest ein zweites Programm
denselben Zähler gleichzeitig (etwa die Leistungsüberwachung), teilen sich die Abfragen auf, und der Collector sieht
den Mittelwert zweier Höchstwerte.

Der Collector spricht seine Datenquelle über eine feste Schnittstelle an: die Simulation (`-Simulate`) oder die
Windows-Datenquelle. Was die Aufzeichnung als verfügbar oder nicht verfügbar meldet, steht in `meta.json`
und im Bericht unter „Messqualität"; nicht verfügbare Signale erscheinen als „nicht gemessen" und werden
nicht bewertet. Die Quellen einer mit `-Skip` weggelassenen Kategorie stehen dort als nicht verfügbar mit dem Vermerk
`abgeschaltet (-Skip <Wert>)`, an derselben Stelle wie bisher bei `-NoCitrix`; die Ereignisprotokolle gelten nur als
abgeschaltet, wenn `Ereignisse` und `Rueckblick` beide weggelassen sind (`abgeschaltet (-Skip Ereignisse,Rueckblick)`).

## Datenschutz

Die Aufzeichnung enthält personenbezogene Daten (Benutzernamen, Clientnamen, genutzte Anwendungen
und Zeiten, optional Befehlszeilen). Vor dem Einsatz Zweck, Aufbewahrung und ggf. die Beteiligung
von Betriebsrat/Datenschutz klären und die Ausgabeordner entsprechend schützen. Aufzeichnungen und
Berichte gehören nicht ins Repository; `.gitignore` schließt Aufzeichnungsordner, CSV- und HTML-Dateien aus.
Auch `health.json` enthält Namen (Pfade, Server, Freigaben, Konten, Container). Ein Bericht enthält dieselben Namen wie die
Aufzeichnung. Für die Weitergabe ersetzt `-Mask` die Namen der
gewählten Stufe durch Ersatznamen; was stehen bleibt und wo die Grenzen liegen, steht unter
[Bericht maskiert weitergeben](#bericht-maskiert-weitergeben). Die Aufzeichnung selbst behält die echten Namen.
Die Zuordnungsdatei aus `-MaskMapFile` enthält ebenfalls die echten Namen und bleibt beim Ersteller;
`.gitignore` schließt `*.maskmap.json` aus.
Im Ergebnis des Prüfskripts sind Benutzer-, Domänen-, Client- und Servernamen sowie Konten-SIDs maskiert.
Namen in freiem Text kann das Skript nicht sicher erkennen; die Datei wird deshalb nach einer Durchsicht
([docs/vda-probe/README.md](docs/vda-probe/README.md#vor-der-weitergabe-durchsehen)) außerhalb des Repositorys
übergeben und nicht eingecheckt (`.gitignore` schließt `vda-probe_*.json` aus).

## Offene Punkte

**Stand der echten Läufe (November 2026).** Drei Läufe auf dem Test-Server, der längste rund drei Stunden; das
Zustandsbild wurde dabei zweimal gelesen. Die Aufzeichnungen bleiben außerhalb des Repositorys. Aus den Läufen
eingearbeitet:

- eingelesene Seiten allein bilden keinen Arbeitsspeicher-Engpass mehr;
- Profilcontainer und ICA-Werte ohne Sitzung bekommen ihre Sitzung aus dem Benutzer im Pfad oder im Instanznamen;
- die Verdichtung beginnt erst nach drei Takten in Folge über der Schwelle (einzelne kurze Eingabeverzögerungen hielten
  sie in 245 von 300 Takten offen) und wird je Auslöser erst nach 5 Minuten unter der Schwelle wieder scharf (im
  dreistündigen Lauf war sie in 54 % der Takte aktiv, die Last der Messung stieg auf etwa 3 %);
- Ereignisse werden einmal je Minute gelesen statt alle 15 Sekunden (das Lesen kostete den Dienst EventLog den größten
  Teil der Zeit eines Schnappschusses);
- die Eingabeverzögerung ist nach der Wahrnehmung gestuft (aus zwölf Verzögerungs-Vorfällen des zweiten Laufs wurden
  vier);
- anhaltender Speichermangel bildet einen Dauerzustand statt vieler kurzer Vorfälle (im dreistündigen Lauf 79);
- die Texte des Zustandsbilds sagen zuerst die Wirkung für die Benutzer; die Liste der wartenden Dateien nennt ihre Ordner.

Die Regeln zur Verdichtung, zum Dauerzustand des Speichers und alle Regeln der [Größe des Servers](#größe-des-servers)
sind nach dem dritten Lauf entstanden und auf einem echten Server noch nicht gelaufen. Welche der folgenden Punkte die
drei Läufe im Einzelnen schon bestätigt haben, ist hier nicht festgehalten; ein Punkt gilt als offen, bis er hier
gestrichen ist.

- **Schreibcache von MCS:** Der Bericht zeigt ihn und meldet ein knappes Cache-Laufwerk; die Grenzen der Meldung sind
  Startwerte und an echten Servern noch nicht erprobt. Der Cache im Arbeitsspeicher wird nicht gemessen: der geprüfte Server hatte dafür keinen
  Leistungsindikator. Die Größe der Überlaufdatei stammt aus dem Verzeichniseintrag und kann der wirklichen Größe kurz
  nachlaufen; maßgeblich für die Meldung ist deshalb der freie Platz des Laufwerks. Zu bestätigen: ein erster
  echter Lauf des Collectors auf einem Server mit MCS I/O.
- **Erster echter Lauf der Größe des Servers:** eine Messung mit dem aktuellen Collector, danach
  `New-WorkerPerfReport.ps1` und, mit mehreren Aufzeichnungen, `New-WorkerPerfSizingReport.ps1`. Vorher einmal das
  Prüfskript (`Test-WorkerPerfSources.ps1`) laufen lassen: es liest die neuen Zähler. Zu klären:
  - **Instanznamen von „Processor Information“:** der Collector wertet jede Instanz mit dem Bestandteil `_Total` als
    Gesamtinstanz und alle übrigen als logische Prozessoren.
  - **`% Processor Performance` und `% Processor Utility` in der VMware-VM:** ob sie schwanken und sinnvolle Werte
    liefern; bis dahin zeigt der Bericht sie ohne Bewertung.
  - **Laufzeit des Lesens je Kern** bei vielen vCPUs im Takt von 2 s (`CollectMs` in `ticks.csv`).
  - **Die Schwellen der Einordnung:** entzogene CPU-Zeit ab 10 % der Takte eines Vorfalls, „Leistung je Kern“ nur ohne
    breite Last, Kette des Speichermangels (Lücken bis 5 Minuten, länger als 15 Minuten): ob sie auf echten Vorfällen
    die erwartete Klasse ergeben.
- **Vergleich mehrerer Server auf echten Messungen:** ob die Uhren der Server für 30 Sekunden Abstand genau genug gehen und
  welche Zusammenhänge in der Praxis nur Zufall sind (Block `group` der `thresholds.json`).
- **Zustandsbild auf weiteren Servern (Schnelllauf):** `Start-WorkerPerfCapture.ps1 -HealthOnly`
  in einer neuen administrativen Konsole, danach `New-WorkerPerfReport.ps1 -Path <Ordner>`; die Aufzeichnung bleibt
  außerhalb des Repositorys. Auf dem Test-Server ist das Lesen gelaufen. Auf einem anderen Server zu klären:
  - **Instanznamen der Quellen:** welche Namen die gelesenen Quellen auf einem echten Server tragen (Citrix-Dienste,
    Richtlinienorte der Citrix-Richtlinien und der Profilverwaltung, Defender-Klassen, Filtertreiber der Produkte der
    Rollenliste, der Ordner `WindowsApps` für Teams, DNS-Server auch über IPv6) und ob Schlüssel- oder Wertnamen Namen des
    Auftraggebers tragen (dann wären sie freier Text des Servers).
  - **Laufzeit des Schnelllaufs:** ob das Lesen unter einer Minute bleibt, auch mit vielen Containern und geplanten
    Aufgaben (`DurationMs` je Bereich in `health.json`), und welche Werte unter den vorhandenen Rechten lesbar sind.
  - **Offene Fragen aus dem Umsetzungsplan (Punkte 9 ff.), soweit noch offen:**
    - Der Katalog der Anleitung hat für einen Schnelllauf keine eigene Fassung der Schritte zu Vorfällen vor
      dem Lesen: ihr Feld `sign` und der Text der weggelassenen Kategorie `Rueckblick` sprechen von einer Messung, die
      es im Zustandsbericht nicht gibt.
    - Das Zuordnungswerkzeug für Drucker heißt im Katalog PrinTaurus SmartSpread; die Bezeichnungen aus seinen Release
      Notes sind am echten Server zu bestätigen. Ob Citrix-Richtlinien Drucker zuordnen, ist aus dokumentierten Quellen
      nicht lesbar; es gilt „möglich", solange der Dienst „Citrix Print Manager Service" läuft.
    - Die Praxisquellen außer BIS-F und carlstalhood.com tragen in der ersten Fassung keine Prüfung; der Auftraggeber
      entscheidet, ob ihre Kandidaten vor oder nach dem ersten echten Lauf in den Katalog kommen.
    - Die simulierte Demo hat den Energiesparplan „Höchstleistung" und zeigt die Abweichung davon deshalb nicht.
- **Windows-Datenquelle auf einem weiteren Server:** auf dem Test-Server gelaufen. Auf jedem weiteren Server ist der
  erste Schritt eine Kurzmessung
  (`Start-WorkerPerfCapture.ps1 -DurationMinutes 10` in einer administrativen Konsole auf einem Server mit
  angemeldeten Benutzern, danach `New-WorkerPerfReport.ps1`). Zu prüfen: keine Warnungen zu Quellen, die laut
  Prüfskript vorhanden sind; Werte in jeder Spalte von `ticks.csv`; Profilcontainer in `volumes.csv` mit
  Sitzung; ICA-Werte in `citrix.csv` mit Sitzung; die Messdauer je Takt (`CollectMs`) deutlich unter 2 s.
- **Ereignisse, Rückblick und Drucken unter Windows:** auf dem Test-Server mitgelaufen (Ereignisse seitdem einmal je
  Minute). Offen ist eine Obergrenze für die Ereignisabfrage. Bei einer Kurzmessung mit Rückblick weiter prüfen: keine Warnung zu einem Protokoll, das laut Prüfskript vorhanden
  ist; wie groß `events_before.csv` und `events.csv` werden; wie lange der Rückblick vor dem ersten Takt dauert
  (das Budget von 60 s plus das Lesen eines Datensatzes, das beim Erreichen des Budgets läuft; danach gilt der Rest
  als unvollständig).
- **Abfrage der Ereignisprotokolle von Hand prüfen:** Ob die Abfrage auf einem Server angenommen wird, ist nicht
  geprüft (eine Auswahl hat höchstens 12 Kennungen, also höchstens 20 Ausdrücke). Erster Schritt:
  eine Abfrage von Hand, `Get-WinEvent -FilterXml ([xml](New-WorkerPerfEventQueryXml …))` für Anwendung und System mit
  einem Zeitfenster um ein bekanntes Ereignis; sie muss dieses Ereignis liefern, ohne die Meldung, die Abfrage sei
  ungültig. Danach prüfen, dass die Ereignisse der Stunde vor dem Start in `events_before.csv` stehen.
- **Zeiger der Ereignisse:** Der Collector liest Ereignisse bis 5 s vor dem Abruf und zum Ende ohne diesen Abstand.
  Macht Windows ein Ereignis unter Last später als 5 s nach seinem Zeitstempel sichtbar, fehlt es in `events.csv`.
  Bei der ersten Kurzmessung die Zahl der Ereignisse je Quelle in `events.csv` mit einer Abfrage von Hand über
  dasselbe Zeitfenster vergleichen.
- **Kennungen der Citrix-Profilverwaltung:** Der Collector liest sie nach Ebene, weil die Bedeutung der einzelnen
  Kennungen noch nicht bekannt ist: Fehler bilden Profilprobleme, Warnungen stehen nur in der Ereignisliste. Die erste
  echte Aufzeichnung zeigt, welche Warnungen zählen und welche Fehler Routinemeldungen sind; beides lässt sich in
  `events.json` mit einem Eintrag für diese Kennungen ändern (er geht dem Eintrag nach Ebene vor). Diese Ereignisse
  teilen sich die Obergrenzen des Anwendungsprotokolls (200 je Abruf, 2000 im Rückblick) mit Abstürzen, Hängern und
  Profilfehlern: sind ihre Warnungen häufig, verdrängen sie im Rückblick ältere Ereignisse der anderen Quellen, und
  das Anwendungsprotokoll gilt dann als unvollständig.
- **Fehlgeschlagene Treiberimporte (Druckdienst 600 und 601):** Sie können bei jeder Anmeldung entstehen, wenn der
  Treiber eines Clientdruckers nicht importiert werden kann, und sind dann ein Dauerzustand, kein Vorfall. Der
  Collector zeichnet sie auf (Art `driver-import`, mit dem Treibernamen); der Bericht nennt sie in der
  Ereignisliste als „Treiberimport fehlgeschlagen", bildet aus ihnen aber keinen Druckvorfall und nennt ihretwegen
  keinen Treiber „beteiligt". Wie häufig sie sind, soll eine spätere Auswertung des Zustands des Servers bewerten.
- **Benannte Startzeit bei `Application Error` 1000:** Der Name `ProcessCreationTime`, den `events.json` vor der
  Position `#9` nennt, ist nicht geprüft; ein Server mit unbenannten Feldern liest die Position.
- **Benutzer aus dem Konto des Ereignisses:** Ereignisse ohne Benutzer in den Datenfeldern (Absturz, Profilfehler)
  bekommen das Konto aus dem Systemteil des Ereignisses. Die Konten SYSTEM, LOCAL SERVICE und NETWORK SERVICE
  erkennt der Collector an ihrer SID; andere SIDs übersetzt Windows, je SID einmal und höchstens 1 s lang, nach
  einer Zeitüberschreitung 10 Minuten lang nicht. Ob die Ereignisse diese SID tragen, zeigt die erste Aufzeichnung.
  Das klassische `Application Error` 1000 und `Application Hang` 1002 tragen nach allem, was bekannt ist, kein Konto;
  ihre Abstürze heißen dann „Sitzung nicht ermittelt" und bilden schon einzeln einen Vorfall: vor der Messung immer,
  in der Messzeit, wenn kein Schnappschuss den Prozess sah. Die Muster „viele Benutzer" und „ein Benutzer" schlagen
  für die Tage vor der Messung nicht an (siehe [Vorfälle aus Ereignissen](#vorfälle-aus-ereignissen)).
- **Quellen und Ebenen der Datenträgerereignisse:** Unter welchem Quellennamen (`Ntfs` oder
  `Microsoft-Windows-Ntfs`) und auf welchen Ebenen der Server die Ereignisse 98, 55, 153 und 51 schreibt, ist nicht
  geprüft; das Prüfskript las im Systemprotokoll nur die Ebenen 1 bis 3.
- **Maskierung unter Windows PowerShell 5.1:** `-Mask` und `-MaskMapFile` sind nur unter PowerShell 7 mit der
  Simulation getestet. Bei der ersten echten Auswertung einmal mit `-Mask Alles` auswerten, den Bericht durchsehen
  und prüfen, dass kein echter Benutzer-, Client- oder Servername mehr darin steht.
- **Kosten des schnellen Takts unter Windows PowerShell 5.1:** im dreistündigen Lauf lag die Last der Messung mit
  häufiger Verdichtung bei etwa 3 %; die Verdichtung ist seitdem begrenzt, und die fünf neuen Werte je Takt sind
  dazugekommen. Beides ist noch nicht nachgemessen. Die Kurzmessung zeigt die Dauer je Takt und je Schnappschuss im Block
  „Messqualität" (siehe [Auswirkung der Messung auf den Server](#auswirkung-der-messung-auf-den-server)).
- **Direkte Prozessliste, übersetzte Zähler und Lastgrenze (Dezember 2026):** Alle drei sind nur mit nachgestellten
  Windows-Aufrufen getestet. Bei der nächsten Messung ansehen: `Sources.process.Method` in `meta.json` ist `native` (bei
  `wmi` stehen Grund und Warnung in der Konsole); keine Warnung zu den Zählern; die CPU-Zeiten einiger Prozesse stimmen
  mit dem Task-Manager überein; die Dauer je Schnappschuss und der Anteil „WorkerPerf selbst" liegen unter denen der
  Läufe vom November; die Lastgrenze ist „nie erreicht".
- **Einheit der entzogenen CPU-Zeit:** Der Collector liest den Rohwert von `VM Processor` / `CPU stolen time`
  als Millisekunden der ganzen VM und teilt durch die Zahl der vCPUs; der Zählertyp `Timer100Ns` würde 100 ns
  bedeuten, was Werte im Bereich von Millionstel Prozent ergäbe. Bestätigen oder widerlegen lässt sich das bei
  der ersten Messung: dieselbe Stunde im vCenter ansehen (Leistungsdiagramm der VM, „Bereitschaft" in
  Millisekunden je Intervall oder in Prozent, je vCPU). Stimmt `StealPct` in `ticks.csv` in der Größenordnung mit
  der Bereitschaft je vCPU überein, ist die Annahme richtig; liegt es um den Faktor der vCPU-Zahl darüber oder
  darunter, ist der Bezug (ganze VM oder je vCPU) falsch; weicht es um Größenordnungen ab, die Einheit.
- **Eingabeverzögerung bei 2 s:** dass eine Abfrage alle 2 s das Maximum beider Sekunden liefert, ist aus dem
  Basiswert des Zählers geschlossen, nicht gemessen. Bei der ersten Messung in einer Sitzung tippen und in
  `inputdelay.csv` prüfen, dass kurze Spitzen erscheinen; laufen gleichzeitig die Leistungsüberwachung oder ein
  anderes Werkzeug mit diesem Zähler, sieht der Collector Mittelwerte zweier Spitzen.
- **Zuordnung der ICA-Werte zur Sitzung:** über den Namen der WinStation (`ICA-CGP 2` gegen `ICA-CGP#2`),
  sonst über den Benutzernamen, wenn er nur eine Sitzung hat; seit dem ersten echten Lauf ordnet auch die Auswertung
  einen Wert ohne Sitzung so zu, auch in schon vorhandenen Aufzeichnungen. Die Schreibweise der WinStation-Namen hat das
  Prüfskript nicht erfasst.
- **Rollen:** In `roles.json` sind für Arctic Wolf Aurora der Dienst und Prozess `CylanceSvc` eingetragen, für
  Nexus KIS die Anwendung und der Prozess ihres Dienstes (unter `processes`, weil der Kurzname des Dienstes nicht
  bekannt ist). Der Oracle-Client hat keinen eigenen Prozess; er läuft in der Anwendung, die ihn nutzt.
- **Datenmenge:** Ob eine Messung über 8 Stunden mit vielen Prozessen (1.500) unter 100 MB bleibt, ist nicht
  geprüft; `sessions.csv` und `citrix.csv` schreiben jede Sitzung bei jedem Schnappschuss. Die Kategorie
  `ICA Session` hat rund 80 Zähler je Sitzung; mit dem Standard von `-CitrixMetricFilter` (Latenz, Round Trip,
  Bandbreite) und ohne Bandbreiten von 0 bleiben je Sitzung und Schnappschuss etwa 5 bis 10 Zeilen.
- **Eingabeverzögerung mit `minTicks` 1:** Jeder einzelne Takt ab 150 ms bildet weiter einen Befund in der Tabelle der
  Messwerte. Einen Vorfall bildet er seit dem zweiten echten Lauf nur noch nach den Stufen der Wahrnehmung (eine kurze
  Spitze unter 500 ms ist ein Hinweis, kein Vorfall). Ob die Stufen auf weiteren Aufzeichnungen passen, bleibt zu
  beobachten.
- **Speicher-Zuordnung über Working Sets:** Unter Speicherdruck verkleinert Windows die Working Sets; der
  Verursacher kann dadurch kleiner erscheinen. Private Bytes werden mit aufgezeichnet, aber noch nicht für die
  Zuordnung verwendet.
- **`direction: low`:** Schwellen, die bei kleinen Werten anschlagen, wertet die Befund-Logik aus; Markierungen
  und Soll-Linien der Seite unterstützen bisher nur `direction: high` (kein mitgelieferter Schwellwert nutzt `low`).
- **Verdichtung „alle 5 s":** Die Spezifikation nennt 5 Sekunden; tatsächlich entstehen die Schnappschüsse im
  Takt von 2 s, also alle 6 Sekunden.
- **Normalwert eines neu gestarteten Prozesses:** Er wird über Schnappschüsse gemittelt, in denen der Prozess
  noch nicht lief, und fällt dadurch zu klein aus.
