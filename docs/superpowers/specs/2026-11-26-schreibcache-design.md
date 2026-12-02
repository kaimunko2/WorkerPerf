# Schreibcache von MCS als Messwert – Entwurf

Stand: 26.11.2026. Vom Benutzer gewählt: nur MCS mit Speicheroptimierung (MCS I/O); zeigen und melden;
Vorausschau und feste Grenze; Probelauf am echten Server zuerst; Messung über Dateisystem und Leistungsindikatoren getrennt.

## Ziel

Ein Admin sieht im Bericht, wie voll der Schreibcache eines nicht persistenten Servers ist, und wird gewarnt,
bevor das Cache-Laufwerk vollläuft. Heute schickt die Anleitung ihn nur von Hand zur Datei `mcsdif.vhdx`.

## Abgrenzung

- Nur MCS I/O. PVS und MCS ohne Speicheroptimierung: der Messwert fehlt, der Bericht zeigt nichts dazu.
- Kein Einfluss auf die Einordnung anderer Vorfälle (Speicher, Laufwerk) und auf den Bericht zur Größe des Servers.

## Stufe 1: Prüfschritt (vor allem anderen)

`Test-WorkerPerfSources.ps1` bekommt die Prüfung `mcs.cache`:

- sucht `mcsdif.vhdx` im Stammverzeichnis jedes fest eingebauten lokalen Laufwerks;
- nennt Laufwerksbuchstabe, Größe der Datei, Größe und freien Platz des Laufwerks;
- listet jede Kategorie von Leistungsindikatoren, deren Name mit `Citrix MCS` beginnt, mit ihren Indikatoren,
  Instanzen und aktuellen Werten;
- findet sie nichts, steht das als Ergebnis da (kein Fehler).

Die Ausgabe läuft durch die bestehende Maskierung. Der Benutzer lässt den Schritt einmal auf einem Server mit
MCS I/O laufen; erst mit dieser Ausgabe wird Stufe 2 festgelegt (Indikatornamen, Ort der Datei).

## Stufe 2: Messwert, Anzeige, Meldung

**Messung je Takt** (nur wenn die Datei beim Start gefunden wurde):

| Wert | Quelle | Pflicht |
|---|---|---|
| Größe der Überlaufdatei (MB) | Dateisystem | ja |
| freier Platz und Größe des Cache-Laufwerks (MB) | Dateisystem | ja |
| Cache im Arbeitsspeicher (MB) | Leistungsindikator „Citrix MCS“, Name aus Stufe 1 | nein (optionaler Zähler) |

Die Werte stehen als optionale Spalten in der Aufzeichnung; alte Aufzeichnungen bleiben lesbar.

**Anzeige:** eine Kachel „Schreibcache“ (frei auf dem Cache-Laufwerk, Größe der Überlaufdatei) und eine Kurve in
der Expertenansicht. Ohne Messwert erscheint beides nicht. Ist die Überlaufdatei seit Beginn der Messung
gewachsen, steht das als Hinweis an der Kachel („Cache im Arbeitsspeicher ist übergelaufen“) – kein Vorfall.

**Meldung** (neue Schwelle `mcs.cachefree` in `thresholds.json`, Werte änderbar):

- Warnung: beim Wachstum der letzten 30 Minuten wäre das Laufwerk in weniger als 60 Minuten voll.
- Kritisch: weniger als 10 % oder weniger als 2 GB frei.
- Die Vorausschau braucht mindestens 10 Minuten Messung und ein Wachstum über 0; sonst gibt es keine Warnung.

**Anleitung:** neue Situation im Katalog mit Prüfschritten, Abhilfen und Ansprechpartner; die vorhandenen
Schritte zu `mcsdif.vhdx` verweisen darauf. Jeder Schritt mit Quelle bekommt eine Kennung (Baustein
„Kennungen im Katalog“ muss vorher umgesetzt sein).

**Simulation:** ein Drehbuch-Abschnitt, in dem die Überlaufdatei wächst und das Laufwerk knapp wird, für Tests
und Demoseite.

## Ergebnis des Probelaufs (30.11.2026)

Ein Lauf des Prüfschritts auf einem Server mit MCS I/O (Windows Server 2022, Windows PowerShell 5.1, 4 vCPU, 44 GB RAM,
VMware):

- **Ort der Datei:** `mcsdif.vhdx` liegt im Stammverzeichnis von `D:`; das Laufwerk trägt die Bezeichnung `MCSWCDisk`
  (NTFS, 60 GB).
- **Größe lesbar:** die Größe der Datei war bei laufendem Server lesbar (20,5 GB), ohne Fehler.
- **Freier Platz:** 19,8 von 60 GB frei (32 %). Neben der Überlaufdatei belegt also noch anderes rund 21 GB auf dem
  Cache-Laufwerk; der freie Platz des Laufwerks ist deshalb das Maß für die Meldung, nicht die Größe der Datei.
- **Leistungsindikatoren:** es gibt auf diesem Server keine Kategorie, deren Name mit „Citrix MCS“ beginnt. Kategorien
  mit „Citrix“: Citrix Printing, CitrixBrokerAgent, Citrix Printing Load Balancer, Citrix Profile Management. Ob der
  Treiber unter einem Namen ohne „Citrix“ zählt, hat der Lauf nicht gezeigt.

Folgen für Stufe 2:

- Der Cache im Arbeitsspeicher wird nicht gemessen (kein Indikator); die Zeile dazu in der Tabelle der Messung entfällt.
  Kachel und Kurve zeigen freien Platz des Cache-Laufwerks und Größe der Überlaufdatei.
- Das Cache-Laufwerk wird über die Datei `mcsdif.vhdx` im Stammverzeichnis erkannt, nicht über Buchstabe oder
  Bezeichnung.
- Die Texte der Anleitung, die auf die Indikatoren „Citrix MCS“ verweisen, sagen künftig, dass es sie nicht auf jedem
  Server gibt.

## Teilung von Stufe 2 (01.12.2026)

Stufe 2 wird in zwei Plänen umgesetzt:

- **2a – messen und zeigen:** Spalten der Aufzeichnung, Abschnitt mit Kachel und Kurve, Hinweis auf den Überlauf
  (`docs/superpowers/plans/2026-12-01-schreibcache-stufe2a.md`).
- **2b – melden:** Vorausschau, feste Grenze, Vorfall und Situation im Katalog der Anleitung. Die Meldung braucht eine
  eigene Regel: ein gewöhnlicher Eintrag in `thresholds.json` gäbe jedem Bericht eine Soll-Ist-Zeile „nicht gemessen“,
  auch auf Servern ohne MCS, und kennt weder die Vorausschau noch „Prozent oder GB“. Der Plan dazu entsteht nach 2a.

## Wortlaut des Hinweises auf den Überlauf (01.12.2026)

Der Hinweis der Kachel lautet nicht „Cache im Arbeitsspeicher ist übergelaufen“, sondern nennt die Beobachtung und beide
möglichen Gründe: „Schreibvorgänge gingen auf das Cache-Laufwerk (der Cache im Arbeitsspeicher reichte nicht oder ist
nicht eingerichtet)“. Ein Maschinenkatalog kann MCS I/O auch nur mit dem Cache-Laufwerk nutzen; dann sagt das Wachstum
der Datei nichts über einen Cache im Arbeitsspeicher.

## Stufe 2b: melden – Kurzentwurf (02.12.2026)

Vom Benutzer entschieden: Ereignis-Vorfall (Typ `ereignis`), keine Schwelle in `thresholds.json`.

**Regel je Takt** (nur Takte mit Messwert; ohne Messwert kein Vorfall und kein Hinweis):

- *kritisch:* frei unter 10 % der Größe des Cache-Laufwerks oder unter 2 GB;
- *Warnung:* Vorausschau. Verglichen wird der freie Platz mit dem ältesten Messwert der letzten 30 Minuten; liegen
  mindestens 10 Minuten dazwischen und ist der freie Platz gesunken, gilt: frei ÷ Abnahme je Minute unter 60 Minuten.

**Vorfall:** Takte, für die die Regel gilt, bilden einen Vorfall; Lücken bis 30 Minuten trennen nicht. Beginn ist der
erste, Ende der letzte solche Takt. Ein Vorfall, der die kritische Grenze erreicht, hat Schwere 2, sonst 1. Er hat die
Art `cache`, keine Sitzungen, keine Benutzer, keine Muster. Als Belege trägt er ein bis zwei Einträge: „Warnung ab“ und
„Kritisch ab“, jeweils mit Uhrzeit und Messwert. Neue Funktion `New-WorkerPerfCacheIncidents`; der Bericht hängt ihre
Vorfälle hinter die Vorfälle aus Ereignissen. Der Schnelllauf und der Bericht zur Größe bleiben unberührt.

**Zahlen:** neuer Block `cache` in `src/thresholds.json`, gelesen wie der Block `events` (fehlt er, gelten die
Vorgaben): `forecastWindowMinutes` 30, `forecastMinMinutes` 10, `forecastFullMinutes` 60, `critFreePct` 10,
`critFreeGB` 2. Der Block erzeugt keine Soll-Ist-Zeile.

**Im Bericht:**

- Name: „Cache-Laufwerk läuft voll“ (Warnung) oder „Cache-Laufwerk fast voll“ (kritisch); Kurzwort an der Zeitachse
  „Schreibcache“. Statt „Vorfall aus Ereignissen“ steht bei dieser Art „Warnung aus Messwerten“.
- Satz, Beispiel: „14:47–15:00: Das Cache-Laufwerk läuft voll. Frei zuletzt 3,3 von 60,0 GB (5,5 %); in den 30 Minuten
  vor 14:47 nahm der freie Platz um 13,2 GB ab, bei diesem Tempo wäre das Laufwerk um 15:46 voll gewesen. Seit 14:58
  unter der Grenze von 10 %.“
- Details des Vorfalls: der Satz, die Zahlen (frei zuletzt, niedrigster Stand, Abnahme, Vorausschau, geltende Grenzen),
  die Belege und ein Verweis auf den Abschnitt „Schreibcache (MCS)“ der Expertenansicht. Keine Liste „Muster“, keine
  Ereignistabelle.
- Sicht des Benutzers (neuer Text im Katalog): „Betrifft alle Sitzungen des Servers, sobald das Laufwerk voll ist.“

**Lagebild:** eigener Teil „Cache-Laufwerk läuft voll (n)“ statt „Absturz oder Fehler“. Kritisch macht das Lagebild
rot, eine Warnung allein gelb. Die Zeit des Vorfalls zählt nicht zu den „Minuten mit spürbarer Störung“ (eine Warnung
ist noch keine Störung). In der Reihung steht er wie jeder Ereignis-Vorfall in der ersten Klasse, dort hinter den
Vorfällen mit betroffenen Sitzungen.

**Anleitung:** neue Situation `cache` in `src/guidance.de.json` (Bedeutung, Auswirkung, Prüfschritte, Abhilfen,
Ansprechpartner); der vorhandene Schritt `disk.mcs-io-cache` verweist auf sie. Schritte mit Quelle bekommen Kennungen
`cache.<name>` und Zeilen in `docs/guidance/quellen.md`.

**Simulation:** Szene `cache` im Drehbuch „Stunde“: ab Minute 40 wächst die Überlaufdatei um 1,8 GB je Minute statt um
40 MB. Warnung ab etwa Minute 47, kritisch ab etwa Minute 58, am Ende 3,3 GB frei. Die Drehbücher „Ursachen“ und „Tag“
bleiben ohne Meldung. Die Demoseite zeigt damit einen Vorfall mehr.

### Umgesetzt am 02.12.2026 (Plan `docs/superpowers/plans/2026-12-02-schreibcache-stufe2b.md`)

Abweichungen vom Kurzentwurf:

- Lagebild: der Teil heißt „Platzmangel auf dem Cache-Laufwerk (n)“, weil der Satz mit „Handlungsbedarf wegen …“
  beginnt.
- Kürzel der Situation und Wort auf der Zeitleiste: „Cache“ (der Katalogtest erlaubt höchstens zwölf Zeichen).
- Es bleibt bei fünf Kennzahlen; die Zahl der Vorfälle des Cache-Laufwerks steht als `lagebild.kpis.cache` nur in den
  Berichtsdaten.
- Die Vorfallsansicht nennt den Bereich „Schreibcache (MCS)“ der Expertenansicht als Text, nicht als Verweis zum
  Anklicken.
- Zeiten der Szene bei Takten von 2 s: Warnung ab 2818 s, kritisch ab 3508 s; die Abnahme im Satz beträgt 13,1 GB.
- Die Faktenwerte `free` und `total` gibt es nicht; kein Text des Katalogs braucht sie.
- Nach dem Review entschieden: Abnahme und „voll um“ nennen die Vorausschau des letzten Takts der Warnung
  (`event.cache.forecastAt`), weil der erste Takt der langsamste Moment des Vorfalls ist.
- Mit `-Skip Laufwerke` entsteht der Vorfall weiter, weil der Schreibcache seit Stufe 2a trotzdem gemessen wird.

## Offene Punkte

- ein zweiter Server oder eine andere VDA-Version, um zu sehen, ob das Fehlen der Indikatoren die Regel ist;
- was neben der Überlaufdatei auf dem Cache-Laufwerk liegt (etwa Auslagerungsdatei, Ereignisprotokolle).
