#!/bin/sh
set -eu

: "${S3_BUCKET:?S3_BUCKET must be set}"
# Space-separated SERVER@HH:MM entries, e.g. "2456@03:30 2556@11:00 2656@04:00"
# Times are in this container's TZ.
: "${SCHEDULE:?SCHEDULE must be set, e.g. 2456@03:30 2556@11:00}"

log() { echo "[$(date '+%F %T %Z')] $*"; }

backup_one() {
  s="$1"
  latest=$(ls -t /valheim/server$s/backups/*backup.tar.gz 2>/dev/null | head -1) || true
  if [ -z "${latest:-}" ]; then
    log "$s: no backups found"
    return
  fi
  key="s3://$S3_BUCKET/valheim/$(date +%Y)/$s/$(date +%F).tar.gz"
  if aws s3 cp "$latest" "$key" --only-show-errors; then
    log "$s -> $key ($(stat -c%s "$latest") bytes)"
  else
    log "$s: UPLOAD FAILED"
  fi
}

log "watching schedule: $SCHEDULE"

while true; do
  now=$(date +%H:%M)
  for entry in $SCHEDULE; do
    s=${entry%@*}
    t=${entry#*@}
    [ "$now" = "$t" ] || continue

    # Don't repeat within the same day if we tick twice in one minute.
    marker="/tmp/last-$s"
    stamp="$(date +%F)-$t"
    [ "$(cat "$marker" 2>/dev/null || true)" = "$stamp" ] && continue
    echo "$stamp" > "$marker"

    backup_one "$s"
  done
  sleep 30
done
