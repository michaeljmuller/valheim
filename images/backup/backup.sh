#!/bin/sh
set -eu

# Works with any S3-compatible object store: AWS, Hetzner, Backblaze B2,
# Wasabi, Cloudflare R2, MinIO, Ceph. Set S3_ENDPOINT for anything but AWS.
: "${S3_BUCKET:?S3_BUCKET must be set}"
: "${S3_ACCESS_KEY:?S3_ACCESS_KEY must be set}"
: "${S3_SECRET_KEY:?S3_SECRET_KEY must be set}"
: "${SCHEDULE:?SCHEDULE must be set, e.g. 2456@03:30 2556@11:00}"

# The CLI reads these names; keep them internal so the compose file stays neutral.
export AWS_ACCESS_KEY_ID="$S3_ACCESS_KEY"
export AWS_SECRET_ACCESS_KEY="$S3_SECRET_KEY"
export AWS_DEFAULT_REGION="${S3_REGION:-us-east-1}"

# Empty for AWS, set for everyone else.
ENDPOINT=""
[ -n "${S3_ENDPOINT:-}" ] && ENDPOINT="--endpoint-url $S3_ENDPOINT"

PREFIX="${S3_PREFIX:-valheim}"

log() { echo "[$(date '+%F %T %Z')] $*"; }

backup_one() {
  s="$1"
  latest=$(ls -t /valheim/server$s/backups/*backup.tar.gz 2>/dev/null | head -1) || true
  if [ -z "${latest:-}" ]; then
    log "$s: no backups found"
    return
  fi
  key="s3://$S3_BUCKET/$PREFIX/$(date +%Y)/$s/$(date +%F).tar.gz"
  # shellcheck disable=SC2086
  if aws $ENDPOINT s3 cp "$latest" "$key" --only-show-errors; then
    log "$s -> $key ($(stat -c%s "$latest") bytes)"
  else
    log "$s: UPLOAD FAILED"
  fi
}

log "target: ${S3_ENDPOINT:-aws} bucket=$S3_BUCKET prefix=$PREFIX"

# Back everything up once at startup so a restart always leaves you current,
# rather than waiting until the next scheduled time.
log "startup: backing up all servers"
for entry in $SCHEDULE; do
  backup_one "${entry%@*}"
done

log "watching schedule: $SCHEDULE"

while true; do
  now=$(date +%H:%M)
  for entry in $SCHEDULE; do
    s=${entry%@*}
    t=${entry#*@}
    [ "$now" = "$t" ] || continue

    marker="/tmp/last-$s"
    stamp="$(date +%F)-$t"
    [ "$(cat "$marker" 2>/dev/null || true)" = "$stamp" ] && continue
    echo "$stamp" > "$marker"

    backup_one "$s"
  done
  sleep 30
done
