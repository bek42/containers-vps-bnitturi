#!/usr/bin/env bash
# Nightly dump of the infisical database (in sl-db), via bharani's crontab.
# Install with `make install-cron`; run by hand with `make backup`.
# Secret values in the dump are encrypted with ENCRYPTION_KEY (infisical.env):
# a dump cannot be used without that key.
set -euo pipefail
umask 077

KEEP=14
DIR="$HOME/container-data/infisical/backups"
LOG="$DIR/backup.log"
mkdir -p "$DIR"; chmod 700 "$DIR"
log() { echo "$(date -u +%FT%TZ) $*" | tee -a "$LOG"; }

out="$DIR/infisical-$(date -u +%Y%m%dT%H%M%SZ).dump"
tmp="$out.partial"
trap 'rc=$?; rm -f "$tmp"; [ $rc -eq 0 ] || log "FAILED (exit $rc)"' EXIT

docker exec sl-db sh -c 'pg_dump -U "$POSTGRES_USER" -Fc infisical' > "$tmp"
# Only keep a dump that is readable and contains the secrets table.
toc=$(docker exec -i sl-db pg_restore -l < "$tmp")
grep -q 'TABLE DATA public secrets_v2 ' <<< "$toc"
mv "$tmp" "$out"

# Prune only after a good dump, so failures never eat the old copies.
ls -1t "$DIR"/infisical-*.dump | tail -n +$((KEEP + 1)) | xargs -r rm -f
log "ok: $out ($(du -h "$out" | cut -f1))"
