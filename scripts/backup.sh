#!/usr/bin/env bash
set -euo pipefail

# ai_generated_code: Back up the Nxt Work Suite database and uploaded files.
# Usage:
#   ./scripts/backup.sh          # Production stack (docker-compose.prod.yml)
#   ./scripts/backup.sh --local  # Local stack (docker-compose.yml)
# Set BACKUP_DIR to change the destination and BACKUP_KEEP to change how many backups are kept.
# The .env file is not included. Keep ENCRYPTION_MASTER_KEY safe separately: without it, stored
# integration credentials in a restored database cannot be decrypted.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

COMPOSE_FILE="docker-compose.prod.yml"
if [ "${1:-}" = "--local" ]; then
  COMPOSE_FILE="docker-compose.yml"
fi

BACKUP_DIR="${BACKUP_DIR:-$PROJECT_DIR/backups}"
BACKUP_KEEP="${BACKUP_KEEP:-14}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TARGET="$BACKUP_DIR/$STAMP"
PARTIAL="$BACKUP_DIR/.partial-$STAMP"

umask 077
mkdir -p "$PARTIAL"
trap 'rm -rf "$PARTIAL"' EXIT

echo "==> Backing up database..."
docker compose -f "$COMPOSE_FILE" exec -T postgres \
  sh -c 'pg_dump -Fc -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$PARTIAL/database.dump"

echo "==> Verifying database archive..."
docker compose -f "$COMPOSE_FILE" exec -T postgres pg_restore --list < "$PARTIAL/database.dump" > /dev/null

echo "==> Backing up uploaded files..."
docker compose -f "$COMPOSE_FILE" run --rm --no-deps -T --entrypoint tar backend \
  -C /app/uploads -czf - . > "$PARTIAL/uploads.tar.gz"
tar -tzf "$PARTIAL/uploads.tar.gz" > /dev/null

(cd "$PARTIAL" && sha256sum database.dump uploads.tar.gz > SHA256SUMS)
mv "$PARTIAL" "$TARGET"

# Only complete, timestamped backups are pruned
find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*T[0-9]*Z' | sort -r \
  | tail -n +"$((BACKUP_KEEP + 1))" | while IFS= read -r old; do rm -rf "$old"; done

echo "==> Backup complete: $TARGET"
