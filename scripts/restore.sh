#!/usr/bin/env bash
set -euo pipefail

# ai_generated_code: Restore a backup created by backup.sh. This REPLACES the current database and uploads.
# Usage:
#   ./scripts/restore.sh backups/<timestamp> --yes           # Production stack
#   ./scripts/restore.sh backups/<timestamp> --yes --local   # Local stack

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

SOURCE="${1:-}"
CONFIRMED="false"
COMPOSE_FILE="docker-compose.prod.yml"
for arg in "${@:2}"; do
  case "$arg" in
    --yes) CONFIRMED="true" ;;
    --local) COMPOSE_FILE="docker-compose.yml" ;;
    *) echo "ERROR: unknown option $arg"; exit 1 ;;
  esac
done

if [ -z "$SOURCE" ] || [ ! -f "$SOURCE/database.dump" ] || [ ! -f "$SOURCE/uploads.tar.gz" ]; then
  echo "ERROR: pass a backup folder that contains database.dump and uploads.tar.gz."
  exit 1
fi
SOURCE="$(cd "$SOURCE" && pwd)"
cd "$PROJECT_DIR"

(cd "$SOURCE" && sha256sum -c SHA256SUMS)

if [ "$CONFIRMED" != "true" ]; then
  echo "ERROR: this replaces the current database and uploads. Re-run with --yes to continue."
  exit 1
fi

echo "==> Stopping backend..."
docker compose -f "$COMPOSE_FILE" stop backend

echo "==> Restoring database..."
docker compose -f "$COMPOSE_FILE" exec -T postgres sh -c \
  'dropdb --force --if-exists -U "$POSTGRES_USER" --maintenance-db=postgres "$POSTGRES_DB" && createdb -U "$POSTGRES_USER" --maintenance-db=postgres "$POSTGRES_DB"'
docker compose -f "$COMPOSE_FILE" exec -T postgres sh -c \
  'pg_restore --exit-on-error --no-owner -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$SOURCE/database.dump"

echo "==> Restoring uploaded files..."
docker compose -f "$COMPOSE_FILE" run --rm --no-deps -T --entrypoint sh backend -c \
  'find /app/uploads -mindepth 1 -delete && tar -C /app/uploads -xzf -' < "$SOURCE/uploads.tar.gz"

echo "==> Restore complete. Set IMAGE_TAG in .env to the release this backup came from, then run:"
echo "    docker compose -f $COMPOSE_FILE up -d"
