# Messübersicht im oberen Bereich des Berichts

**Auftrag:** im oberen Bereich den Gesamtzustand des Servers im Messzeitraum zeigen, so, dass ein Screenshot als
Messübersicht und Beleg dient. Freigegeben am 24.12.2026.

**Ziel:** Ursache und Wirkung stehen auf einer Zeitachse untereinander; das Bild trägt alles, was ein Beleg braucht.
**Nicht-Ziele:** neue Messwerte, neue Berichtsdaten, Änderungen am Collector.

## Wege

1. **Kurven unter den Vorfällen, dazu ein Bild (gewählt):** zeigt Höhe und Zeitpunkt; kostet Höhe über der Liste.
2. Nur Farbbalken je Messwert: flacher, zeigt aber nicht, wie hoch ein Wert war.
3. Eigene Beleg-Seite: oben bleibt alles schlank, der Gesamtzustand fehlt aber auf den ersten Blick.

## Festlegungen

- Zeilen: CPU, Arbeitsspeicher, Datenträger, Dateifreigaben, Eingabeverzögerung, Sitzungen. Ø, Max, Soll und Bewertung
  kommen aus dem Soll-Ist-Vergleich (`sollIst`), die Kurve aus den Reihen der Messwerte (höchster Wert je Bildpunkt).
- Grau unter dem Soll, gelb und rot darüber, gestrichelte Soll-Grenze. Der Zustand steht immer als Symbol und Wort.
- Nicht Gemessenes heißt „○ nicht gemessen“; Lücken der Messung bleiben Lücken; die Zahl der gemessenen von den fälligen
  Takten steht dabei.
- Bild: PNG, 2800 Pixel breit, aus den Berichtsdaten gezeichnet, nicht aus dem Fenster. Der Schalter „ohne Namen“ gilt für
  Bild und Dateiname.
- Bei 1440 x 900 bleibt der erste Prüfschritt ohne Rollen sichtbar. Unter 760 Pixel Breite stehen die Zahlen über der Kurve.
