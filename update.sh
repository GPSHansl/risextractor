#!/bin/bash
# Regelmäßige Aktualisierung von risextractor – für cron, systemd-Timer o. ä.
# (als Benutzer mit Docker-Rechten), z. B.:
#   30 5 * * *  bash /pfad/zu/risextractor/update.sh
#
# Aufrufe:
#   update.sh                Sitzungen der letzten RIS_RECENT_DAYS Tage erneut prüfen, dann weiter
#                            bis RIS_LOOKAHEAD Nummern über die höchste gefundene Sitzung (.env);
#                            ohne Bestand: Suche ab Nummer 1 (Erstbefüllung)
#   update.sh 30:50          dito mit eigenen Werten TAGE:NUMMERN
#   update.sh voll           alles ab Nummer 1 erneut prüfen, Ende wie oben
#   update.sh 540 560        Sitzungs-IDs 540 <= ID < 560
#   update.sh recheck        fehlgeschlagene Paperless-Uploads prüfen und nachladen
set -u
cd "$(dirname "$0")" || exit 1
LOG="$(pwd)/update.log"
export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"

if docker compose version >/dev/null 2>&1; then DC="docker compose"; else DC="docker-compose"; fi

if [ ! -f .env ]; then
  echo "$(date '+%F %T') .env fehlt (Vorlage: .env.example)" >> "$LOG"
  exit 1
fi

BUILD="${RIS_BUILD:-}"
if [ -z "$BUILD" ] && grep -q '^RIS_BUILD=1' .env; then BUILD=1; fi

ENTRY=()
case "${1:-}" in
  "")       ARGS=() ;;
  voll)     ARGS=(--all) ;;
  recheck)  ENTRY=(--entrypoint python); ARGS=(/app/paperless_recheck.py --filter-status error) ;;
  *:*)      ARGS=(--recent "$1") ;;
  *)        ARGS=(--sessions "$1" "${2:?Ende-ID fehlt, z. B. update.sh 540 560}") ;;
esac

# nie zwei Läufe gleichzeitig (ein voller Lauf kann Stunden dauern)
if command -v flock >/dev/null 2>&1; then
  exec 9> /tmp/risextractor_update.lock
  if ! flock -n 9; then
    echo "$(date '+%F %T') vorheriger Lauf aktiv – übersprungen" >> "$LOG"
    exit 0
  fi
else
  echo "$(date '+%F %T') Hinweis: flock fehlt – keine Sperre gegen parallele Läufe" >> "$LOG"
fi

{
  echo "===== $(date '+%F %T') start: ${ARGS[*]}"
  # Image aktualisieren: Standard = fertiges Image von ghcr.io holen;
  # RIS_BUILD=1 (in .env oder Umgebung) = aus dem geklonten Code selbst bauen.
  if [ "$BUILD" = 1 ] && [ ! -f scraper/Dockerfile ]; then
    echo "Hinweis: RIS_BUILD=1, aber ./scraper fehlt (kein geklontes Repo) – lade stattdessen das fertige Image"
    BUILD=0
  fi
  if [ "$BUILD" = 1 ]; then
    $DC build -q risextractor
    prep=$?
  else
    $DC pull -q risextractor
    prep=$?
    # ohne Netz o. ä. mit dem vorhandenen Image weiterarbeiten
    if [ $prep -ne 0 ] && docker image inspect "$($DC config --images 2>/dev/null | head -n1)" >/dev/null 2>&1; then
      echo "Hinweis: pull fehlgeschlagen – vorhandenes Image wird verwendet"
      prep=0
    fi
  fi
  if [ $prep -eq 0 ]; then
    $DC run --rm "${ENTRY[@]}" risextractor "${ARGS[@]}"
    rc=$?
  else
    rc=$prep
    echo "Image oder Konfiguration (.env) fehlerhaft – Lauf abgebrochen"
  fi
  echo "===== $(date '+%F %T') ende (rc=$rc)"
} >> "$LOG" 2>&1

# Log klein halten (letzte 5000 Zeilen)
tail -n 5000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
exit ${rc:-1}
