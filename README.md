# Nxt Work Suite — Deployment & Infrastructure Skeleton

This repository manages multi-container Docker orchestration, environment configurations, and deployment automation for **Nxt Work Suite**.

It orchestrates:
- **`postgres`**: PostgreSQL 15 database container with persistent data volume (`postgres_data`).
- **`backend`**: Node.js + Express + Prisma API service (`leaddesk-backend`).
- **`frontend`**: Angular 19+ PWA client served via Nginx (`leaddesk-frontend`).

---

## 1. Local Development (Source Build)

### Prerequisites
- Docker & Docker Compose v2+

### Setup & Run
```bash
cp .env.example .env
docker compose up -d --build
docker compose ps
```

The backend entrypoint automatically syncs the Prisma schema and seeds on startup.

To enable calendar OAuth, Web Push, tenant AI/SMTP, and toolchain webhooks, follow **[SAAS_ENABLEMENT.md](SAAS_ENABLEMENT.md)**. Deployment `.env` holds boot and platform secrets only. SMTP, Gemini, Google/Microsoft OAuth apps, and customer tokens belong in the tenant UI.

### Local Access Points
- **Frontend App:** http://localhost:4200
- **Backend Health:** http://localhost:4000/api/v1/health
- **PostgreSQL:** `localhost:5432`

---

## 2. Ubuntu VM Production Deployment

This repository includes `docker-compose.prod.yml` (pulling pre-built images from GitHub Container Registry `ghcr.io`) and helper scripts for Ubuntu 22.04 / 24.04 VMs.

### Step 1: Clone the skeleton repo on the Ubuntu VM
```bash
sudo mkdir -p /opt/leaddesk
sudo chown -R "$USER":"$USER" /opt/leaddesk
cd /opt/leaddesk
git clone https://github.com/nxtwebmasters/leaddesk-skeleton-project.git
cd leaddesk-skeleton-project
```

### Step 2: Bootstrap Docker, UFW, and `.env`
```bash
bash scripts/ubuntu-setup.sh
```
*(Log out and back in if this was the first time your user was added to the `docker` group.)*

### Step 3: Configure `.env`
Copy `.env.production.example` to `.env` if setup did not already do so. Edit `.env` and replace every `CHANGE_ME_` value. Full third-party key setup is in **[SAAS_ENABLEMENT.md](SAAS_ENABLEMENT.md)**.
```bash
# Generate strong 256-bit secrets:
openssl rand -hex 32
```
Set `APP_URL` and `CORS_ORIGIN` to your public domain or VM URL (e.g., `https://leaddesk.example.com`).

> **Note:** If you put a host reverse proxy (Nginx or Caddy) in front of the stack for HTTPS on ports 80/443, set `FRONTEND_PORT=8080` in `.env` and proxy traffic to `127.0.0.1:8080`.

### Step 4: Authenticate with GHCR (if packages are private)
```bash
echo "<GITHUB_PAT_WITH_READ_PACKAGES>" | docker login ghcr.io -u <github-username> --password-stdin
```

### Step 5: Deploy
```bash
chmod +x scripts/deploy.sh
./scripts/deploy.sh
```

To build from local sibling checkouts (`../leaddesk-backend` and `../leaddesk-frontend`) instead of pulling GHCR images:
```bash
./scripts/deploy.sh --local
```

---

## 3. GitHub Actions CI/CD

Both `leaddesk-backend` and `leaddesk-frontend` include `.github/workflows/ci-cd.yml`:
1. **Build & Verify** on pushes and pull requests to `main`.
2. **Build & Push** multi-stage Docker images to `ghcr.io/nxtwebmasters/leaddesk-backend` and `ghcr.io/nxtwebmasters/leaddesk-frontend` on pushes to `main`.
3. **Auto-Deploy to Ubuntu VM** (opt-in) via SSH after image push.

### Enabling Auto-Deploy on `leaddesk-backend` and `leaddesk-frontend`
In each repository's **Settings → Secrets and variables → Actions**:

**Variables:**
- `ENABLE_AUTO_DEPLOY`: `true`

**Secrets:**
- `VM_HOST`: Ubuntu VM IP or hostname
- `VM_USER`: SSH username (e.g. `ubuntu`)
- `VM_SSH_KEY`: Private SSH key for the VM user
- `VM_PORT`: SSH port (optional, defaults to `22`)
