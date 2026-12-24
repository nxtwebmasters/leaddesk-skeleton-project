#!/usr/bin/env bash
set -euo pipefail

# Deploy Nxt Work Suite on an Ubuntu VM.
# Usage:
#   ./scripts/deploy.sh          # Production mode (pulls GHCR images via docker-compose.prod.yml)
#   ./scripts/deploy.sh --local  # Source build mode (builds ../leaddesk-* via docker-compose.yml)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

MODE="prod"
if [ "${1:-}" = "--local" ]; then
  MODE="local"
fi

if [ ! -f ".env" ]; then
  echo "ERROR: .env file not found in $PROJECT_DIR."
  echo "Copy .env.production.example (or .env.example for local) to .env and configure it first."
  exit 1
fi

if [ "$MODE" = "prod" ]; then
  if grep -q "CHANGE_ME_" .env; then
    echo "ERROR: .env still contains CHANGE_ME_ placeholder values. Please update them before deploying."
    exit 1
  fi

  echo "==> Pulling the configured production images..."
  docker compose -f docker-compose.prod.yml pull

  # ai_generated_code: migrations run on backend start, so an existing database is always backed up first
  if [ -n "$(docker compose -f docker-compose.prod.yml ps -q postgres)" ]; then
    bash "$SCRIPT_DIR/backup.sh"
  elif docker volume ls -q --filter "label=com.docker.compose.volume=postgres_data" | grep -q .; then
    echo "==> Starting the existing database for the pre-deploy backup..."
    docker compose -f docker-compose.prod.yml up -d --wait postgres
    bash "$SCRIPT_DIR/backup.sh"
  else
    echo "==> No existing database found; skipping the pre-deploy backup."
  fi

  echo "==> Starting Nxt Work Suite production stack..."
  docker compose -f docker-compose.prod.yml up -d --remove-orphans

  echo "==> Cleaning up unused images..."
  docker image prune -f

  echo "==> Container status:"
  docker compose -f docker-compose.prod.yml ps
else
  echo "==> Building and starting Nxt Work Suite local stack..."
  docker compose up -d --build --remove-orphans

  echo "==> Container status:"
  docker compose ps
fi
