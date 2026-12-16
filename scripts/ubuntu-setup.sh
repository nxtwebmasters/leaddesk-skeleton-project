#!/usr/bin/env bash
set -euo pipefail

# Bootstrap an Ubuntu 22.04/24.04 VM for Nxt Work Suite Docker deployment.
# Run as a sudo-capable user: bash scripts/ubuntu-setup.sh

echo "==> Updating apt packages and installing prerequisites..."
sudo apt-get update -y
sudo apt-get install -y ca-certificates curl gnupg lsb-release ufw

if ! command -v docker >/dev/null 2>&1; then
  echo "==> Installing Docker Engine & Docker Compose plugin..."
  sudo install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  sudo chmod a+r /etc/apt/keyrings/docker.gpg

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null

  sudo apt-get update -y
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
else
  echo "==> Docker is already installed: $(docker --version)"
fi

if ! groups "$USER" | grep -q '\bdocker\b'; then
  echo "==> Adding $USER to the docker group (re-login required for non-sudo docker)..."
  sudo usermod -aG docker "$USER"
fi

echo "==> Configuring UFW firewall (SSH, HTTP, HTTPS)..."
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw --force enable

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

if [ ! -f "$PROJECT_DIR/.env" ] && [ -f "$PROJECT_DIR/.env.production.example" ]; then
  cp "$PROJECT_DIR/.env.production.example" "$PROJECT_DIR/.env"
  echo "==> Created $PROJECT_DIR/.env from .env.production.example."
  echo "    IMPORTANT: Edit $PROJECT_DIR/.env and replace all CHANGE_ME_ values before deploying."
fi

echo "==> Ubuntu VM setup complete."
