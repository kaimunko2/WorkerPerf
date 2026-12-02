# Übergabe an die nächste Sitzung (Stand 30.11.2026, nach „Kennungen im Katalog“ und Stufe 1 des Schreibcaches)

Diese Datei ersetzt die Historie der bisherigen Sitzung. Die lokalen Arbeitsordner unter `.superpowers/` sind nicht im
Repository und fehlen in einer neuen Sitzung. Alles Nötige steht hier, im Plan und im Entwurf.

## 1. Stand

- Entwicklungsbranch dieser Sitzung: `claude/eloquent-cori-yzz28w` (ausgehend von `bfaab24`). Am 26.11.2026 mit OK des Benutzers nach
  `main` übernommen (Merge `99673d0`); beide Branches stehen gleich. Weitere Übernahmen wieder erst nach OK.
- **Fertig auf dem Entwicklungsbranch (26.11.2026):**
  - die Punkte 1–3 aus Lauf 3 (Präfix `*1`, Speichermangel als ein chronischer Vorfall, Burst begrenzt);
  - der Baustein „Größe des Servers“, Tasks 1–12 des Plans `docs/superpowers/plans/2026-11-14-servergroesse.md`:
    Katalog `src/sizing.de.json`, fünf neue Messwerte, Einordnung je Vorfall im normalen Bericht, Größenbericht
    `src/New-WorkerPerfSizingReport.ps1` mit eigener Seite, Prüfskript, README, Demo-Seiten;
  - eine Gesamtprüfung durch einen Reviewer und eine Korrekturrunde (sieben Befunde behoben).
- **Fertig (27.–30.11.2026), am 01.12.2026 mit OK des Benutzers nach `main` übernommen; beide Branches stehen gleich:**
  - Baustein „Kennungen im Katalog“ (Plan `docs/superpowers/plans/2026-11-26-katalogkennungen.md`): Feld `id` an 213
    Schritten, Nachweis über Kennungen, ein Reviewer, Korrekturen. Komplette Suite auf `b8a024d`: 2149 bestanden,
    1 Fehler (zu lange Zeile im Nachweis), behoben in `ccd8977`; danach liefen nur die Tests zum Nachweis.
  - Baustein „Schreibcache von MCS“, Stufe 1 (Plan `docs/superpowers/plans/2026-11-26-schreibcache-stufe1.md`):
    Prüfung `mcs.cache` im Prüfskript, ein Reviewer, vier Befunde behoben. Der Probelauf des Benutzers vom 30.11. ist
    im Entwurf `docs/superpowers/specs/2026-11-26-schreibcache-design.md` ausgewertet (Abschnitt „Ergebnis des
    Probelaufs“).
- **Stufe 2a des Schreibcaches (01.12.2026, Plan `docs/superpowers/plans/2026-12-01-schreibcache-stufe2a.md`), auf dem
  Entwicklungsbranch, noch nicht auf `main`:** drei Spalten am Ende von `ticks.csv` (`CacheFileMB`, `CacheFreeMB`,
  `CacheTotalMB`), Quelle `mcs.cache`, Berichtsdaten `cache` und `host.cacheFile`/`host.cacheFree`, Abschnitt
  „Schreibcache (MCS)“ in der Expertenansicht. Der Schnelllauf liest und zeigt nichts davon. Die Simulation hat in jedem
  Drehbuch ein Cache-Laufwerk von 60 GB, dessen Überlaufdatei um 40 MB je Minute wächst.
  Ein Reviewer, drei Befunde behoben (Druck, „zuletzt gemessen“, Wortlaut des Hinweises). Komplette Suite auf `758296d`:
  2171 bestanden, 2 Fehler (Wortregel „Schreibcache“ im Katalogtest, Quellenangabe der Simulation), beide behoben;
  danach liefen nur die betroffenen Testdateien und die Browser-Prüfungen. Gesammelte Kleinigkeiten: Kachel folgt dem
  Zoom nicht; Hilfetext des Collectors nennt noch fünf Spalten; Warnung sagt „nicht mehr vorhanden“ auch bei
  Zugriffsfehler; Laufwerk der Größe 0 zeigt „von 0,0 GB“; `-Skip Laufwerke` misst den Schreibcache weiter; einige
  Grenzfälle ohne eigenen Test.
- **Nächster Schritt:** Plan für Stufe 2b schreiben (Vorausschau, feste Grenze, Vorfall, Situation im Katalog der
  Anleitung, Drehbuch-Abschnitt mit knappem Laufwerk). Dafür keine gewöhnliche Schwelle in `thresholds.json` anlegen:
  sie gäbe jedem Bericht eine Soll-Ist-Zeile „nicht gemessen“ und kennt weder Vorausschau noch „Prozent oder GB“. Offen
  ist, wie ein Vorfall des Cache-Laufwerks durch `Join-WorkerPerfIncidents`, `Get-WorkerPerfSituation` und das Lagebild
  läuft (ein voller Cache hält bis zum Neustart an, wäre also meist „chronisch“).
- **Entschieden am 02.12.2026: Weg 2 (Ereignis-Vorfall).** Der Benutzer hat ihn gewählt. Schon früher festgelegt:
  Warnung, wenn das Cache-Laufwerk beim Wachstum der letzten 30 Minuten in unter 60 Minuten voll wäre (erst nach
  10 Minuten Messung und nur bei Wachstum); kritisch unter 10 % oder unter 2 GB frei; Werte änderbar; eigene Situation
  im Katalog der Anleitung mit Kennungen und Zeilen im Quellennachweis; ein Drehbuch-Abschnitt mit knappem Laufwerk für
  Tests und Demo. Ablauf der nächsten Sitzung: den Ereignis-Weg am Code nachvollziehen, Kurzentwurf als Ergänzung im
  Entwurf `docs/superpowers/specs/2026-11-26-schreibcache-design.md`, dem Benutzer vorlegen, dann Plan
  `docs/superpowers/plans/<Datum>-schreibcache-stufe2b.md`, nach OK umsetzen (selbst, ein Reviewer, eine
  Korrekturrunde, Suite einmal am Ende).
- **Die zwei Wege, zum Nachlesen:**
  1. *Leistungsbefund:* ein eigener Befund (Ressource `cache`) läuft durch `Join-WorkerPerfIncidents`. Dafür müssen
     Typ und `lead` (`src/WorkerPerf.Findings.ps1`, um Zeile 364), `Get-WorkerPerfSituation`, das Lagebild, die
     Einordnung der Größe, die Details eines Vorfalls und in der Vorlage `signalSeries`/`RES_WORD` die neue Ressource
     kennen; ein voller Cache wäre fast immer „chronisch“.
  2. *Ereignis-Vorfall:* der Bericht erzeugt aus den Messwerten einen Vorfall vom Typ `ereignis` mit eigener Art
     (`$script:WorkerPerfIncidentEventKinds` in `src/WorkerPerf.Events.ps1`) und eigener Situation. Ereignis-Vorfälle
     haben schon einen eigenen Weg durch Anleitung, Lagebild und Seite, ohne Schwelle und ohne Soll-Ist-Zeile.
  Vor dem Plan beide Wege am Code prüfen (`New-WorkerPerfEventIncidents`, Zeile 355, und die Stellen mit `'ereignis'`
  in `src/WorkerPerf.Guidance.ps1`); Weg 2 sieht nach weniger Eingriffen aus.
- **Stand `main`:** `ceef9cd` (ohne Stufe 2a). Der Benutzer hat am 02.12. „Ok mach weiter“ geantwortet; die Übernahme
  wurde von der Berechtigungsprüfung der Sitzung abgelehnt und braucht ein ausdrückliches OK für den Stand.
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
- Weiter offen aus Lauf 3: Obergrenze für die Ereignisabfrage; Zwischenspeicher für Stammdaten der Prozesse.
- `src/*.html`-Vorlagen und Demo-Seiten brauchen eine Ausnahme in `.gitignore` (Regel `*.html`).
- Die drei Kacheln der Größe stehen in einer eigenen Zeile unter den Diagrammen der Expertenansicht (`#sizeTiles`): im
  Kachelblock hätten sie die Vorgabe „zwei Kachelzeilen auf dem ersten Bildschirm“ gebrochen.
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
  - Entwickeln und pushen auf dem Branch, den die Sitzung vorgibt (zuletzt `claude/eloquent-cori-yzz28w`).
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
