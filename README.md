# QM-App Brauerei – Grundgerüst v1.1

Dateien für GitHub Pages: `index.html` (die App), `sw.js` (Offline-Speicher), `manifest.webmanifest`
(App-Symbol), `logo.png`. Daten in Supabase (Schema `qm`).
Ohne Supabase-Eintrag läuft die App im **Demo-Modus** mit Beispieldaten im Browser.

## Was drin ist

| Rolle | Kann |
| --- | --- |
| Mitarbeiter | Heute fällige Stationen sehen, Station per QR scannen, Werte / i. O. / Fotos / Proben erfassen, Mängel melden, Anleitung hinter dem „i“ lesen |
| Chef | zusätzlich „Lage“: Ampel je Bereich, offene Abweichungen mit Maßnahme abschließen, alles von heute |
| Admin | zusätzlich Bereiche, Stationen mit QR-Codes, Prüfpunkte (Soll-, Warn-, Grenzwerte, Rhythmus, Anleitung, Referenzfoto, Foto-Pflicht), Team freischalten |

Prüfpunkt-Arten: i. O. / n. i. O., Messwert, Auswahl, Text, Foto, Probe (erzeugt Probennummer).
Rhythmus: täglich, wöchentlich, monatlich, Quartal, jährlich, bei Bedarf.

Auditfest: Einträge können nicht geändert oder gelöscht werden. Bewertung (grün/gelb/rot),
Benutzer und Uhrzeit setzt die Datenbank selbst. Jede Änderung an einem Prüfpunkt erhöht
dessen Version; jeder Eintrag speichert die damals gültigen Grenzwerte.

## Einrichtung

1. **Supabase → SQL Editor:** Inhalt von `schema.sql` einfügen und ausführen.
2. **Settings → API → Exposed schemas:** `qm` hinzufügen.
3. **Authentication → Providers → Email:** aktiv lassen. Für den Start „Confirm email“
   abschalten, wenn Mitarbeiter keine Mail-Bestätigung machen sollen.
4. In `index.html` oben bei `CFG` eintragen: `SUPABASE_URL`, `SUPABASE_KEY` (anon public key), `BRAUEREI`.
5. `index.html`, `sw.js`, `manifest.webmanifest` und `logo.png` zusammen in einen Ordner des GitHub-Repos legen, GitHub Pages aktivieren.
6. In der App ein Konto anlegen, dann **einmalig** im SQL Editor dich zum Admin machen:
   ```sql
   update qm.mitglieder set rolle = 'admin'
   where user_id = (select id from auth.users where email = 'deine@mail.de');
   ```
7. Ab jetzt alles in der App: Stationen anlegen → Prüfpunkte → QR-Codes drucken → Team freischalten.

## Ohne Empfang

- Die App wird beim ersten Öffnen mit Netz auf dem Handy gespeichert und startet danach auch im Funkloch.
- Prüfungen, Messwerte, Fotos, Proben und Mängel werden offline im Handy gesammelt
  (Leiste oben: „Offline – Erfassen geht weiter · 3 Einträge warten“) und automatisch übertragen,
  sobald wieder Netz da ist. Der Zeitpunkt der Erfassung am Handy bleibt erhalten
  (`erfasst_lokal`), zusätzlich speichert die Datenbank, wann der Eintrag angekommen ist (`erfasst_at`).
- Offline sieht man den letzten geladenen Stand. Neue Daten von Kollegen kommen beim nächsten Netz.
- Nur mit Netz: Anmelden, Admin-Änderungen, Abweichungen abschließen.
- Abmelden ist gesperrt, solange noch Einträge auf Übertragung warten.
- Lehnt die Datenbank einen Eintrag ab (z. B. Prüfpunkt inzwischen deaktiviert), zeigt die Leiste
  „nicht übertragbar – antippen“ mit „Erneut versuchen“ oder „Verwerfen“.
- Im Demo-Modus unter „Ich“ → „Funkloch simulieren“ ausprobieren.

## Updates

- **Neue App-Version:** `index.html` geändert hochladen. Die Handys merken das beim nächsten Öffnen
  (und alle 30 Minuten) und zeigen oben „Neue Version der App verfügbar · Jetzt aktualisieren“.
  Nach dem Aktualisieren erscheint, was neu ist.
  Dafür in `index.html` oben `APP_VERSION` hochzählen und bei `NEU` ein bis drei Sätze eintragen.
  `sw.js` muss dafür nicht geändert werden.
- **Neue Daten:** Die App holt alle zwei Minuten den aktuellen Stand, sobald sie offen ist und Netz hat,
  und sofort, wenn das Netz zurückkommt.

## Aufs Handy legen

iPhone: in Safari öffnen → Teilen → „Zum Home-Bildschirm“. Android: in Chrome → Menü → „App installieren“.
Dann startet die App ohne Browserleiste wie eine normale App. Für ein gutes Symbol `logo.png` quadratisch,
mindestens 512 × 512 Pixel.

## QR-Codes

Jeder Code enthält die Adresse der App mit `#station=<code>`. Scannen mit der App
oder mit der normalen Handykamera öffnet direkt die Station. Drucken unter
Admin → Stationen → „Alle QR-Codes drucken“ (2 Etiketten pro Zeile, mit Logo).
Tipp: laminieren oder als Aufkleber für Nassbereiche drucken.

## Logo

Datei `logo.png` neben `index.html` legen. Erscheint oben in der App und auf den QR-Etiketten.

## Noch nicht drin (nächste Ausbaustufen)

- Labor: Ablesetermine Tag 3/7/14, Befund nachtragen und automatisch der Probe/Charge zuordnen
- Chargenkette Rohstoff → Sud → ZKT → DT → Abfüllung → Palette
- Trendwarnung über mehrere Werte, Push-Nachrichten, Wochenmail
- Export (PDF/CSV) und Archiv nach Aufbewahrungsfrist
