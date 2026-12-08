# AGENT.md – Hinweise für KI-Agenten (Claude, Copilot, …)

risextractor liest Sitzungen, Tagesordnungspunkte (TOPs) und Dokumente aus einem
**SessionNet**-Ratsinformationssystem (RIS), legt sie als JSON/PDF ab und lädt die
Dokumente optional nach **Paperless-ngx** hoch. Python 3.11, Betrieb als Docker-Container,
der per `update.sh` (aus cron o. ä.) je Lauf gestartet wird und danach endet.

## Aufbau

```
update.sh                   Aufruf für cron / Planer (flock-Sperre, Log update.log)
docker-compose.yml          Dienst "risextractor"; Image ghcr.io/gpshansl/risextractor:${RIS_IMAGE_TAG}, build ./scraper;
                            Env aus .env, Volume RIS_DATA_DIR -> /data
.github/workflows/docker.yml baut amd64+arm64 und veröffentlicht nach ghcr.io (main -> latest, v*-Tags -> Version)
.env.example                Vorlage + Doku aller Einstellungen (Umgebungsvariablen)
.env                        echte Einstellungen inkl. PL_TOKEN – gitignored, NIE lesen/ausgeben
output/                     Ergebnisse (gitignored): session_<SID>.json, documents/, checksums.json
scraper/
  Dockerfile                Image inkl. Code nach /app (.dockerignore: nur *.py, requirements.txt), ENV RIS_OUTPUT_DIR=/data
  scraper.py                Hauptprogramm; genau EIN Durchlauf je Aufruf; CLI: (ohne) regelmäßig, --recent TAGE:NUMMERN, --all, --sessions START END
  scraper_config.py         baut das Config-Dict aus Umgebungsvariablen (lokal zusätzlich <Projekt>/.env)
  url_helpers.py            fetch() (GET, None bei Fehler), extract_param()
  storage_base.py           dispatch(method, ...) an alle aktiven Storages
  storage_init.py           baut Storages aus Config (derzeit nur JSON)
  storage_json.py           schreibt session_<SID>.json
  paperless_uploader_new.py AKTIVER Uploader (Prüfsummen, Status ok/error, Custom Fields)
  paperless_uploader.py     alter Uploader – nicht mehr importiert
  paperless_recheck.py      CLI: checksums.json gegen Paperless prüfen, Fehlende nachladen (--dry-run, --filter-status)
  paperless_check_single.py CLI: einzelne RIS-Dokument-ID in Paperless suchen (--doc-id)
  temp_patch_paperless.py   Einmal-Patchskript (Altlast)
  getHttpHeaders.ps1        Hilfsskript zum Ansehen von HTTP-Headern
  documents/                alte Downloads aus früherer Ablage (gitignored)
```

## Ablauf eines Durchlaufs

Sitzungsbereich (`plan_start` + `run`): `--sessions` = fester Bereich. Sonst Start = kleinste SID aus
`output/session_*.json` mit `sidat` ≥ heute − RIS_RECENT_DAYS (sonst höchste+1; `--all` bzw. ohne Bestand: 1),
offenes Ende: Schluss bei höchste gefundene SID + RIS_LOOKAHEAD (wächst im Lauf mit). Ohne jede bekannte
Sitzung Abbruch nach 20 × RIS_LOOKAHEAD Nummern (`SEARCH_FACTOR`), Log „ABBRUCH“, Exitcode 2.
Für jede Sitzungs-ID `sid`:
1. `si0050.asp?__ksinr=<sid>` laden; Überschrift „SessionNet Fehlermeldung“ ⇒ überspringen.
2. TOP-Liste `si0057.asp?__ksinr=<sid>` (CSS `.smc-t-r-l`, `.tofnum`, `.tolink`), je TOP die
   Vorlagenseite (`__kvonr`) laden und `getfile.asp`-Links sammeln.
3. Dokumente der Sitzung + TOPs zusammenführen (dedupliziert nach `id`), herunterladen nach
   `<RIS_OUTPUT_DIR>/documents/<SID4>_<JJJJMMTT>/`, je Datei eine Metadaten-`.json`.
4. Paperless: SHA-256 → nur hochladen, wenn neu/geändert/zuletzt fehlgeschlagen; Status in `checksums.json`.
5. `dispatch("store_session", …)` an alle Storages. Am Ende Zähler loggen.

Es gibt bewusst keinen eingebauten Dauerbetrieb/Intervall: jeder Aufruf ist ein Lauf, Exitcode 0/1/2.
Regelmäßigkeit kommt nur von außen (`update.sh` + Aufgabenplanung). Nicht wieder einbauen.

## Wichtige Eigenheiten

- **Konfiguration nur über Umgebungsvariablen** (keine YAML-Dateien mehr): `RIS_BASE_URL` (Pflicht),
  `RIS_RECENT_DAYS`, `RIS_LOOKAHEAD`, `RIS_REQUEST_TIMEOUT`, `RIS_OUTPUT_DIR`, `PL_URL`, `PL_TOKEN`; `RIS_DATA_DIR`,
  `RIS_IMAGE_TAG` nur für docker-compose, `RIS_BUILD` nur für update.sh. `scraper_config.load_config()` liefert intern weiter das alte Dict
  (`ris`, `recent`, `scraper`, `storage_json`, `paperless`), damit der übrige Code unverändert bleibt.
- Paperless ist aktiv, sobald `PL_URL` und `PL_TOKEN` gesetzt sind.
- Ablageordner: Container fest `/data`; lokal Standard `../output` relativ zu `scraper/`. Darin feste Namen
  `documents/`, `checksums.json`, `session_<SID>.json` (`plan_start` liest diese).
- Keine festen Bereichsgrenzen mehr (`RIS_SESSION_START/END` entfernt) – nicht wieder einführen.
- Paperless-Custom-Fields werden über ihren **Namen** gefunden: `sitzungsname`, `top`, `dokumentenname`
  (Werte ≤ 128 Zeichen). `dokumentenname` beginnt mit der RIS-Dokument-ID – darauf bauen die Prüfskripte auf.
- MongoDB wurde entfernt (wurde nie gelesen). Nicht wieder einführen ohne Rückfrage.
- Code ist fest im Image (kein Volume auf `scraper/`, nicht wieder einführen). `update.sh` holt vor jedem Lauf
  das Image (`docker compose pull`, Fallback: vorhandenes Image) oder baut mit `RIS_BUILD=1` selbst.
  `docker-compose.yml`, `update.sh` und `.env.example` müssen ohne den restlichen Code funktionieren
  (Einrichtung per Download dieser drei Dateien). Neue Dateien, die im Container gebraucht werden ⇒ `.dockerignore`/`COPY` prüfen.
- `update.sh` läuft unter Linux: LF-Zeilenenden (`.gitattributes`), Bash, kein GNU-Spezialkram außer `flock`.
- Variable neu/geändert ⇒ `scraper_config.py` **und** `docker-compose.yml` (environment) **und**
  `.env.example` (mit Kommentar) **und** README-Tabelle anpassen. Neue `update.sh`-Modi ⇒ Kopfkommentar + README-Tabelle.

## Regeln

- Keine Zugangsdaten ins Repo: `.env`, `.env.*` (außer `.env.example`), `config/`, `scraper/runtime.yml` sind gitignored.
  Inhalte nicht ausgeben; zum Nachsehen nur Schlüssel mit maskierten Werten anzeigen.
- Keine persönlichen Adressen/Hostnamen ins Repo; Beispiele generisch halten.
- Heruntergeladene Daten (`output/`, `scraper/documents/`) nicht einchecken.
- Das RIS ist ein fremder Produktivserver: Testläufe mit `--sessions` auf wenige IDs begrenzen, keine
  parallelen Requests einbauen.
- Paperless-Uploads sind nach außen wirksam – zum Testen `PL_TOKEN` leer lassen (eigene Test-`.env`),
  Prüfskripte zuerst mit `--dry-run`.
- Commits: kleine, beschreibende Commits; Branch `main`, Remote `origin` = github.com/GPSHansl/risextractor.

## Prüfen

Es gibt keine Tests. Mindestens:
```
cd scraper && python scraper.py --help
RIS_BUILD=1 bash update.sh 549 550   # mit Test-.env ohne PL_TOKEN
docker compose build && docker compose run --rm risextractor --help
bash -n update.sh
```
