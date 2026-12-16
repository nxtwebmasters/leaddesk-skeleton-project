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

  echo "==> Pulling latest production images..."
  docker compose -f docker-compose.prod.yml pull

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
