# Lichtpult

Mac-App zum Aufräumen der Fotos-Mediathek. Findet verwackelte, schwarze, überbelichtete und verdeckte Bilder,
zeigt Strecken derselben Szene und Duplikate und sucht Bilder nach Beschreibung. Alles läuft auf dem Mac.

Bauen und starten: `scripts/bauen.sh && open build/Lichtpult.app`

## Womit es arbeitet
- **Belichtung und Schärfe:** direkt aus den Bildpunkten gemessen (`Quality.swift`), dazu Apples Ästhetikmodell als Indiz.
- **Strecken und Duplikate:** 768-stellige Bildvektoren aus Apples Vision-Framework.
- **Suche:** SigLIP 2 als Core-ML-Modell (Apache 2.0), feste Version mit Prüfsumme. Base oder So400m, wählbar in den
  Einstellungen (`Models.swift`). Jedes Modell hat eigene Vektoren in der Datenbank, ein Wechsel überschreibt nichts.
- **Daten:** `~/Library/Application Support/Lichtpult`, SQLite. Bilder werden nicht kopiert.

## Löschen
Der einzige Löschweg ist `AppModel.deleteConfirmed`, aufgerufen vom Bestätigungsdialog der Ablage. Bei der
Fotos-Mediathek fragt macOS danach noch einmal; die Bilder bleiben bis zu 30 Tage in „Zuletzt gelöscht“.

## Testen ohne Mediathek
    swift test
    .build/release/lichtpult-werkbank erzeugen /tmp/bilder
    .build/release/lichtpult-werkbank messen /tmp/bilder
    PRUEFSTAND=1 scripts/bauen.sh
    LICHTPULT_ABLAGE=/tmp/ablage LICHTPULT_ORDNER=/tmp/bilder build/pruefstand/Lichtpult.app/Contents/MacOS/Lichtpult
