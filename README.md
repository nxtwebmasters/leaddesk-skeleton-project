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

The backend entrypoint applies pending Prisma migrations and seeds on startup. A local database created before 1.0.0 needs the one-time step in [Upgrading to 1.0.0](#upgrading-to-100) (use `docker-compose.yml` and `--local`).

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

`deploy.sh` backs up an existing production database and its uploads to `backups/` before starting new images.

### Upgrading to 1.0.0
Releases before 1.0.0 created the database without migration history. Run this once per existing database, after pulling the 1.0.0 images and before starting them:
```bash
./scripts/backup.sh
docker compose -f docker-compose.prod.yml stop backend
docker compose -f docker-compose.prod.yml run --rm --entrypoint ./baseline-existing-db.sh backend
./scripts/deploy.sh
```
The step compares the live schema with the baseline and stops without changes if they differ. New installations do not need it.

### Backup and restore
```bash
./scripts/backup.sh
./scripts/restore.sh backups/<timestamp> --yes
```
Copy backups off the VM, and store `.env` separately and securely. A restored database needs the same `ENCRYPTION_MASTER_KEY` to read saved integration credentials. To roll back a release, restore the backup taken before it and set `IMAGE_TAG` to the previous release.

### Maintenance scripts
Run them in the backend container, for example `docker exec leaddesk-backend node dist/scripts/report-unassigned-records.js`:
- `report-unassigned-records.js`: lists follow-ups and decisions that belong to no organization. Read-only.
- `remove-duplicate-calendar-events.js`: lists events that earlier versions added more than once to connected calendars. Add `--apply` to delete the extra copies.
- `rotate-encryption-key.js`: follow the steps in [SAAS_ENABLEMENT.md](SAAS_ENABLEMENT.md#replacing-the-encryption-key).

---

## 3. GitHub Actions CI/CD

Both `leaddesk-backend` and `leaddesk-frontend` include `.github/workflows/ci-cd.yml`:
1. **Build & Verify** on pushes and pull requests to `main`, and on release tags.
2. **Build & Push** multi-stage Docker images to `ghcr.io/nxtwebmasters/leaddesk-backend` and `ghcr.io/nxtwebmasters/leaddesk-frontend`. A tag such as `1.0.0` publishes that version; a push to `main` publishes `latest`.
3. **Auto-Deploy to Ubuntu VM** (opt-in) via SSH after image push. It writes `BACKEND_IMAGE_TAG` or `FRONTEND_IMAGE_TAG` to `.env` on the VM, and these take precedence over `IMAGE_TAG`. Remove them to go back to a release set in `IMAGE_TAG`.

### Enabling Auto-Deploy on `leaddesk-backend` and `leaddesk-frontend`
In each repository's **Settings → Secrets and variables → Actions**:

**Variables:**
- `ENABLE_AUTO_DEPLOY`: `true`

**Secrets:**
- `VM_HOST`: Ubuntu VM IP or hostname
- `VM_USER`: SSH username (e.g. `ubuntu`)
- `VM_SSH_KEY`: Private SSH key for the VM user
- `VM_PORT`: SSH port (optional, defaults to `22`)
