# AGENT.md – Hinweise für KI-Agenten (Claude, Copilot, …)

risextractor liest Sitzungen, Tagesordnungspunkte (TOPs) und Dokumente aus einem
**SessionNet**-Ratsinformationssystem (RIS), legt sie als JSON/PDF ab und lädt die
Dokumente optional nach **Paperless-ngx** hoch. Python 3.11, Betrieb als Docker-Container,
der per `update.sh` (aus cron o. ä.) je Lauf gestartet wird und danach endet.

## Aufbau

```
update.sh                   Aufruf für cron / Planer (flock-Sperre, Log update.log)
docker-compose.yml          Dienst "risextractor"; Code fest im Image, bindet nur ./config (ro) und ./output ein
config/runtime.yml.template Vorlage für config/runtime.yml (Doku aller Einstellungen)
config/runtime.yml          echte Einstellungen inkl. Paperless-Token – gitignored, NIE lesen/ausgeben
output/                     Ergebnisse (gitignored): session_<SID>.json, documents/, checksums.json
scraper/
  Dockerfile                Image inkl. Code (.dockerignore: nur *.py, defaults.yml, requirements.txt)
  scraper.py                Hauptprogramm; genau EIN Durchlauf je Aufruf; CLI: --sessions START END, --recent [ZURÜCK:VORAUS]
  scraper_config.py         lädt defaults.yml + ../config/runtime.yml (relativ zum CWD!), merged rekursiv
  defaults.yml              Standardwerte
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

Sitzungsbereich: `--sessions` > `--recent` (höchste ID aus `output/session_*.json` − ZURÜCK bis + VORAUS)
> `ranges.sessions` aus der Config. Für jede Sitzungs-ID `sid`:
1. `si0050.asp?__ksinr=<sid>` laden; Überschrift „SessionNet Fehlermeldung“ ⇒ überspringen.
2. TOP-Liste `si0057.asp?__ksinr=<sid>` (CSS `.smc-t-r-l`, `.tofnum`, `.tolink`), je TOP die
   Vorlagenseite (`__kvonr`) laden und `getfile.asp`-Links sammeln.
3. Dokumente der Sitzung + TOPs zusammenführen (dedupliziert nach `id`), herunterladen nach
   `<storage_json.output_dir>/<scraper.output_dir>/<SID4>_<JJJJMMTT>/`, je Datei eine Metadaten-`.json`.
4. Paperless: SHA-256 → nur hochladen, wenn neu/geändert/zuletzt fehlgeschlagen; Status in `checksums.json`.
5. `dispatch("store_session", …)` an alle Storages. Am Ende Zähler loggen.

Es gibt bewusst keinen eingebauten Dauerbetrieb/Intervall: jeder Aufruf ist ein Lauf, Exitcode 0/1.
Regelmäßigkeit kommt nur von außen (`update.sh` + Aufgabenplanung). Nicht wieder einbauen.

## Wichtige Eigenheiten

- **Arbeitsverzeichnis** ist `scraper/` (lokal) bzw. `/app/scraper` (Container). Alle Pfade in der Config sind
  relativ dazu; `../output` ist in beiden Fällen `<Projekt>/output`.
- `scraper.output_dir` ist **relativ zu** `storage_json.output_dir`; `checksums.json` liegt in `storage_json.output_dir`.
- `ranges.sessions.end` ist exklusiv.
- `--recent` braucht `storage_json.enabled: true` (liest die `session_*.json`).
- Paperless-Custom-Fields werden über ihren **Namen** gefunden: `sitzungsname`, `top`, `dokumentenname`
  (Werte ≤ 128 Zeichen). `dokumentenname` beginnt mit der RIS-Dokument-ID – darauf bauen die Prüfskripte auf.
- MongoDB wurde entfernt (wurde nie gelesen). Nicht wieder einführen ohne Rückfrage.
- Code ist fest im Image (kein Volume auf `scraper/`, nicht wieder einführen). `update.sh` baut vor jedem Lauf
  (`docker compose build -q`). Neue Dateien, die im Container gebraucht werden ⇒ `.dockerignore`/`COPY` prüfen.
- `update.sh` läuft unter Linux: LF-Zeilenenden (`.gitattributes`), Bash, kein GNU-Spezialkram außer `flock`.
- Konfigurationsschlüssel neu/geändert ⇒ `scraper/defaults.yml` **und** `config/runtime.yml.template`
  (mit Kommentar) **und** README anpassen. Neue `update.sh`-Modi ⇒ Kopfkommentar + README-Tabelle.

## Regeln

- Keine Zugangsdaten ins Repo: `config/runtime.yml`, `.env`, `scraper/runtime.yml` sind gitignored.
  Inhalte nicht ausgeben; zum Nachsehen nur Schlüssel mit maskierten Werten anzeigen.
- Keine persönlichen Adressen/Hostnamen ins Repo; Beispiele generisch halten.
- Heruntergeladene Daten (`output/`, `scraper/documents/`) nicht einchecken.
- Das RIS ist ein fremder Produktivserver: Testläufe mit `--sessions` auf wenige IDs begrenzen, keine
  parallelen Requests einbauen.
- Paperless-Uploads sind nach außen wirksam – zum Testen `paperless.enabled: false` in einer Test-Config,
  Prüfskripte zuerst mit `--dry-run`.
- Commits: kleine, beschreibende Commits; Branch `main`, Remote `origin` = github.com/GPSHansl/risextractor.

## Prüfen

Es gibt keine Tests. Mindestens:
```
cd scraper && python scraper.py --help
docker compose build && docker compose run --rm risextractor --help
bash -n update.sh
```
