<p align="center"><img src="assets/logo.svg" alt="risextractor" width="760"></p>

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
`output/` ist der Host-Ordner aus `RIS_DATA_DIR` (Standard `./output`), im Container `/data`.

## Docker

Voraussetzung: Docker mit Compose-Plugin (`docker compose`) oder `docker-compose`, Bash.

### Image

Das Image wird von GitHub Actions gebaut und in der GitHub Container Registry veröffentlicht:

```
ghcr.io/gpshansl/risextractor
```

| Tag | Inhalt |
|---|---|
| `latest` | aktueller Stand von `main` |
| `1.2.0`, `1.2` | feste Version (aus Git-Tag `v1.2.0`) |
| `sha-<commit>` | ein bestimmter Commit |

Plattformen: `linux/amd64` und `linux/arm64` (z. B. ARM-NAS, Raspberry Pi 4/5).

### Einrichtung (fertiges Image, ohne Quellcode)

Es werden nur drei Dateien gebraucht:

```bash
mkdir risextractor && cd risextractor
curl -fsSLO https://raw.githubusercontent.com/GPSHansl/risextractor/main/docker-compose.yml
curl -fsSLO https://raw.githubusercontent.com/GPSHansl/risextractor/main/update.sh
curl -fsSL  https://raw.githubusercontent.com/GPSHansl/risextractor/main/.env.example -o .env
# .env ausfüllen: mindestens RIS_BASE_URL, für Paperless PL_URL und PL_TOKEN;
# empfohlen: RIS_IMAGE_TAG=1.0.0 (feste Version statt latest)
mkdir -p output             # Ablageordner vorher anlegen (bzw. Pfad aus RIS_DATA_DIR)
bash update.sh              # erster Lauf = Erstbefüllung ab Nummer 1, danach regelmäßiges Update
```

> **Wichtig:** Den Ablageordner (Standard `./output`, sonst der Pfad aus `RIS_DATA_DIR`) **vor dem
> ersten Lauf anlegen.** Weder `update.sh` noch Docker legen ihn zuverlässig an – auf manchen
> Systemen (z. B. NAS) schlägt der Lauf sonst fehl.

`update.sh` holt vor jedem Lauf per `docker compose pull` das Image zum Tag aus `RIS_IMAGE_TAG`.
**Empfohlen ist eine feste Version, aktuell `RIS_IMAGE_TAG=1.0.0`:** Dann läuft nur eine bewusst
gewählte Version; für ein Update den Wert auf die neue Version ändern. Ohne Angabe gilt `latest`,
d. h. jeder neue Stand von `main` wird automatisch übernommen. Schlägt der Download fehl (z. B. kein
Netz), wird mit dem vorhandenen Image weitergearbeitet.

### Selbst bauen (geklontes Repo)

```bash
git clone https://github.com/GPSHansl/risextractor.git
cd risextractor
cp .env.example .env        # ausfüllen, zusätzlich RIS_BUILD=1
mkdir -p output             # Ablageordner vorher anlegen
bash update.sh
```

Mit `RIS_BUILD=1` (in `.env` oder als Umgebungsvariable) baut `update.sh` das Image vor jedem
Lauf aus `./scraper` (`docker compose build -q`) statt es herunterzuladen – nach einem `git pull`
läuft so automatisch der neue Code, ohne Änderungen greift der Build-Cache.
Manuell: `docker compose build`.

### Regelmäßig ausführen

Der Container läuft nur für die Dauer eines Laufs (`docker compose run --rm`); es gibt keinen
dauerhaft laufenden Dienst. Für regelmäßige Updates `update.sh` mit einem beliebigen Planer
aufrufen – cron, systemd-Timer oder die Aufgabenplanung des NAS – als Benutzer mit Docker-Rechten,
z. B. per crontab täglich 05:30:

```
30 5 * * *  bash /pfad/zu/risextractor/update.sh
```

Ausgaben stehen in `update.log` (auf 5000 Zeilen gekürzt). Eine `flock`-Sperre verhindert
überlappende Läufe; Paperless-Uploads geschehen im selben Lauf.

### update.sh

| Aufruf | Wirkung |
|---|---|
| `update.sh` | Sitzungen der letzten `RIS_RECENT_DAYS` Tage erneut prüfen (neue Dokumente, Protokolle), dann weiter bis `RIS_LOOKAHEAD` Nummern über die höchste gefundene Sitzung (neu angelegte Sitzungen); ohne Bestand Erstbefüllung ab Nummer 1 |
| `update.sh 30:50` | dito mit eigenen Werten `TAGE:NUMMERN` |
| `update.sh voll` | alles ab Nummer 1 erneut prüfen, Ende wie oben |
| `update.sh 540 560` | Sitzungs-IDs 540 ≤ ID < 560 |
| `update.sh recheck` | fehlgeschlagene Paperless-Uploads gegen Paperless prüfen und nachladen |

Der Code ist fest im Image; eingebunden wird nur der Ablageordner (`RIS_DATA_DIR` → `/data`),
Einstellungen kommen als Umgebungsvariablen aus `.env`.
Bei Einzelaufrufen per `docker compose run` vorher `docker compose pull` (bzw. `build`).

### Einzelaufrufe

```bash
docker compose run --rm risextractor --sessions 549 550
docker compose run --rm --entrypoint python risextractor /app/paperless_recheck.py --dry-run
docker compose run --rm --entrypoint python risextractor /app/paperless_check_single.py --doc-id 12345
```

## Sicherheit

`update.sh` ruft `docker` auf und läuft deshalb in der Regel als **root**. Ein normaler Benutzer mit
Docker-Rechten ist nicht wirklich sicherer: Wer Docker bedienen darf, kann einen Container mit dem
gesamten Host-Dateisystem starten und ist damit faktisch root.

Entscheidend ist daher, **wer die Dateien im Projektordner ändern darf**. Wer eine dieser Dateien
schreiben kann, bekommt beim nächsten Lauf root-Rechte auf dem Host:

| Datei | Missbrauch |
|---|---|
| `update.sh` | beliebige Befehle als root |
| `docker-compose.yml` | Container mit eingebundenem `/` oder privilegiert |
| `.env` | z. B. `RIS_DATA_DIR=/` (Host-Wurzel beschreibbar im Container); enthält außerdem den Paperless-Token |
| `scraper/` (nur mit `RIS_BUILD=1`) | eigener Code im Image |

Empfohlen (einmalig, im Projektordner):

```bash
sudo chown -R root:root .
sudo chmod 755 . output
sudo chmod 644 docker-compose.yml update.sh
sudo chmod 600 .env
```

Damit dürfen nur root das Skript, die Compose-Datei und die `.env` ändern; die `.env` darf nur root lesen.
Außerdem:

- **Freigaben prüfen:** Liegt der Projektordner in einer Netzwerkfreigabe (z. B. auf einem NAS), dürfen
  normale Benutzer und SMB-/NFS-Zugriffe dort höchstens lesen – Freigaberechte können die Dateirechte aushebeln.
- **Feste Image-Version:** Mit `RIS_IMAGE_TAG=1.0.0` statt `latest` läuft nur eine bewusst gewählte
  Version; bei `latest` wird jeder neue Stand von `main` automatisch übernommen.
- **Planer-Eintrag:** Nur das Skript per vollem Pfad aufrufen (`bash /pfad/zu/risextractor/update.sh`)
  und keine weiteren Befehle aus beschreibbaren Orten einbinden.
- Der Container selbst läuft als root (UID 0), bindet aber nur den Ablageordner ein, ist nicht
  privilegiert und öffnet keine Ports.

## Lokal ohne Docker

```bash
cd scraper
python -m venv .venv && . .venv/bin/activate     # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python scraper.py                      # wie update.sh
python scraper.py --all                # wie update.sh voll
```

Die `.env` im Projektordner wird automatisch gelesen (schon gesetzte Umgebungsvariablen haben
Vorrang). Ausgaben landen in `RIS_OUTPUT_DIR`, Standard `../output` relativ zu `scraper/`,
also `output/` im Projektordner – Skripte deshalb aus `scraper/` starten.

Jeder Aufruf ist genau ein Durchlauf; einen eingebauten Dauerbetrieb gibt es nicht.
Optionen von `scraper.py`: `--recent TAGE:NUMMERN` (statt `RIS_RECENT_DAYS` / `RIS_LOOKAHEAD`),
`--all` (ab Nummer 1), `--sessions START END` (fester Bereich).
Exitcodes: 0 = ok, 1 = Fehler, 2 = keine einzige Sitzung gefunden.

### Wie der Bereich bestimmt wird

- **Start:** kleinste gespeicherte Sitzung, deren Datum in den letzten `RIS_RECENT_DAYS` Tagen liegt
  (künftige Termine eingeschlossen); gibt es keine, direkt hinter der höchsten. Ohne Bestand: Nummer 1.
- **Ende:** offen – der Lauf endet, sobald `RIS_LOOKAHEAD` Nummern über der höchsten gefundenen Sitzung
  nichts Neues kam. Neu gefundene Sitzungen schieben das Ende während des Laufs weiter.
- **Abbruch:** Ist noch gar keine Sitzung bekannt, wird nach `20 × RIS_LOOKAHEAD` Nummern ohne Treffer
  abgebrochen (Log `ABBRUCH …`, Exitcode 2) – meist ist dann `RIS_BASE_URL` falsch.

## Konfiguration

Alles über Umgebungsvariablen, gesammelt in `.env` (nicht im Git, enthält den Token).
Vorlage mit Erklärungen: [`.env.example`](.env.example).

| Variable | Default | Bedeutung |
|---|---|---|
| `RIS_BASE_URL` | – (Pflicht) | Basis-URL des SessionNet (`/` am Ende wird ergänzt) |
| `RIS_RECENT_DAYS` | 60 | Sitzungen der letzten N Tage (und künftige) erneut prüfen |
| `RIS_LOOKAHEAD` | 100 | so viele Nummern über die höchste gefundene Sitzung hinaus suchen; ohne Bestand Abbruch nach 20 × N |
| `RIS_REQUEST_TIMEOUT` | 30 | HTTP-Timeout in Sekunden |
| `RIS_IMAGE_TAG` | `latest` | Image-Version von ghcr.io; **empfohlen `1.0.0`** (feste Version), sonst `latest` oder `1.0` |
| `RIS_BUILD` | 0 | `1` = Image aus `./scraper` selbst bauen statt herunterzuladen |
| `RIS_DATA_DIR` | `./output` | Host-Ordner für die Ergebnisse, im Container `/data` (nur docker-compose) |
| `RIS_OUTPUT_DIR` | `../output` (Container: `/data`) | Ablageordner aus Sicht des Programms – nur für lokale Läufe ändern |
| `PL_URL` | leer | Paperless-Adresse; leer = kein Upload |
| `PL_TOKEN` | leer | Paperless-API-Token (geheim); leer = kein Upload |

Feste Namen im Ablageordner: `documents/`, `checksums.json`, `session_<SID>.json`.

## Paperless-ngx

1. In Paperless einen Benutzer mit Upload-Recht anlegen und dessen API-Token in `PL_TOKEN` eintragen.
2. Drei benutzerdefinierte Felder vom Typ **Text** anlegen, Namen exakt so:
   - `sitzungsname` – Gremium, Sitzungsname, Überschrift
   - `top` – TOP-Nummer und -Titel
   - `dokumentenname` – RIS-Dokument-ID + Titel (Grundlage für die Duplikatsuche)
3. `PL_URL` setzen – der Upload ist aktiv, sobald `PL_URL` und `PL_TOKEN` gefüllt sind.
   Als Erstelldatum wird das Sitzungsdatum gesetzt.
4. `PL_URL` muss **aus dem Container** erreichbar sein: LAN-IP der NAS (`http://<ip>:8000`) oder –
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

## Neue Version veröffentlichen (Betreuer)

Der Workflow [`.github/workflows/docker.yml`](.github/workflows/docker.yml) baut bei jedem Push
auf `main` (`latest`, `sha-…`) und bei Versions-Tags; Pull Requests werden nur gebaut.

```bash
git tag v1.2.0
git push origin v1.2.0      # erzeugt die Image-Tags 1.2.0 und 1.2
```

Einmalig nach dem ersten Lauf: GitHub → Profil → Packages → `risextractor` → Package settings →
Change visibility → **Public**, damit das Image ohne Anmeldung geladen werden kann.

## Bekannte Einschränkungen

- Keine Tests; Selektoren sind auf das SessionNet-Standardlayout abgestimmt.
- Sitzungs-IDs werden linear abgefragt – Bereich eng halten, um das RIS nicht unnötig zu belasten.
- Ältere Sitzungen außerhalb von `RIS_RECENT_DAYS` werden nur bei `update.sh voll` erneut geprüft;
  nicht existierende Nummern kosten je einen Abruf.
- Die Erstbefüllung beginnt bei Nummer 1 und lädt damit das komplette Archiv des RIS.
- `paperless_uploader.py` und `temp_patch_paperless.py` sind Altlasten und werden nicht verwendet.

## Lizenz

Siehe [LICENSE](LICENSE).
