# Übergabe an die nächste Sitzung (Stand 25.12.2026, nach dem gemeinsamen Bericht)

Diese Datei ersetzt die Historie der bisherigen Sitzung. Die lokalen Arbeitsordner unter `.superpowers/` sind nicht im
Repository und fehlen in einer neuen Sitzung. Alles Nötige steht hier, im Plan und im Entwurf.

## 1. Stand

**Neuester Baustein (25.12.2026), auf `main` (`7785781`): mehrere Aufzeichnungen in einem Bericht.** Entwurf
`docs/superpowers/specs/2026-12-25-gemeinsamer-bericht-design.md`, Plan `docs/superpowers/plans/2026-12-25-gemeinsamer-bericht.md`.
`New-WorkerPerfReport.ps1 -Path <Ordner>`: eine Aufzeichnung wie bisher, mehrere ergeben eine Seite „Vergleich“ (mehrere Server,
nur die gemeinsame Zeit) oder „Verlauf“ (ein Server, alles Gemessene). Der Einzelbericht ist unverändert.

- **Aufbau:** `src/WorkerPerf.Group.ps1` (finden, Zeitraum, Merkmale, Zusammenhänge, Daten der Seite), `src/group-template.html`,
  Texte in `src/compare.de.json`, Werte im Block `group` der `thresholds.json`. Der Vergleich ruft den Einzelbericht je
  Aufzeichnung und Abschnitt mit dem verborgenen Parameter `-GroupSink` auf; so sind die Vorfälle dieselben.
- **Zusammenhänge:** A gleichzeitig, B zu anderer Zeit wieder, C Dauerzustand; belegt (gleiches Ziel), wahrscheinlich
  (gleiches Muster), möglich (Programm oder nur Zeit). Ein Vorfall, den eine Lücke bis 10 Minuten zerschneidet, zählt einmal
  (`Set-WorkerPerfGroupFollows`).
- **Prüfung:** `tests/Group.Tests.ps1`, `checkGroup`, `checkGroupCourse`, `checkGroupStates`, `checkGroupCopy` in
  `tests/report-browser.js`. Demo: `pages/gemeinsam.html`, erzeugt mit `tests/New-GroupDemo.ps1`.
- **Ein Reviewer, sieben wichtige Befunde, alle behoben:** Vorfälle über 15 Minuten fanden ihre Entsprechung nicht (als
  Dauerzustand gilt jetzt nur, was mindestens 80 % des Abschnitts füllt); falsche Aussagen „nicht betroffen“; übersehene
  gleichzeitige Vorfälle; ein einzelner kurzer Abschnitt brach alles ab; Lücken bei langsamem Takt; falscher Rhythmus um eine
  einzige volle Stunde; zu langsam bei vielen Vorfällen (jetzt 2000 in etwa 6 s).
- **Bekannte Grenze:** Jede Lücke in einer Aufzeichnung kostet je Server eine weitere Auswertung.
- **Nur mit echten Messungen zu klären:** ob die Uhren der Server für 30 Sekunden Abstand genau genug gehen.

**Davor (24.12.2026), auf `main` (`779f0de`): die Messübersicht.** Entwurf
`docs/superpowers/specs/2026-12-24-messuebersicht-design.md`. Geändert ist die Seite (`src/report-template.html`),
dazu `minOps` je Schwelle in den Berichtsdaten und das Wort „Messübersicht“ statt „Zeitleiste“ im Katalog; der
Collector nicht. Die Zeitleiste trägt darunter sechs Zeilen mit Kurve, Ø, Max, Soll und Bewertung (`OV_ROWS`, `ovRow`,
`ovBars`, `layoutMarks`); „Messübersicht als Bild speichern“ zeichnet dasselbe mit Lagebild auf eine Zeichenfläche
(`overviewCanvas`). Prüfung: `checkOverview` in `tests/report-browser.js`. Nicht geprüft: das Teilen-Menü auf einem
echten iPhone. Ein Reviewer, drei wichtige Befunde behoben: eine mehrzeilige Fehlermeldung brachte Namen in das Bild
ohne Namen; nicht bewertete Antwortzeiten (unter `minOps`) färbten die Kurve; eine gemeldete Uhrzeit außerhalb der
Messung sah aus wie eine darin.

**Davor (24.12.2026), auf `main` (`ef8c8eb`): eine Ansicht, sparsamer Collector, schnellere Auswertung.** Entwurf
`docs/superpowers/specs/2026-12-24-eine-ansicht-design.md`, Plan `docs/superpowers/plans/2026-12-24-eine-ansicht.md`
(8 Tasks, alle umgesetzt).

- **Bericht:** eine Ansicht statt „Geführt | Experte“: Suche, Lagebild mit „Zuerst: …“, Zeitleiste, links die Liste
  (`D.groups`), rechts der gewählte Vorfall, darunter „Alle Messwerte“ zugeklappt. Höchstens drei Prüfschritte sichtbar;
  Schritte, die das Zustandsbild mit „In Ordnung“ beantwortet hat, stehen unter „Schon geprüft“ (Feld `health` im
  Katalog, `guide.known` in den Berichtsdaten). Adresse: `i`, `a`, `m=1`, `t0`, `t1`; `v=expert` und `v=guided` gehen
  weiter. Karten, Kennzahl-Kacheln und die dunkle Darstellung sind entfallen.
- **Collector:** Prozessliste über `NtQuerySystemInformation` (`WorkerPerf.ProcessList`, Selbstprüfung beim Start,
  dauerhafter Rückfall auf WMI), Zählerrechnung in `WorkerPerf.CounterMath`, Lastgrenze `-MaxCpuPct` (Standard 2, 0 =
  aus). `meta.json`: `LoadGuard`, `Sources.process.Method`. Das Dateiformat 3 bleibt.
- **Auswertung:** weniger doppelte Arbeit bei nachweislich gleichen Daten; das Profil ist flach, mehr ist ohne Umbau
  nicht zu holen.
- **Nur auf einem echten Server zu klären** (steht in „Offene Punkte“ des README): ob die direkte Prozessliste dort
  läuft (`Method` = `native`), was sie und die Zähler wirklich sparen, ob die Lastgrenze je erreicht wird.
- **Prüfstand:** alle 24 Pester-Suiten einmal komplett; zwei rote Aussagen waren Testerwartungen (Zeilenlänge im Nachweis,
  drei statt fünf Schritte im Kopiertext) und sind korrigiert. Nach der Korrekturrunde liefen die betroffenen Suiten und
  alle Browser-Prüfungen hell und dunkel erneut, ohne Fehler.
- **Ein Reviewer, drei wichtige Befunde, alle behoben:** Die Lastgrenze hätte Vorfälle aus Citrix-Werten und
  Verbindungsproben verschluckt (beide behalten jetzt ihren Takt; die Auswertung liest Werte zwischen zwei
  Schnappschüssen mit, `Join-WorkerPerfBetween`); sie blieb nach einer lauten Minute für immer an (jetzt Rückkehr auf
  Probe nach 5, 10, 20, höchstens 40 Minuten); die Suche fand Begleiter eines Vorfalls nicht (jetzt ab 5 % Anteil).

**Frühere Bausteine**

- **Fertig (26.11.2026), auf `main`:**
  - die Punkte 1–3 aus Lauf 3 (Präfix `*1`, Speichermangel als ein chronischer Vorfall, Burst begrenzt);
  - der Baustein „Größe des Servers“, Tasks 1–12 des Plans `docs/superpowers/plans/2026-11-14-servergroesse.md`:
    Katalog `src/sizing.de.json`, fünf neue Messwerte, Einordnung je Vorfall im normalen Bericht, Größenbericht
    `src/New-WorkerPerfSizingReport.ps1` mit eigener Seite, Prüfskript, README, Demo-Seiten;
  - eine Gesamtprüfung durch einen Reviewer und eine Korrekturrunde (sieben Befunde behoben).
- **Fertig (27.–30.11.2026), seit dem 01.12.2026 auf `main`:**
  - Baustein „Kennungen im Katalog“ (Plan `docs/superpowers/plans/2026-11-26-katalogkennungen.md`): Feld `id` an 213
    Schritten, Nachweis über Kennungen, ein Reviewer, Korrekturen. Komplette Suite auf `b8a024d`: 2149 bestanden,
    1 Fehler (zu lange Zeile im Nachweis), behoben in `ccd8977`; danach liefen nur die Tests zum Nachweis.
  - Baustein „Schreibcache von MCS“, Stufe 1 (Plan `docs/superpowers/plans/2026-11-26-schreibcache-stufe1.md`):
    Prüfung `mcs.cache` im Prüfskript, ein Reviewer, vier Befunde behoben. Der Probelauf des Benutzers vom 30.11. ist
    im Entwurf `docs/superpowers/specs/2026-11-26-schreibcache-design.md` ausgewertet (Abschnitt „Ergebnis des
    Probelaufs“).
- **Stufe 2a des Schreibcaches (01.12.2026, Plan `docs/superpowers/plans/2026-12-01-schreibcache-stufe2a.md`),
  seit dem 02.12.2026 auf `main`:** drei Spalten am Ende von `ticks.csv` (`CacheFileMB`, `CacheFreeMB`,
  `CacheTotalMB`), Quelle `mcs.cache`, Berichtsdaten `cache` und `host.cacheFile`/`host.cacheFree`, Abschnitt
  „Schreibcache (MCS)“ unter „Alle Messwerte“. Der Schnelllauf liest und zeigt nichts davon. Die Simulation hat in jedem
  Drehbuch ein Cache-Laufwerk von 60 GB, dessen Überlaufdatei um 40 MB je Minute wächst.
  Ein Reviewer, drei Befunde behoben (Druck, „zuletzt gemessen“, Wortlaut des Hinweises). Komplette Suite auf `758296d`:
  2171 bestanden, 2 Fehler (Wortregel „Schreibcache“ im Katalogtest, Quellenangabe der Simulation), beide behoben;
  danach liefen nur die betroffenen Testdateien und die Browser-Prüfungen. Gesammelte Kleinigkeiten: Kachel folgt dem
  Zoom nicht; Hilfetext des Collectors nennt noch fünf Spalten; Warnung sagt „nicht mehr vorhanden“ auch bei
  Zugriffsfehler; Laufwerk der Größe 0 zeigt „von 0,0 GB“; `-Skip Laufwerke` misst den Schreibcache weiter; einige
  Grenzfälle ohne eigenen Test.
- **Stufe 2b des Schreibcaches (02.12.2026, Plan `docs/superpowers/plans/2026-12-02-schreibcache-stufe2b.md`), auf dem
  Branch `claude/brave-newton-q8eptd`, seit dem 02.12.2026 auf `main`:** der Bericht meldet ein knappes Cache-Laufwerk als
  Vorfall vom Typ `ereignis` mit der Art `cache` („Warnung aus Messwerten“). Warnung, wenn das Laufwerk beim Wachstum
  der letzten 30 Minuten in unter 60 Minuten voll wäre (frühestens nach 10 Minuten, nur bei Abnahme); kritisch unter
  10 % oder unter 2 GB frei. Die Zahlen stehen im Block `cache` von `src/thresholds.json`, ohne Soll-Ist-Zeile.
  - Regel: `New-WorkerPerfCacheIncidents` in `src/WorkerPerf.Events.ps1`, Einstellungen `Read-WorkerPerfCacheSettings`
    in `src/WorkerPerf.EventConfig.ps1`, Berichtsfeld `event.cache`, Aufruf in `src/New-WorkerPerfReport.ps1` nur bei
    gemessenem `mcs.cache`.
  - Anleitung: Situation `cache` in `src/guidance.de.json` (drei Kennungen `cache.*` im Nachweis), Bedingung
    `cache.critical`, Sicht des Benutzers `userView.eventCache`, Teil `lagebild.partCache`, Zählwert `kpis.cache` (die Seite zeigt
    die Zählwerte seit dem 24.12.2026 nicht mehr einzeln). Der
    Vorfall zählt weder zu „Absturz oder Fehler“ noch zu den Minuten mit spürbarer Störung; kritisch färbt rot.
  - Seite: `renderCacheDetail` in `src/report-template.html`, Prüfung `checkCacheIncident`.
  - Simulation: Szene `cache` im Drehbuch „Stunde“ (ab Minute 40 wächst die Überlaufdatei um 1,8 GB je Minute); die
    Stunde hat damit 13 Vorfälle der Messung, die Vorfälle des Rückblicks tragen die Nummern 14 bis 17.
  - Abweichungen vom Kurzentwurf stehen im Entwurf, Abschnitt „Umgesetzt am 02.12.2026“.
  - Ein Reviewer: kein wichtiger Befund, keine Korrekturrunde. Komplette Suite auf `c70a932`: 2191 bestanden, 0 Fehler, 1 übersprungen.
    Browser-Prüfungen: je Schema hell und dunkel und die einmaligen ohne `checkAddress` bestanden.
- **Aus dem Review, vom Benutzer am 02.12.2026 entschieden:**
  1. Umgesetzt: Abnahme und „voll um“ stammen vom letzten Takt der Warnung, nicht mehr vom ersten (dem langsamsten
     Moment des Vorfalls). Neues Feld `event.cache.forecastAt`; die Demo nennt jetzt 35,5 GB in 30 Minuten.
  2. Bleibt wie entschieden: ein einzelner großer Schreibvorgang in den Minuten 10 bis 30 kann die Warnung auslösen,
     derselbe später nicht (das Fenster ist anfangs kurz). Beim ersten echten Lauf beobachten.
- **Kleinigkeiten nach dem Schreibcache (02.12.2026, Plan `docs/superpowers/plans/2026-12-02-kleinigkeiten-schreibcache.md`),
  auf dem Branch `claude/brave-newton-q8eptd`, seit dem 03.12.2026 auf `main`:**
  - Katalog: die Abhilfe „Katalog neu anlegen“ gilt außerhalb von Azure und Google Cloud; neue Abhilfe
    `cache.cache-werte-set-provscheme` mit der Quelle „Manage machine catalogs“ (dort lassen sich die Cache-Werte mit
    `Set-ProvScheme` ändern, nur für neue Maschinen, VDA 2308 oder neuer).
  - Wortlaut: „Frei am Ende des Vorfalls“, „Ab … unter der Grenze“; die Bedeutung setzt keinen Cache im
    Arbeitsspeicher mehr voraus; unter „Wer war betroffen“ steht ein eigener Satz (`concerned.cache`).
  - Einstellungen: die Grenze im Satz wie eingestellt (12,5 % bleibt 12,5 %); der Block `cache` wird für jeden Bericht
    einer Messung gelesen; `forecastMinMinutes` muss kleiner sein als `forecastWindowMinutes`.
  - Seite: die Kachel „Schreibcache (MCS)“ folgt dem gewählten Zeitraum (Stand am Ende, Wachstum ab 100 MB, Hinweis
    bei veralteten Werten); `host.cacheFile` trägt dafür drei Nachkommastellen.
  - Collector und Prüfskript: Hilfetext nennt die drei Spalten, Warnung „nicht vorhanden oder nicht lesbar“,
    „1 Kategorie“.
  - Tests: Vorfall 13 im Katalogtest festgehalten, Kennzeichnungen nachgetragen, Seite mit Warnung allein, Laufwerk
    ohne Größe, maskierter Seite und Bericht ohne Schreibcache, Bericht mit `-From/-To`.
  - Ein Reviewer: zwei wichtige Befunde in der Zeitraum-Kachel (Wachstum aus gerundeten Werten, veraltete Werte ohne
    Hinweis), beide behoben. Komplette Suite auf `2835da9` (vor der Korrektur): 2192 bestanden, 0 Fehler,
    1 übersprungen; Browser-Prüfungen hell 1490, dunkel 1488, einmalige ohne `checkAddress` 544. Nach der Korrektur
    liefen nur die betroffenen Testdateien und Browser-Prüfungen.
- **Weiter gesammelt (nicht umgesetzt):** `mcs.cache` zeigt ohne MCS I/O „Ok = False“ in der Konsolentabelle (sieht auf
  jedem Server ohne MCS I/O wie ein Fehler aus; als Nächstes angehen); das Prüfskript führt Laufwerke ohne Buchstaben
  nicht auf, und `Read-ProbeMcsDrives` hat keinen eigenen Test; der Katalogtest übersieht einen falsch geschriebenen
  Verweis in den älteren Tabellen des Nachweises; eine Grenze unter 0,05 steht im Satz als „0“; „1 Kategorie Citrix
  MCS, davon 1 nicht lesbar“ liest sich holprig; der Schnelllauf prüft den Block `cache` nicht; eine Kachel ohne
  gemessenen Takt im Zeitraum zeigt ohne Hinweis die ganze Messung. Die frühe Warnung in den Minuten 10 bis 30 am
  ersten echten Lauf beurteilen.
- **Nächster Schritt:** der erste echte Lauf auf einem Server mit MCS I/O. Weitere Übernahmen nach `main` wieder nur
  mit ausdrücklichem OK für genau den Stand.
- **Stand `main`:** `9e2fc7b` (Stufe 2a und 2b, Kleinigkeiten, Übergabe vom 03.12.2026).
- Browser-Prüfungen dieser Umgebung: `checkAddress` scheitert um 1 px und bricht einen ganzen Lauf ab; deshalb
  `--only PER_SCHEME` je Schema und die einmaligen Prüfungen ohne `checkAddress` aufrufen.
- **Gesammelte Kleinigkeiten dieser Bausteine:** der Katalogtest übersieht einen falsch geschriebenen Verweis in den
  älteren Tabellen des Nachweises; `mcs.cache` zeigt ohne MCS I/O „Ok = False“ in der Konsolentabelle, führt Laufwerke
  ohne Buchstaben nicht auf, schreibt „1 Kategorien“, und `Read-ProbeMcsDrives` hat keinen eigenen Test.
- **Offen:** Task 13 des Plans, der erste echte Lauf auf dem Test-Server (Schritt des Benutzers). Er klärt die offenen
  Punkte aus Abschnitt 10 des Entwurfs: Instanznamen von „Processor Information“, Werte von `% Processor Performance`
  und `% Processor Utility` in der VMware-VM, Laufzeit des Lesens bei vielen vCPUs.

## 2. Offene Punkte

Regeln, die von Plan oder Entwurf abweichen (Entscheidungen dieser Sitzung; am echten Lauf zu prüfen):

- **Speichermangel:** Befunde desselben Speichersignals mit Lücken bis 5 Minuten bilden eine Kette; länger als
  15 Minuten und in mindestens der Hälfte der Zeit über der Schwelle wird daraus ein chronischer Vorfall.
- **Burst:** ein Auslöser wird erst wieder scharf, wenn er 5 Minuten lang keinen bestätigten schlechten Takt hatte.
- **VMware-Host:** entzogene CPU-Zeit zählt für einen Vorfall ab drei Takten **und** 10 % seiner Takte (`hostSharePct`).
- **Leistung je Kern** wird bei breiter Last über dem Ziel nicht gefragt; dann gilt „Kapazität“.
- **Größenwechsel:** Last und Hochrechnung stammen nur aus den Aufzeichnungen mit der letzten Größe.
- Das Satzfeld der Einordnung heißt in den Berichtsdaten `advice` (`direction` ist ein Schlüsselwortfeld).
- Der Nachweis `docs/guidance/quellen.md` verweist über Kennungen (Feld `id` im Katalog) auf die Schritte, nicht mehr
  über ihre Position. Ein neuer Schritt mit Quelle braucht eine Kennung; sein Platz in der Liste ist frei. Die zwei
  Schritte der Einordnung stehen weiter am Ende von `checks` und werden durch die Reihungsregel nach vorn gestellt.

Kleinigkeiten, gesammelt und nicht umgesetzt:

- Reihung der Anleitung (P3-R75) bei Vorfällen, die es vorher in keinem Testbericht gab: bei einem CPU-Vorfall durch
  einen Scan und bei einem Speicher-Vorfall steht je ein Element einer Praxisquelle vor einem Herstellerschritt.
- Ein kurzer kritischer Commit-Befund innerhalb eines chronischen RAM-Zustands bildet keinen eigenen Vorfall mehr.
- Belege im Größenbericht zeigen Rohwerte (`highPerformance`, `True`).
- Mit ein oder zwei Aufzeichnungen ist jeder Vorfall „wiederkehrend“; die Begründung der CPU nennt auch Speicherklassen.
- Der Collector braucht auch für den Schnelllauf einen gültigen Katalog `sizing.de.json`.
- Ein Katalog mit genau einer Annahme wird abgelehnt.
- Stufe „deutlich“ der Kapazität zählt verstreute Takte; zwei Schleifen in `tests/Sizing.Tests.ps1` können leer laufen.
- Weiter offen aus Lauf 3: Obergrenze für die Ereignisabfrage.
- `src/*.html`-Vorlagen und Demo-Seiten brauchen eine Ausnahme in `.gitignore` (Regel `*.html`).
- Browserprüfung `checkAddress` scheitert in der Cloud-Umgebung um 1 px am Suchfeld der Sitzungen (259 statt 258), mit
  dem Stand von `main` genauso (Schriftart der Umgebung). Sie wurde nicht geändert; alle anderen Prüfungen sind grün.
- Auf dem alten Stand `bfaab24` waren zwei Prüfungen rot, die dieser Baustein korrigiert hat: der Zählwert der Rohwerte im
  Berichtstest (208 statt 209) und der Platz des Druck-Vorfalls in `checkLongNames`.

Letzter Prüfstand (26.11.2026): Pester 2133 von 2135 grün, die zwei roten waren Testfehler und sind korrigiert und
einzeln nachgeprüft; Browser hell 1457 und dunkel 1455 Prüfungen je Schema, 540 einmalige Prüfungen (ohne `checkAddress`).

## 3. Arbeitsweise (Ergebnis der Kostendiagnose vom 26.11.)

Die bisherige Sitzung kostete etwa 3 350 USD. Die Treiber waren:
- eine einzige Sitzung über 16 Tage mit Kontexten von 470 k bis 900 k Tokens;
- je Task Umsetzer, Prüfer, Nachprüfer, Abschlussprüfung und Korrekturwellen;
- 171 komplette Testläufe.

Ab jetzt gilt:

- **Eine Sitzung je Baustein.** Am Ende wird diese Übergabedatei aktualisiert und eingecheckt.
- **Plan selbst abarbeiten** (`superpowers:executing-plans`, Ausführung „Native“), ohne Umsetzer-Unteragent je Task.
- **Prüfung:**
  - Am Ende eines Plans prüft genau ein Reviewer den ganzen Branch, auf dem stärksten verfügbaren Modell.
  - Danach gibt es eine Korrekturrunde, nur für wichtige Befunde. Kleinigkeiten werden gesammelt und dem Benutzer genannt.
- **Unteragenten** nur, wenn sie wirklich parallel nützen. Ein Workflow hat höchstens 5 Agenten. Umsetzer und Prüfer laufen auf dem mittleren Modell.
- **Tests gezielt:**
  - nur die betroffenen Pester-Dateien: `pwsh -NoProfile -File tests/Invoke-Tests.ps1 -Path tests/X.Tests.ps1`;
  - nur die betroffenen Browser-Prüfungen: `node tests/report-browser.js <dir> --scheme light --only <Funktionen>`;
  - die komplette Suite nur einmal, vor dem Wechsel auf main.
- **Screenshots** nur auf Wunsch, mit `deviceScaleFactor: 1`.
- **Große Ausgaben** (Testprotokolle, Diffs, Berichte) in Dateien umleiten. Daraus nur die nötigen Zeilen lesen.

## 4. Feste Regeln

- **Sprache:** Antworten auf Deutsch, kurz und einfach. Der Benutzer arbeitet in der iOS-App.
- **Statusübersicht:** Jede Antwort endet mit einem Codeblock.
  - Er zeigt den Gesamtstatus der Pläne und Tasks als Balken mit ✔/⏳/○/⏸/⚠ und die geschätzte Restzeit.
  - Längere Erklärtexte entfallen.
- **Git:**
  - Entwickeln und pushen auf dem Branch, den die Sitzung vorgibt (zuletzt `claude/friendly-pascal-o5vs56`).
  - Auf `main` nur nach ausdrücklichem OK des Benutzers für genau diesen Stand.
  - Kein Pull Request ohne Auftrag.
- **Commits:** englisch, im Imperativ. Sie enden mit den Zeilen, die die Sitzung als Attribution vorgibt. Kein Modellname in Code, Kommentaren oder Dokumenten.
- **Öffentliches Repository:**
  - keine echten Server-, Kunden-, Benutzer- oder Freigabenamen;
  - echte Aufzeichnungen nur im Scratchpad, nie im Repository;
  - erlaubt sind die Produktnamen in `src/roles.json` und PrinTaurus;
  - die E-Mail des Benutzers wird nie an externe Dienste gegeben.
- **Wortregel:** Die gemessene Maschine heißt „Server“. „Host“ steht nur als „VMware-Host“ oder „Virtualisierungshost“.
- **Technik:**
  - Ziel ist Windows PowerShell 5.1, `src/*.ps1` reines ASCII.
  - Tests laufen unter Linux mit PowerShell 7 und Pester 5, die Browser-Prüfungen mit Node/Playwright.
  - Die weiteren Global Constraints stehen im Plan.
