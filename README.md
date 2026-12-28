# Lichtpult

Mac-App zum Aufräumen der Fotos-Mediathek. Findet verwackelte, schwarze, überbelichtete und verdeckte Bilder,
zeigt Strecken derselben Szene und Duplikate und sucht Bilder nach Beschreibung. Alles läuft auf dem Mac.

Bauen und starten: `scripts/bauen.sh && open build/Lichtpult.app`

## Womit es arbeitet
- **Belichtung und Schärfe:** direkt aus den Bildpunkten gemessen (`Quality.swift`), dazu Apples Ästhetikmodell als Indiz.
- **Strecken und Duplikate:** 768-stellige Bildvektoren aus Apples Vision-Framework.
- **Suche:** SigLIP 2 als Core-ML-Modell (Apache 2.0), feste Version mit Prüfsumme. Base oder So400m, wählbar in den
  Einstellungen (`Models.swift`). Jedes Modell hat eigene Vektoren in der Datenbank, ein Wechsel überschreibt nichts.
- **Zweckfotos:** 34 Motive (`Purpose.swift`), je ein paar Beschreibungen, verglichen mit den Suchvektoren. Ein Motiv muss
  deutlich besser passen als jede Erinnerungsbeschreibung. Favoriten, Gesichter und Bilder innerhalb der Nachweisfrist
  fehlen immer. Entscheidungen stehen als Vektoren in der Tabelle `lessons` und verschieben Grenzfälle.
- **Entscheiden:** `Verdict.swift`. Ein Klick auf ein Bild öffnet es groß und markiert nie. Entschieden wird nur über Haken und Kreuz auf der Kachel, in der Großansicht oder mit K und X.
- **Großansicht:** zeigt erst die Fassung auf dem Mac und holt von selbst eine mit bis zu 2048 Punkten aus iCloud, wenn die lokale zu klein ist.
- **Serienaufnahmen (Bursts):** `Burst.swift`. Löscht man das Titelbild (`representsBurst`), verschwindet die ganze Serie, löscht man
  andere Bilder, verschwinden nur diese. Gemessen am 2026-12-28 mit erzeugten Bildern unter iOS 26.3 im Simulator, von Apple nicht
  dokumentiert, unter macOS ungetestet. Deshalb bleibt das Titelbild in der Ablage, solange andere Bilder der Serie behalten werden.
  Die erste teilweise Löschung auf einem Mac betrifft nur eine Serie. Fehlt danach ein behaltenes Bild, warnt die App und löscht
  Serien nur noch im Ganzen (`serienTeilweise` in den Voreinstellungen). Nach jedem Löschen sieht sie nach, was wirklich weg ist.
- **Persönliches Modell:** `Taste.swift`, eine kleine logistische Regression über den Suchvektoren, trainiert aus den
  Tabellen `decisions` und `preferences`. SigLIP 2 bleibt unverändert. Es schlägt erst etwas vor, wenn es an
  zurückgehaltenen Tagen nachweislich trifft. Für Strecken lernt `PickRule` Abweichungen von der festen Bewertung und
  ersetzt sie nur, wenn sie besser vorhersagt.
- **Erklärung des Lernens:** `HowItLearns.swift`, geöffnet über „So lernt Lichtpult“ in den Einstellungen und das Info-Symbol auf
  „Für dich“. Alle Zahlen kommen aus dem laufenden Modell: `Taste.tested` sind die Werte an zurückgehaltenen Tagen, `Taste.reasons`
  zerlegt den Wert eines Bildes so, dass die Summe genau stimmt.
- **Daten:** `~/Library/Application Support/Lichtpult`, SQLite. Bilder werden nicht kopiert.

## Löschen
Der einzige Löschweg ist `AppModel.deleteConfirmed`, aufgerufen vom Bestätigungsdialog der Ablage. Bei der
Fotos-Mediathek fragt macOS danach noch einmal; die Bilder bleiben bis zu 30 Tage in „Zuletzt gelöscht“.

## Testen ohne Mediathek
    swift test
    .build/release/lichtpult-werkbank erzeugen /tmp/bilder
    .build/release/lichtpult-werkbank messen /tmp/bilder
    .build/release/lichtpult-werkbank zweckbilder /tmp/bilder
    .build/release/lichtpult-werkbank zweckstatistik <Kopie der Datenbank>
    .build/release/lichtpult-werkbank lernstatistik <Kopie der Datenbank>
    PRUEFSTAND=1 scripts/bauen.sh
    LICHTPULT_ABLAGE=/tmp/ablage LICHTPULT_ORDNER=/tmp/bilder build/pruefstand/Lichtpult.app/Contents/MacOS/Lichtpult
