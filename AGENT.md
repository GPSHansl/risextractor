# AGENT.md – Hinweise für KI-Agenten (Claude, Copilot, …)

risextractor liest Sitzungen, Tagesordnungspunkte (TOPs) und Dokumente aus einem
**SessionNet**-Ratsinformationssystem (RIS), legt sie als JSON/PDF ab und lädt die
Dokumente optional nach **Paperless-ngx** hoch. Python 3.11, läuft als Docker-Container.

## Aufbau

```
docker-compose.yml          Dienst "scraper" (+ optional "mongo", Profil "mongo")
config/runtime.yml.template Vorlage für config/runtime.yml (Doku aller Einstellungen)
config/runtime.yml          echte Einstellungen inkl. Paperless-Token – gitignored, NIE lesen/ausgeben
scraper/
  scraper.py                Hauptprogramm: Endlosschleife run() → sleep(interval)
  scraper_config.py         lädt defaults.yml + ../config/runtime.yml (relativ zum CWD!), merged rekursiv
  defaults.yml              Standardwerte
  url_helpers.py            fetch() (GET, None bei Fehler), extract_param()
  storage_base.py           dispatch(method, ...) an alle aktiven Storages
  storage_init.py           baut Storages aus Config (JSON; Mongo lazy importiert)
  storage_json.py           schreibt session_<SID>.json
  storage_mongo.py          optionale Mongo-Ablage (upsert)
  paperless_uploader_new.py AKTIVER Uploader (Prüfsummen, Status ok/error, Custom Fields)
  paperless_uploader.py     alter Uploader – nicht mehr importiert
  paperless_recheck.py      CLI: checksums.json gegen Paperless prüfen, Fehlende nachladen (--dry-run, --filter-status)
  paperless_check_single.py CLI: einzelne RIS-Dokument-ID in Paperless suchen (--doc-id)
  temp_patch_paperless.py   Einmal-Patchskript (Altlast)
  entrypoint.sh             Altlast, ruft nicht existierendes main.py auf – unbenutzt
  getHttpHeaders.ps1        Hilfsskript zum Ansehen von HTTP-Headern
```

## Ablauf eines Durchlaufs

Für jede Sitzungs-ID `sid` in `range(ranges.sessions.start, end)`:
1. `si0050.asp?__ksinr=<sid>` laden; Überschrift „SessionNet Fehlermeldung“ ⇒ überspringen.
2. TOP-Liste `si0057.asp?__ksinr=<sid>` (CSS `.smc-t-r-l`, `.tofnum`, `.tolink`), je TOP die
   Vorlagenseite (`__kvonr`) laden und `getfile.asp`-Links sammeln.
3. Dokumente der Sitzung + TOPs zusammenführen (dedupliziert nach `id`), herunterladen nach
   `<storage_json.output_dir>/<scraper.output_dir>/<SID4>_<JJJJMMTT>/`, je Datei eine Metadaten-`.json`.
4. Paperless: SHA-256 → nur hochladen, wenn neu/geändert/zuletzt fehlgeschlagen; Status in `checksums.json`.
5. `dispatch("store_session", …)` an alle Storages. Am Ende Zähler loggen.

## Wichtige Eigenheiten

- **Arbeitsverzeichnis:** lokal immer aus `scraper/` starten (`python scraper.py`); im Container ist es `/app`
  und `/config/runtime.yml` ist gemountet.
- `scraper.output_dir` ist **relativ zu** `storage_json.output_dir`; `checksums.json` liegt in `storage_json.output_dir`.
- `ranges.sessions.end` ist exklusiv. `scraper.interval < 0` ⇒ ein Durchlauf, dann Ende.
- Paperless-Custom-Fields werden über ihren **Namen** gefunden: `sitzungsname`, `top`, `dokumentenname`
  (Werte ≤ 128 Zeichen). `dokumentenname` beginnt mit der RIS-Dokument-ID – darauf bauen die Prüfskripte auf.
- MongoDB ist **nicht nötig**: nichts liest daraus, `storage_mongo.enabled` ist standardmäßig `false`.
  `pymongo` wird nur importiert, wenn Mongo aktiviert ist.
- Konfigurationsschlüssel neu/geändert ⇒ `scraper/defaults.yml` **und** `config/runtime.yml.template`
  (mit Kommentar) **und** README anpassen.

## Regeln

- Keine Zugangsdaten ins Repo: `config/runtime.yml`, `.env`, `scraper/runtime.yml` sind gitignored.
  Inhalte nicht ausgeben; zum Nachsehen nur Schlüssel mit maskierten Werten anzeigen.
- Heruntergeladene Daten (`output/`, `scraper/documents/`) nicht einchecken.
- Das RIS ist ein fremder Produktivserver: Testläufe mit engem `ranges.sessions`-Bereich, keine
  parallelen Requests einbauen.
- Paperless-Uploads sind nach außen wirksam – Prüfskripte zuerst mit `--dry-run` ausführen.
- Commits: kleine, beschreibende Commits; Branch `main`, Remote `origin` = github.com/GPSHansl/risextractor.

## Prüfen

Es gibt keine Tests. Mindestens:
```
cd scraper && python -c "import scraper_config, storage_init, paperless_uploader_new"
docker build -t risextractor ./scraper
```
