# Mitmachen

Jede Seite der Website hat ein Stift-Symbol und unten den Link „Diese Seite bearbeiten“. Er öffnet die
Datei im GitHub-Editor. GitHub legt beim ersten Mal eine Kopie (Fork) an, und aus deiner Änderung wird ein
Pull Request. Das Redaktionsteam prüft und übernimmt ihn.

## Dateien

Jede Datei beginnt mit einem Block zwischen `---`-Zeilen (Front Matter), danach folgt der Text als HTML.

- `title`: Überschrift
- `permalink`: die Adresse der Seite. **Bei bestehenden Inhalten nicht ändern**, sonst gehen Links kaputt.
- `publish` (Blogbeiträge): ab wann der Beitrag erscheint, z. B. `"2026-12-01 09:00:00"`
- `lat` / `lng` (Werkstätten): Koordinaten für die Karte

Für eine neue Seite, einen neuen Beitrag oder eine neue Werkstatt kopierst du eine bestehende Datei und passt
`uid` (eine neue, noch nicht vergebene Zahl), `slug`, `permalink` und den Inhalt an.

## Review-Checkliste

- Permalink bestehender Inhalte unverändert
- keine personenbezogenen Daten Dritter ohne deren Zustimmung
- Bilder nur mit geklärten Rechten
- `docker compose up --build` baut ohne Fehler (macht auch die CI)
