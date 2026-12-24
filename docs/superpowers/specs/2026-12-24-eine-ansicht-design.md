# Eine Ansicht und ein sparsamerer Collector – Entwurf

Freigegeben am 24.12.2026 („Entwurf umsetzen“), wie im Gespräch vorgelegt.

## Absicht

Ein Admin soll von „Benutzer melden: langsam“ in möglichst wenigen Schritten zu Ursache und nächstem Schritt kommen, und
die Messung soll den Server möglichst wenig kosten.

Befunde der Prüfung (Demo-Bericht, 1440 x 900 und 390 x 844): Vorfälle beginnen unter dem ersten Bildschirm (1089 px,
am Telefon 2452 px); 10 von 13 Vorfällen sind „kritisch“; die Zeile mit dem Verursacher ist abgeschnitten; der Bericht
lässt prüfen, was er selbst gelesen hat (Energiesparplan); die Ansichten „Geführt“ und „Experte“ zeigen vieles doppelt.
Kosten: Prozessabfrage über WMI 0,4 s je Schnappschuss bei 800 Prozessen (Prüfskript auf einem echten Server);
Umrechnen der Zählerwerte rund 40 ms je Takt (nachgestellt, PowerShell 7 unter Linux); Auswertung 22 s für eine Stunde.

## Ziele

1. **Eine Ansicht.** Oben Lage und Zeitleiste, links die Liste (Vorfälle nach Rang, Zustand des Servers, Tage vor der
   Messung), rechts das Gewählte; ohne Wahl der wichtigste Vorfall. „Alle Messwerte“ (bisher Expertenansicht) klappt
   darunter auf. Am Telefon erst die Liste, dann der Vorfall.
2. **Rangfolge sichtbar.** Nach Betroffenen und Dauer (die vorhandene Regel); gleiche Situation mit gleichem Verursacher
   steht als eine Zeile mit Anzahl. Der Verursacher steht ungekürzt in der Zeile.
3. **Suche** nach Benutzer, Anwendung oder Uhrzeit im Kopf.
4. **Schritte.** Was das Zustandsbild mit „In Ordnung“ beantwortet, steht unter „Schon geprüft“ statt als Auftrag; das
   gilt auch für den Kopiertext. Zuerst höchstens drei Schritte.
5. **Collector.** Prozesse direkt über Windows statt über WMI, Stammdaten je Prozess nur einmal, Umrechnen der Zähler
   in kompiliertem Code, eine Lastgrenze mit Vermerk im Bericht.
6. **Auswertung.** Doppelte Arbeit (Katalogprüfung, zweites Einlesen für die Namen) entfällt, wo das Ergebnis gleich bleibt.

## Nicht-Ziele

Neue Messwerte, neue Vorfallsregeln, Vergleich mehrerer Server, Änderungen am Größenbericht, dunkle Darstellung.

## Was scheitern hieße

Andere Messwerte, ein geändertes Format vorhandener Spalten, eine schwächere Maskierung, oder ein Collector, der an einem
Server ohne die direkte Abfrage nicht mehr misst. Der bisherige Weg (WMI, PowerShell) bleibt deshalb als Rückfall.

## Lösungswege

- **Eine gemeinsame Ansicht (gewählt):** Liste und Vorfall nebeneinander, Messwerte aufklappbar. Mehr Umbau, keine Doppelung.
- **Zwei Ansichten straffen:** weniger Umbau, die Doppelung bleibt.

## Festgelegt

- Reihenfolge: Oberfläche, Collector, Auswertung.
- Dateiformat 3 bleibt; hinzu kommen nur Angaben in `meta.json`.
- Alte Adressen (`#v=expert…`, `#v=guided&i=7`) öffnen weiter die passende Stelle.
- Was der Collector unter Windows wirklich spart, zeigt erst ein Lauf auf einem echten Server; bis dahin steht das so im README.

## Der umsetzenden Seite überlassen (Entscheidungen der Umsetzung)

- Nur helle Farben; die dunkle Darstellung der Expertenansicht entfällt mit ihr.
- Die fünf Kennzahl-Kacheln entfallen: der Satz des Lagebilds nennt dieselben Zahlen.
- Die Ereignisse stehen in der Zeitleiste in einer Zeile; nach Gruppen stehen sie im Reiter „Ereignisse“.
- Lastgrenze: Prozessorzeit des Collectors über 60 s, gemessen an der Kapazität des Servers; Standard 2 %. Darüber
  verdoppelt sich der Abstand der Schnappschüsse (höchstens das Vierfache) und die Verdichtung ruht; unter der Hälfte
  der Grenze geht es stufenweise zurück. Der schnelle Takt bleibt unverändert, denn an ihm hängen die Vorfallsregeln.
