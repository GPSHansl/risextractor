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

Danach wartet der Scraper `scraper.interval` Sekunden und beginnt von vorn.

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
(mit den empfohlenen Pfaden aus der Vorlage)

## Schnellstart (Docker)

```bash
git clone git@github.com:GPSHansl/risextractor.git
cd risextractor
cp config/runtime.yml.template config/runtime.yml
# config/runtime.yml anpassen: mindestens ris.base_url und ranges.sessions
docker compose up -d --build
docker compose logs -f scraper
```

Einmaliger Lauf statt Dauerbetrieb: in `config/runtime.yml` `scraper.interval: -1` setzen und

```bash
docker compose run --rm scraper
```

## Lokal ohne Docker

```bash
cd scraper
python -m venv .venv && . .venv/bin/activate     # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python scraper.py
```

Die Skripte müssen aus `scraper/` gestartet werden: Sie lesen `defaults.yml` und
`../config/runtime.yml` relativ zum aktuellen Verzeichnis; Ausgaben landen dann unter `scraper/output/`.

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
| `ranges.sessions.start` / `.end` | 500 / 1000 | Sitzungs-IDs `start` ≤ ID < `end` |
| `scraper.interval` | 86400 | Sekunden zwischen Läufen; negativ = nur ein Lauf |
| `scraper.request_timeout` | 30 | HTTP-Timeout in Sekunden |
| `scraper.output_dir` | `output/documents` | Dokumentablage, **relativ zu** `storage_json.output_dir` (empfohlen: `documents`) |
| `storage_json.enabled` | true | `session_<SID>.json` schreiben |
| `storage_json.output_dir` | `output/json` | Basisverzeichnis für alle Ergebnisse (empfohlen: `output`) |
| `storage_mongo.*` | `enabled: false` | optionale MongoDB-Ablage, siehe unten |
| `paperless.enabled` | false | Upload nach Paperless-ngx |
| `paperless.url` | `http://paperless:8000` | Paperless-Adresse |
| `paperless.token` | leer | API-Token (geheim) |
| `paperless.checksum_file` | `checksums.json` | Upload-Status, liegt in `storage_json.output_dir` |

Hinweis: Ohne Anpassung ergeben die Defaults den verschachtelten Pfad
`output/json/output/documents` – deshalb die Empfehlungen in der Vorlage.

## Paperless-ngx

1. In Paperless einen Benutzer mit Upload-Recht anlegen und dessen API-Token in `paperless.token` eintragen.
2. Drei benutzerdefinierte Felder vom Typ **Text** anlegen, Namen exakt so:
   - `sitzungsname` – Gremium, Sitzungsname, Überschrift
   - `top` – TOP-Nummer und -Titel
   - `dokumentenname` – RIS-Dokument-ID + Titel (Grundlage für die Duplikatsuche)
3. `paperless.enabled: true` setzen. Als Erstelldatum wird das Sitzungsdatum gesetzt.

Fehlt ein Feld, wird es beim Upload ausgelassen (ohne Fehler).

### Prüfwerkzeuge

Aus `scraper/` bzw. im Container (`docker compose exec scraper …`):

```bash
# Einträge aus checksums.json gegen Paperless prüfen und Fehlendes nachladen
python paperless_recheck.py --dry-run                  # nur anzeigen
python paperless_recheck.py --filter-status error      # ok | error | all

# Einzelne RIS-Dokument-ID in Paperless suchen (Exitcode 0 = gefunden)
python paperless_check_single.py --doc-id 12345
```

## MongoDB – nötig?

**Nein.** Die Mongo-Ablage ist eine reine Zusatzkopie (Collections `sessions`, `tops`,
`vorlagen`, `documents`); weder der Scraper noch die Paperless-Werkzeuge lesen daraus –
die Duplikaterkennung läuft über `checksums.json`. Sie ist standardmäßig deaktiviert.

Der Dienst `mongo` steht deshalb im Compose-Profil `mongo` und startet nicht mehr automatisch.
Wer ihn doch nutzen will:

```bash
# in config/runtime.yml: storage_mongo.enabled: true
docker compose --profile mongo up -d
```

## Bekannte Einschränkungen

- Keine Tests; Selektoren sind auf das SessionNet-Standardlayout abgestimmt.
- Sitzungs-IDs werden linear abgefragt – Bereich eng halten, um das RIS nicht unnötig zu belasten.
- `restart: unless-stopped` + `scraper.interval < 0` führt zu sofortigem Neustart; für Einmal-Läufe `docker compose run --rm` nutzen.
- `paperless_uploader.py`, `temp_patch_paperless.py` und `entrypoint.sh` sind Altlasten und werden nicht verwendet.

## Lizenz

Siehe [LICENSE](LICENSE).
