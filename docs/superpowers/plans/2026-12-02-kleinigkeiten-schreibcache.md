# Kleinigkeiten nach dem Schreibcache – Plan (02.12.2026)

Sammelt die Kleinigkeiten aus den Stufen 1, 2a und 2b des Schreibcaches und die Prüfung der Citrix-Seite zum Ändern
der Cache-Werte. Kein neuer Messwert, kein neues Berichtsfeld außer dort, wo es genannt ist.

## Ergebnis der Prüfung (02.12.2026)

Seite „Manage machine catalogs“,
<https://docs.citrix.com/us/en/citrix-virtual-apps-desktops/current-release/install-configure/machine-catalogs-manage.html>,
Abschnitt „Change cache configuration on an existing machine catalog“ (Last published 2.12.2026):

- „After creating a non-persistent catalog with MCSIO enabled, you can use the Set-ProvScheme command to modify the
  following parameters: WriteBackCacheMemorySize, WriteBackCacheDiskSize“
- „This feature is currently applicable to: GCP and Microsoft Azure environments, and a non-persistent catalog with
  MCSIO enabled“
- Voraussetzung: „Update to the latest version of VDA (2308 or later).“
- „These changes only affect new VMs added to the catalog after the change is made. Existing VMs are not affected by
  these changes.“

Folge: die Abhilfe `cache.neuer-katalog-groesseres-laufwerk` („laut Citrix lassen sich die Cache-Werte eines
Maschinenkatalogs nach dem Anlegen nicht mehr ändern“) stimmt für VMware und andere Umgebungen vor Ort, ist aber zu
allgemein. In Azure und GCP lassen sich die Werte mit `Set-ProvScheme` ändern; das wirkt nur auf neu angelegte
Maschinen. Die Seite „Create machine catalogs“ sagt weiter „You cannot change the cache values in a machine catalog
after it is created.“ – beide Seiten widersprechen sich im Wortlaut.

## Global Constraints

Wie im Plan `2026-12-02-schreibcache-stufe2b.md`: Windows PowerShell 5.1, `src/*.ps1` reines ASCII, „Server“ statt
„Host“, keine echten Namen, „Schreibcache“ im Katalog nur als „Schreibcache (MCS)“, Commits englisch im Imperativ, ein
Commit je Task, Test zuerst. Vor dem Commit einer Katalogänderung `tests/GuidanceCatalogue.Tests.ps1`. Geänderte feste
Erwartungen tragen `# Aussage geaendert (Kleinigkeiten Schreibcache)`. Nichts auf `main` ohne ausdrückliches OK für
genau den Stand.

## Task 1: Abhilfe zum Maschinenkatalog berichtigen (Katalog, Nachweis)

- Modify: `src/guidance.de.json`, `docs/guidance/quellen.md`, `tests/GuidanceCatalogue.Tests.ps1`
- Abhilfe `cache.neuer-katalog-groesseres-laufwerk` neu fassen: in Umgebungen vor Ort (etwa VMware) den Katalog mit
  größerem Cache-Laufwerk neu anlegen; in Azure und GCP lassen sich die Werte laut Citrix mit `Set-ProvScheme` ändern
  (VDA 2308 oder neuer), das wirkt nur auf neu angelegte Maschinen. Entweder ein Schritt mit beiden Aussagen oder zwei
  Schritte mit je eigener Kennung (zweite Kennung `cache.cache-werte-set-provscheme`, Quelle „Citrix: Manage machine
  catalogs“). Empfehlung: zwei Schritte, weil die Voraussetzungen verschieden sind.
- Nachweis: neue Zeile „Manage machine catalogs“ mit Adresse, Datum, Kennung und den vier Belegstellen oben; bei
  „Create machine catalogs“ den Widerspruch vermerken.
- Tests: Zahl der Elemente mit Quelle (109 → 110 bei zwei Schritten), Reihenfolge von Vorfall 13 festhalten (siehe
  Task 5).

## Task 2: Wortlaut des Vorfalls und der Anleitung

- Modify: `src/texts.de.json`, `src/guidance.de.json`, `src/report-template.html`, `src/WorkerPerf.Guidance.ps1`,
  Tests in `tests/Events.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Guidance.Tests.ps1`, `tests/report-browser.js`
- „Frei zuletzt“ meint das Ende des Vorfalls, die Kachel der Stufe 2a das Ende der Messung: im Satz und auf der Seite
  „Frei am Ende des Vorfalls“; „Seit {0} unter der Grenze“ wird „Ab {0} unter der Grenze“.
- Bedeutung der Situation `cache`: nicht mehr voraussetzen, dass es einen Cache im Arbeitsspeicher gibt („je nach
  Einrichtung zuerst in einen Cache im Arbeitsspeicher, sonst direkt in die Überlaufdatei“).
- Erster Prüfschritt: Ort „Vorfallsansicht, Abschnitt „Belege““ statt „Zahlen des Vorfalls“; die Seite schreibt
  „Abschnitt „Schreibcache (MCS)““ wie der Katalog.
- Sicht des Benutzers steht zweimal (`userView.eventCache` und `concerned.cache`): unter „Wer war betroffen“ einen
  eigenen Satz („Der Vorfall nennt keine einzelnen Sitzungen.“) oder dieselbe Quelle nutzen. Empfehlung: eine Quelle,
  der Katalog.

## Task 3: Zahlen und Einstellungen

- Modify: `src/WorkerPerf.Events.ps1`, `src/WorkerPerf.EventConfig.ps1`, `src/New-WorkerPerfReport.ps1`,
  `src/report-template.html`, Tests in `tests/Events.Tests.ps1`, `tests/Report.Tests.ps1`
- Grenze im Satz wie auf der Seite formatieren (12,5 % bleibt 12,5 %, 10 bleibt 10).
- Block `cache` immer lesen und prüfen, auch wenn der Schreibcache nicht gemessen wurde; `forecastMinMinutes` größer
  als `forecastWindowMinutes` mit klarer Meldung ablehnen.
- Laufwerk der Größe 0: die Kachel der Stufe 2a zeigt „von 0,0 GB“; ohne Größe nur den freien Platz nennen.

## Task 4: Anzeige der Stufe 2a und Collector

- Modify: `src/report-template.html`, `src/Start-WorkerPerfCapture.ps1`, `src/WorkerPerf.Sources.Windows.ps1`,
  `src/Test-WorkerPerfSources.ps1`, `README.md`, Tests in `tests/report-browser.js`, `tests/Collector.Tests.ps1`,
  `tests/Probe*.Tests.ps1`
- Kachel „Schreibcache (MCS)“ folgt dem gewählten Zeitraum wie die übrigen Kacheln.
- Hilfetext des Collectors nennt die acht Spalten am Ende von `ticks.csv`.
- Warnung beim unlesbaren Cache-Laufwerk: „nicht lesbar“ statt „nicht mehr vorhanden“, wenn der Zugriff scheitert.
- Prüfskript `mcs.cache`: ohne MCS I/O nicht „Ok = False“, sondern „nicht vorhanden“; Laufwerke ohne Buchstaben
  aufführen; „1 Kategorie“; eigener Test für `Read-ProbeMcsDrives`.
- `-Skip Laufwerke` und der Schreibcache: **Entscheidung des Benutzers.** Entweder bleibt es (README sagt es dann
  ausdrücklich), oder `-Skip Laufwerke` lässt auch den Schreibcache weg (dann ohne Abschnitt und ohne Meldung, mit
  Vermerk „nicht gemessen“). Empfehlung: bleibt, weil die Messung nichts kostet und die Meldung wichtig ist.

## Task 5: Tests nachziehen

- Modify: `tests/GuidanceCatalogue.Tests.ps1`, `tests/Report.Tests.ps1`, `tests/Guidance.Tests.ps1`,
  `tests/Skip.Tests.ps1`, `tests/report-browser.js`, `tests/TestHelpers.ps1`
- Reihenfolge der Schritte von Vorfall 13 (Cache-Laufwerk) im Katalogtest festhalten.
- Kennzeichnung `# Aussage geaendert (Schreibcache 2b)` an den Erwartungen nachtragen, die sie nicht tragen.
- Seite: Vorfall der Stufe Warnung allein, Laufwerk ohne Größe, Bericht ohne Vorfall, maskierte Seite.
- Bericht: Vorfall mit `-From/-To` und bei Messwerten, die vorzeitig enden; fehlerhafter Block `cache` bei einer
  Aufzeichnung ohne Schreibcache.
- Katalogtest: ein falsch geschriebener Verweis in den älteren Tabellen des Nachweises fällt auf.

## Task 6: Abschluss

- README (Wortlaut, `-Skip Laufwerke`), Demoseite neu erzeugen, komplette Suite einmal, Browser-Prüfungen je Schema
  und die einmaligen ohne `checkAddress`, ein Reviewer, eine Korrekturrunde nur für wichtige Befunde, Übergabe.

## Nicht in diesem Plan

Die Kleinigkeiten zur Größe des Servers und aus Lauf 3 (Abschnitt 2 der Übergabe: Reihung P3-R75, Rohwerte in den
Belegen des Größenberichts, Obergrenze der Ereignisabfrage, Zwischenspeicher für Stammdaten und weitere) sowie die
frühe Warnung in den Minuten 10 bis 30 (erst am echten Lauf beurteilen).
