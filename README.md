# risextractor

Ein Docker-Container, der Sitzungen, Tagesordnungspunkte und Dokumente aus einem
**SessionNet**-Ratsinformationssystem (RIS) ausliest, als JSON/PDF ablegt und die
Dokumente optional nach **Paperless-ngx** hochlädt.

## Was passiert

Für jede Sitzungs-ID im konfigurierten Bereich:

1. Sitzungsseite (`si0050.asp`) und TOP-Liste (`si0057.asp`) abrufen,
2. alle verlinkten Dokumente (`getfile.asp`) der Sitzung und ihrer TOPs sammeln,
3. Dokumente herunterladen, je Dokument eine Metadaten-JSON danebenlegen,
4. optional nach Paperless-ngx hochladen – nur Neues oder Geändertes (SHA-256-Prüfsumme),
5. je Sitzung eine `session_<SID>.json` schreiben.

Gedacht ist ein Aufruf per Zeitplan (`update.sh`, z. B. aus cron):
ein Durchlauf, danach endet der Container.

### Ablage

```
output/
├── session_0549.json                     Sitzung mit TOPs und Dokumentliste
├── checksums.json                        Upload-Status je RIS-Dokument-ID (Paperless)
└── documents/
    └── 0549_20260323/                    <SID>_<Sitzungsdatum>
        ├── 0549_20260323_002487_Vorlage.pdf     <SID>_<Datum>_<TOP-ID>_<Originalname>
        └── 0549_20260323_002487_Vorlage.json    Metadaten (Gremium, TOP, URLs …)
```
`output/` liegt im Projektordner (lokal wie im Container).

## Einrichtung mit Docker

1. Projekt auf den Docker-Host bringen (`git clone` oder Ordner kopieren).
2. `config/runtime.yml` aus [`config/runtime.yml.template`](config/runtime.yml.template) anlegen und
   ausfüllen – mindestens `ris.base_url` und `ranges.sessions`, für Paperless `paperless.*`.
3. **Image bauen**: `docker compose build` (optional – `update.sh` baut es bei Bedarf selbst
   und startet den Container je Lauf).
4. **Erstbefüllung**: `bash update.sh voll` – arbeitet den ganzen Bereich `ranges.sessions` ab.
5. **Regelmäßig** per cron o. ä. als Benutzer mit Docker-Rechten, z. B. täglich 05:30:
   ```bash
   bash /pfad/zu/risextractor/update.sh
   ```

Ausgaben stehen in `update.log` (auf 5000 Zeilen gekürzt). Eine `flock`-Sperre verhindert
überlappende Läufe; Paperless-Uploads geschehen im selben Lauf.

### update.sh

| Aufruf | Wirkung |
|---|---|
| `update.sh` | nur rund um die höchste gespeicherte Sitzung: 20 IDs zurück (neue Dokumente, Protokolle), 30 voraus (neu angelegte Sitzungen) |
| `update.sh 40:60` | dito mit eigenem Fenster `ZURÜCK:VORAUS` |
| `update.sh voll` | ganzer Bereich `ranges.sessions` aus `config/runtime.yml` |
| `update.sh 540 560` | Sitzungs-IDs 540 ≤ ID < 560 |
| `update.sh recheck` | fehlgeschlagene Paperless-Uploads gegen Paperless prüfen und nachladen |

Der Code ist fest im Image; eingebunden werden nur `config/` (lesend) und `output/`.
`update.sh` führt vor jedem Lauf `docker compose build -q` aus: Nach einem `git pull` läuft
automatisch die neue Version, ohne Änderungen greift der Build-Cache.
Bei Einzelaufrufen per `docker compose run` nach Code-Änderungen vorher `docker compose build`.

### Einzelaufrufe

```bash
docker compose run --rm risextractor --sessions 549 550
docker compose run --rm --entrypoint python risextractor /app/scraper/paperless_recheck.py --dry-run
docker compose run --rm --entrypoint python risextractor /app/scraper/paperless_check_single.py --doc-id 12345
```

## Lokal ohne Docker

```bash
cd scraper
python -m venv .venv && . .venv/bin/activate     # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python scraper.py --recent             # wie update.sh
python scraper.py                      # ganzer Bereich ranges.sessions (wie update.sh voll)
```

Die Skripte müssen aus `scraper/` gestartet werden: Sie lesen `defaults.yml` und
`../config/runtime.yml` relativ zum aktuellen Verzeichnis; Ausgaben landen in `output/` im Projektordner.

Jeder Aufruf ist genau ein Durchlauf; einen eingebauten Dauerbetrieb gibt es nicht.
Optionen von `scraper.py`: `--sessions START END`,
`--recent [ZURÜCK:VORAUS]` (Standard `20:30`).

## Konfiguration

Zwei Ebenen, rekursiv zusammengeführt:

| Datei | Zweck | Im Git |
|---|---|---|
| `scraper/defaults.yml` | Standardwerte | ja |
| `config/runtime.yml` | eigene Einstellungen, überschreibt Defaults, enthält den Paperless-Token | **nein** |

Alle Schlüssel mit Erklärung stehen in [`config/runtime.yml.template`](config/runtime.yml.template). Überblick:

| Schlüssel | Default | Bedeutung |
|---|---|---|
| `ris.base_url` | – (Pflicht) | Basis-URL des SessionNet, mit `/` am Ende |
| `ranges.sessions.start` / `.end` | 1 / 1000 | Sitzungs-IDs `start` ≤ ID < `end` (für `update.sh voll`) |
| `scraper.request_timeout` | 30 | HTTP-Timeout in Sekunden |
| `scraper.output_dir` | `documents` | Dokumentablage, **relativ zu** `storage_json.output_dir` |
| `storage_json.enabled` | true | `session_<SID>.json` schreiben (nötig für `--recent`) |
| `storage_json.output_dir` | `../output` | Basisverzeichnis für alle Ergebnisse |
| `paperless.enabled` | false | Upload nach Paperless-ngx |
| `paperless.url` | `http://paperless:8000` | Paperless-Adresse |
| `paperless.token` | leer | API-Token (geheim) |
| `paperless.checksum_file` | `checksums.json` | Upload-Status, liegt in `storage_json.output_dir` |

## Paperless-ngx

1. In Paperless einen Benutzer mit Upload-Recht anlegen und dessen API-Token in `paperless.token` eintragen.
2. Drei benutzerdefinierte Felder vom Typ **Text** anlegen, Namen exakt so:
   - `sitzungsname` – Gremium, Sitzungsname, Überschrift
   - `top` – TOP-Nummer und -Titel
   - `dokumentenname` – RIS-Dokument-ID + Titel (Grundlage für die Duplikatsuche)
3. `paperless.enabled: true` setzen. Als Erstelldatum wird das Sitzungsdatum gesetzt.
4. `paperless.url` muss **aus dem Container** erreichbar sein: LAN-IP der NAS (`http://<ip>:8000`) oder –
   bei einem Containernamen wie `http://paperless:8000` – das Netzwerk des Paperless-Projekts in
   `docker-compose.yml` einbinden (auskommentierter Block `networks`).

Fehlt ein Feld, wird es beim Upload ausgelassen (ohne Fehler).

### Prüfwerkzeuge

Aus `scraper/` oder per Docker (siehe Einzelaufrufe):

```bash
# Einträge aus checksums.json gegen Paperless prüfen und Fehlendes nachladen
python paperless_recheck.py --dry-run                  # nur anzeigen
python paperless_recheck.py --filter-status error      # ok | error | all

# Einzelne RIS-Dokument-ID in Paperless suchen (Exitcode 0 = gefunden)
python paperless_check_single.py --doc-id 12345
```

## Bekannte Einschränkungen

- Keine Tests; Selektoren sind auf das SessionNet-Standardlayout abgestimmt.
- Sitzungs-IDs werden linear abgefragt – Bereich eng halten, um das RIS nicht unnötig zu belasten.
- `--recent` setzt voraus, dass Sitzungs-IDs mit der Zeit steigen; Sitzungen weit unterhalb der höchsten bekannten ID
  werden nur bei `update.sh voll` erneut geprüft.
- `paperless_uploader.py` und `temp_patch_paperless.py` sind Altlasten und werden nicht verwendet.

## Lizenz

Siehe [LICENSE](LICENSE).
