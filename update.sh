#!/bin/bash
# Regelmäßige Aktualisierung von risextractor – für cron, systemd-Timer o. ä.
# (als Benutzer mit Docker-Rechten), z. B.:
#   30 5 * * *  bash /pfad/zu/risextractor/update.sh
#
# Aufrufe:
#   update.sh                nur rund um die zuletzt gespeicherte Sitzung (20 zurück, 30 voraus)
#   update.sh 40:60          dito mit eigenem Fenster ZURUECK:VORAUS
#   update.sh voll           kompletter Bereich RIS_SESSION_START..RIS_SESSION_END (.env)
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

ENTRY=()
case "${1:-}" in
  "")       ARGS=(--recent) ;;
  voll)     ARGS=() ;;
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
  # Code ist fest im Image: bei Änderungen (z. B. nach git pull) neu bauen,
  # sonst greift der Cache und das dauert nur Sekunden.
  if $DC build -q risextractor; then
    $DC run --rm "${ENTRY[@]}" risextractor "${ARGS[@]}"
    rc=$?
  else
    rc=$?
    echo "Build oder Konfiguration (.env) fehlerhaft – Lauf abgebrochen"
  fi
  echo "===== $(date '+%F %T') ende (rc=$rc)"
} >> "$LOG" 2>&1

# Log klein halten (letzte 5000 Zeilen)
tail -n 5000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
exit ${rc:-1}
