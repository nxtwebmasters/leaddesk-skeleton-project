# Nxt Work Suite — SaaS Enablement Guide

Follow this guide to put the required **platform** environment variables in place and to collect every **third-party key or ID** needed to fully enable the product.

Nxt Work Suite is multi-tenant. Deployment `.env` holds operator/platform boot secrets only. Each customer organization stores SMTP, AI keys, Google/Microsoft Calendar OAuth apps, and toolchain tokens in the app UI. Do not put those values into `.env`.

Public URLs below use `{APP_URL}`. In Docker, Nginx proxies `/api` and `/scim` from the frontend origin, so `{APP_URL}` is the browser URL of the app:

| Deployment | Typical `{APP_URL}` |
| :--- | :--- |
| Local Docker with `FRONTEND_PORT=4200` | `http://localhost:4200` |
| Local Docker with `FRONTEND_PORT=80` | `http://localhost` |
| Angular `ng serve` | `http://localhost:4200` (API still on `http://localhost:4000`) |
| Production HTTPS | `https://your-domain.example` |

When the UI is served by Docker on `{APP_URL}`, register callbacks against `{APP_URL}`, not port `4000`. Direct backend URLs such as `http://localhost:4000/...` are only for non-proxy local API testing.

---

## 1. Create the environment file

### Local Docker

```bash
cd leaddesk-skeleton-project
cp .env.example .env
```

On Windows PowerShell:

```powershell
Copy-Item .env.example .env
```

### Production Ubuntu VM

`scripts/ubuntu-setup.sh` copies `.env.production.example` to `.env` when `.env` is missing. Otherwise:

```bash
cp .env.production.example .env
```

Replace every `CHANGE_ME_` value before `./scripts/deploy.sh`. The deploy script refuses to continue while any `CHANGE_ME_` placeholder remains.

---

## 2. Generate platform secrets

Run these on the host. Paste the output into `.env`. Keep the values private.

### JWT, database, owner password, encryption key

```bash
openssl rand -hex 32
```

Use a **new** output for each of:

- `JWT_ACCESS_SECRET`
- `JWT_REFRESH_SECRET`
- `DB_PASSWORD` (production)
- `INITIAL_OWNER_PASSWORD` (production)
- `INITIAL_SUPER_ADMIN_PASSWORD` (production)
- `ENCRYPTION_MASTER_KEY` (must be 32+ characters; production will not start without it)

On Windows, if `openssl` is unavailable:

```powershell
$bytes = New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
-join ($bytes | ForEach-Object { '{0:x2}' -f $_ })
```

### Web Push VAPID keys

From `leaddesk-backend` after `npm install`:

```bash
npx web-push generate-vapid-keys
```

Copy:

- `Public Key` → `VAPID_PUBLIC_KEY`
- `Private Key` → `VAPID_PRIVATE_KEY`
- Set `VAPID_SUBJECT=mailto:you@your-domain.example`

Production refuses the built-in default VAPID private key. Local Compose now passes these values through to the backend.

### Encryption key warning

Set `ENCRYPTION_MASTER_KEY` **before** anyone saves tenant AI keys, SMTP passwords, integration tokens, or calendar OAuth tokens. Those values are encrypted at rest with this key. Do not simply replace it later: stored secrets would become unreadable. Follow the steps below instead.

### Replacing the encryption key

Do this after a leak or as part of regular rotation. Users cannot work while the backend is stopped.

1. Back up and stop the backend:

   ```bash
   ./scripts/backup.sh
   docker compose -f docker-compose.prod.yml stop backend
   ```

2. In `.env`, note the old `ENCRYPTION_MASTER_KEY` and set a new one.
3. Move the stored secrets to the new key. `read -rs` keeps the old key out of the shell history:

   ```bash
   read -rs PREVIOUS_ENCRYPTION_MASTER_KEY && export PREVIOUS_ENCRYPTION_MASTER_KEY
   docker compose -f docker-compose.prod.yml run --rm -e PREVIOUS_ENCRYPTION_MASTER_KEY \
     --entrypoint node backend dist/scripts/rotate-encryption-key.js
   unset PREVIOUS_ENCRYPTION_MASTER_KEY
   ```

   If a secret cannot be read, nothing is changed and the script lists it. Values saved before an encryption key was set used `JWT_ACCESS_SECRET`; if that changes too, pass the old one as `PREVIOUS_JWT_ACCESS_SECRET` in the same way. Add `--skip-unreadable` only if you will enter the listed secrets again in the app.

4. Run `./scripts/deploy.sh`.

Compliance exports created before the change can no longer be opened; create them again. Backups made before the change still need the old key.

### Replacing the other secrets

- `JWT_ACCESS_SECRET` and `JWT_REFRESH_SECRET`: change them in `.env` and restart the backend. Everyone must sign in again. Read step 3 above before changing `JWT_ACCESS_SECRET`.
- `DB_PASSWORD`: PostgreSQL keeps the old password in its data volume. Change it there first with `ALTER USER`, then change `.env`.
- Owner and super admin passwords: change them in the app. The `.env` values are for the first start.
- VAPID keys: after a change, users must allow browser notifications again.

---

## 3. Platform vs tenant checklist

### A. Platform `.env` (you, the SaaS operator)

Required to boot production:

- `NODE_ENV=production`
- `APP_URL`, `CORS_ORIGIN`
- `DB_PASSWORD`, `DB_NAME`
- `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`
- `INITIAL_OWNER_EMAIL`, `INITIAL_OWNER_PASSWORD`
- `INITIAL_SUPER_ADMIN_EMAIL`, `INITIAL_SUPER_ADMIN_PASSWORD`
- `ENCRYPTION_MASTER_KEY`
- `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT`

- `IMAGE_TAG`: the release to run, for example `1.0.0`

Security and network settings with safe defaults:

| Env var | Default | Change it when |
| :--- | :--- | :--- |
| `REQUIRE_EMAIL_VERIFICATION` | `true` | Set `false` only if the platform cannot send email. New accounts must otherwise confirm their address |
| `TRUST_PROXY_HOPS` | `1` | Set `2` when a load balancer, CDN or host proxy sits in front of the bundled Nginx |
| `ALLOW_PRIVATE_URLS` | `false` | Set `true` if Jira, Git, AI or webhook servers use private network addresses |
| `INTAKE_ALLOW_PRIVATE_HOSTS` | `false` | Same, for intake connectors only |
| `DB_MEMORY_LIMIT`, `BACKEND_MEMORY_LIMIT`, `FRONTEND_MEMORY_LIMIT` | `2g`, `1536m`, `256m` | Adjust to the size of the VM |

Required only for the matching feature:

| Feature | Env vars | Third-party source |
| :--- | :--- | :--- |
| Browser extension in production | `ALLOWED_EXTENSION_IDS` | Chrome/Edge extension ID |
| Optional object storage | `STORAGE_DRIVER=minio` plus MinIO endpoint/bucket/keys | Self-hosted MinIO |
| Pull private GHCR images | `GHCR_OWNER` plus `docker login ghcr.io` | GitHub PAT with `read:packages` |

The app boots without Google/Microsoft OAuth, SMTP, or Gemini. Calendar connect, email, and AI stay off until each tenant saves those keys in the UI.

### B. Tenant UI (each customer / organization admin)

| Feature | Where to enter the key/ID |
| :--- | :--- |
| Gemini / OpenAI / Anthropic / Groq / custom AI | `/settings/ai` |
| Organization SMTP | `/settings/email` |
| Google / Microsoft Calendar OAuth apps | `/settings/calendar-sync` |
| GitHub, GitLab, Bitbucket, Jira, Linear, ClickUp, Slack, Teams, OpsTool, Generic REST | `/settings/integrations` |
| Connect Google or Microsoft calendar | `/settings/calendar-sync` (after the org OAuth apps are saved) |
| SAML SSO and SCIM | `/settings/sso` |
| Personal Slack/Teams/ntfy/Telegram/Discord/Web Push | `/settings/notifications` |
| Browser extension token | `/settings/extensions` |

GitHub, Jira, Linear, Slack, SMTP, AI, and Calendar OAuth apps are **tenant credentials**, not deployment environment variables.

---

## 4. Google Calendar OAuth (tenant)

Each organization admin creates a Google Cloud OAuth app and saves the client ID/secret at `/settings/calendar-sync`. End users then click **Connect Google**.

1. Open [Google Cloud Console](https://console.cloud.google.com/) and create or select a project.
2. Enable **Google Calendar API**.
3. Configure the **OAuth consent screen**:
   - User type: External for a public SaaS, Internal if only your Workspace will use it.
   - App name, support email, developer contact.
   - Scopes: `https://www.googleapis.com/auth/calendar` and `https://www.googleapis.com/auth/userinfo.email`.
   - Add test users while the app is in Testing.
4. Create credentials → **OAuth client ID** → Application type **Web application**.
5. Authorized redirect URI (must match exactly):

```text
{APP_URL}/api/v1/calendar/oauth/callback/google
```

Examples:

```text
http://localhost/api/v1/calendar/oauth/callback/google
http://localhost:4200/api/v1/calendar/oauth/callback/google
https://leaddesk.example.com/api/v1/calendar/oauth/callback/google
```

6. Sign in as an org admin, open `/settings/calendar-sync`, paste the client ID and client secret, and save.
7. Users click **Connect Google**. After consent, Google redirects to the backend callback, then the app returns to `/settings/calendar-sync?connected=GOOGLE`.

---

## 5. Microsoft 365 Calendar OAuth (tenant)

1. Open [Microsoft Entra admin center](https://entra.microsoft.com/) → **App registrations** → **New registration**.
2. Supported account types for a multi-tenant SaaS: **Accounts in any organizational directory and personal Microsoft accounts**.
3. Redirect URI type **Web**:

```text
{APP_URL}/api/v1/calendar/oauth/callback/microsoft
```

4. After creation, copy **Application (client) ID**.
5. **Certificates & secrets** → **New client secret**. Copy the secret **Value** immediately.
6. **API permissions** → Microsoft Graph → Delegated:
   - `offline_access`
   - `Calendars.ReadWrite`
   - `User.Read`
7. Grant admin consent if your tenant requires it.
8. Sign in as an org admin, open `/settings/calendar-sync`, paste the client ID, client secret, and tenant ID, then save.
9. Users connect from the same page.

Use Microsoft tenant ID `common` so any Microsoft 365 directory can connect. Use a specific tenant GUID only if this organization is private to one directory.

ICS import and the private iCal feed on the same page still work without these OAuth apps.

---

## 6. AI providers

Each organization admin should:

1. Open `/settings/ai`.
2. Choose Gemini, OpenAI, Anthropic, Groq, or Custom.
3. Paste that tenant’s API key. For Custom, also set the base URL.
4. Click **Test Connection**, then **Save**.

Where tenants get keys:

- Gemini: [Google AI Studio](https://aistudio.google.com/apikey)
- OpenAI: [platform.openai.com/api-keys](https://platform.openai.com/api-keys)
- Anthropic: [console.anthropic.com](https://console.anthropic.com/)
- Groq: [console.groq.com/keys](https://console.groq.com/keys)

---

## 7. Email / SMTP

Organization admins open `/settings/email`, pick a preset, save credentials, and send a test message. Email stays off until a tenant (or a system-default organization SMTP row) is saved.

Common presets already in the product:

| Preset | Typical host | What the tenant needs |
| :--- | :--- | :--- |
| Gmail | `smtp.gmail.com` | Google account + App Password |
| Outlook 365 | `smtp.office365.com` | Mailbox username/password or app password |
| SendGrid | `smtp.sendgrid.net` | API key as SMTP password, user `apikey` |
| Resend | `smtp.resend.com` | Resend API key |
| Amazon SES | region SMTP endpoint | SES SMTP username/password |
| Mailgun | `smtp.mailgun.org` | Mailgun SMTP credentials |
| Postmark | `smtp.postmarkapp.com` | Postmark server token |

Users can also set a personal SMTP override under `/settings/notifications`.

---

## 8. Toolchain integrations (tenant keys)

Open `/settings/integrations`, create the provider, then copy:

- **Inbound Webhook URL**
- **Inbound Webhook Secret**

The secret is generated by Nxt Work Suite. Paste it into the third-party webhook screen. For production, the public webhook URL must be reachable from the internet at `{APP_URL}`.

Live URL pattern:

```text
{APP_URL}/api/v1/integrations/webhooks/<provider>/<integrationId>
```

`<provider>` is lowercase: `github`, `gitlab`, `bitbucket`, `jira`, `linear`, `slack`, `teams`, `clickup`, `generic_rest`, `opstool`.

### GitHub

1. Create a GitHub personal access token with `repo` (and `admin:repo_hook` if the token will manage webhooks). For org-wide sync add `read:org`.
2. In Nxt Work Suite, create a **GitHub** integration and paste the token.
3. Copy the inbound webhook URL and secret from the integration card.
4. GitHub repo or org → **Settings → Webhooks → Add webhook**:
   - Payload URL: the copied inbound URL
   - Content type: `application/json`
   - Secret: the copied inbound webhook secret
   - Events: Pull requests, Pull request reviews, and optionally Workflow runs / Check runs
5. Optional DORA/SARIF URLs, using the same integration ID:
   - `{APP_URL}/api/v1/engops/webhooks/deployment/<integrationId>`
   - `{APP_URL}/api/v1/engops/webhooks/incident/<integrationId>`
   - `{APP_URL}/api/v1/pr-reviews/webhooks/sarif/<integrationId>`

There is no `GITHUB_WEBHOOK_SECRET` deployment variable.

### GitLab

1. Create a GitLab personal access token with `api`.
2. Create a **GitLab** integration. For self-hosted GitLab, set the base API URL.
3. GitLab project → **Settings → Webhooks**:
   - URL: inbound webhook URL
   - Secret token: inbound webhook secret (`X-Gitlab-Token`)
   - Triggers: Merge request events, and pipeline events if you want CI signals

### Bitbucket

1. Create a Bitbucket App Password or access token. Username/email goes in the integration email field when required.
2. Create a **Bitbucket** integration.
3. Repo → **Webhook**:
   - URL: inbound webhook URL
   - Secret: inbound webhook secret
   - Events: pull request created/updated/approved/merged

### Jira Cloud

1. Create an API token at [id.atlassian.com](https://id.atlassian.com/manage-profile/security/api-tokens).
2. Create a **Jira** integration with:
   - API token
   - Atlassian account email
   - Base URL such as `https://your-domain.atlassian.net`
   - Optional JQL
3. Jira → **System → Webhooks** (or Jira admin webhook):
   - URL: inbound webhook URL
   - Secret: inbound webhook secret
   - Events: issue created, updated, deleted

### Linear

1. Linear → **Settings → API** → create a personal API key.
2. Create a **Linear** integration and set the team key (for example `ENG`).
3. Linear → **Settings → API → Webhooks**:
   - URL: inbound webhook URL
   - Secret: inbound webhook secret
   - Events: Issues, Comments as needed

### ClickUp

1. ClickUp → **Settings → Apps** → generate a personal API token.
2. Create a **ClickUp** integration, paste the token, and set list IDs if ClickUp is an intake source.
3. ClickUp webhook URL: inbound webhook URL. Send the secret as `X-Webhook-Secret` or ClickUp `X-Signature`.

### Slack

Slack is not a platform OAuth app in this product. Each org uses Slack app credentials stored on the integration.

1. [api.slack.com/apps](https://api.slack.com/apps) → **Create New App**.
2. **Incoming Webhooks** → activate → add a webhook to the target channel. Copy the webhook URL.
3. **Basic Information** → copy the **Signing Secret**.
4. Create a **Slack** integration in Nxt Work Suite:
   - Outbound webhook URL: the Slack incoming webhook URL
   - The inbound webhook secret field is the generated Nxt secret; replace/use the Slack **Signing Secret** so `X-Slack-Signature` verifies
5. Event / interactivity request URL:

```text
{APP_URL}/api/v1/integrations/webhooks/slack/<integrationId>
```

Interactive actions:

```text
{APP_URL}/api/v1/integrations/actions/slack
```

Users can also paste a personal Slack webhook under `/settings/notifications`.

### Microsoft Teams

1. In the Teams channel, create an Incoming Webhook (or Workflow webhook) and copy the URL.
2. Create a **Teams** integration and paste that outbound webhook URL.
3. For inbound capture, create a Teams **Outgoing Webhook**. Copy the security token Teams shows (base64 HMAC secret) into the integration webhook secret.
4. Outgoing webhook callback URL:

```text
{APP_URL}/api/v1/integrations/webhooks/teams/<integrationId>
```

Interactive actions:

```text
{APP_URL}/api/v1/integrations/actions/teams
```

Sideloading `leaddesk-teams-app` does not require the Microsoft Calendar client ID. Calendar OAuth is a separate Entra app (section 5).

### OpsTool and Generic REST

- OpsTool: create the integration and paste the `aiva_ops_...` API key. Default API host is already filled in.
- Generic REST: either push to the inbound webhook with the secret, or configure a pull `source` in the connector JSON.

---

## 9. SAML SSO and SCIM (tenant IdP values)

No platform SAML client ID is stored in `.env`. Each organization pastes IdP values into `/settings/sso`.

Live service-provider URLs:

```text
ACS / Reply URL:     {APP_URL}/api/v1/auth/sso/callback
SP Entity ID:        {APP_URL}/api/v1/auth/sso/metadata/<orgId>
SCIM base URL:       {APP_URL}/scim/v2
```

Copy the SP Entity ID from the SSO settings page for that organization. Do not use the old `/api/v1/auth/sso/saml/callback` or `/api/v1/scim/v2` paths.

### Okta / Entra ID / Google Workspace

1. Create a SAML 2.0 app in the IdP.
2. Set ACS and Entity ID to the live URLs above.
3. Name ID: email.
4. Copy the IdP SSO URL, Entity ID/Issuer, and X.509 certificate into `/settings/sso`.
5. For SCIM, generate a bearer token in `/settings/sso`, then paste `{APP_URL}/scim/v2` and the token into the IdP provisioning settings.

---

## 10. Browser extension, Web Push, and personal notifications

### Browser extension

1. In `leaddesk-browser-extension`, set `APP_API_URL` to the public HTTPS address of the app and run `node scripts/build-manifest.js`. Load or publish the `dist/` folder. The source folder itself only works with `localhost`.
2. Copy the extension ID from `chrome://extensions`.
3. In production `.env`, set:

```env
ALLOWED_EXTENSION_IDS=abcdefghijklmnopqrstuvwxyz123456
```

Comma-separate multiple IDs. Restart the backend.
4. Each user generates an `ldext_...` token at `/settings/extensions` and pastes the API URL, token, and org ID into the extension.

### Microsoft Teams app

1. In `leaddesk-teams-app`, set `APP_URL` to the public HTTPS address of the app and run `node scripts/build-manifest.js`.
2. Zip the three files inside `dist/` (not the folder itself).
3. In Teams, open **Apps → Manage your apps → Upload a custom app**, or publish the zip in the Teams admin center.

### Web Push

Platform VAPID keys from section 2 enable this. Each user then opens `/settings/notifications` and allows browser notifications.

### Optional personal channels (no platform env vars)

Configured per user at `/settings/notifications`:

- **ntfy**: topic URL such as `https://ntfy.sh/your-topic` and optional access token
- **Telegram**: bot token from [@BotFather](https://t.me/BotFather) and the numeric chat ID
- **Discord**: channel webhook URL from Discord channel settings → Integrations
- **Custom webhook**: destination URL plus optional HMAC secret

---

## 11. Optional self-hosted MinIO

Leave `STORAGE_DRIVER=local` unless you run MinIO (or another S3-compatible server).

1. Create a bucket, access key, and secret in MinIO.
2. Set:

```env
STORAGE_DRIVER=minio
STORAGE_MINIO_ENDPOINT=http://minio:9000
STORAGE_MINIO_BUCKET=leaddesk
STORAGE_MINIO_REGION=us-east-1
STORAGE_MINIO_ACCESS_KEY=your-minio-access-key
STORAGE_MINIO_SECRET_KEY=your-minio-secret-key
```

Use a hostname the **backend container** can reach. `localhost` inside the backend container is not the MinIO host.

---

## 12. Restart and verify

After editing `.env`:

```bash
docker compose up -d --build
docker compose ps
```

Production:

```bash
./scripts/deploy.sh
```

Verification checklist:

1. `GET {APP_URL}/api/v1/health` or `http://localhost:4000/api/v1/health` returns success.
2. All three containers are healthy.
3. Production backend starts only after `ENCRYPTION_MASTER_KEY` and unique VAPID keys are set.
4. `/settings/ai` **Test Connection** succeeds for the tenant key.
5. `/settings/email` **Send test** succeeds.
6. An org admin saves Google/Microsoft OAuth apps at `/settings/calendar-sync`, then **Connect Google** / **Connect Microsoft 365** completes and returns to the settings page.
7. Creating a toolchain integration shows both inbound webhook URL and secret; a test delivery from GitHub/GitLab/Jira appears in webhook events.
8. `/settings/notifications` can subscribe to Web Push.
9. SAML login uses ACS `{APP_URL}/api/v1/auth/sso/callback`. SCIM provisioning uses `{APP_URL}/scim/v2`.

If Google or Microsoft returns `redirect_uri_mismatch`, the URI registered in the cloud console is not identical to `{APP_URL}/api/v1/calendar/oauth/callback/google` or `.../microsoft`, including `http` vs `https`, port, and trailing path.

---

## 13. What you still do in the product after deploy

1. Sign in as the platform super admin at `/platform`, then open `/platform/settings` to change that password, configure platform SMTP, and optionally enable MFA and platform SAML SSO. Tenant owner invitations use platform SMTP. If mail cannot be sent, the Platform Tenants page shows a copyable invite link.
2. Sign in as the bootstrap tenant owner and change the owner password.
3. Create or confirm the organization. Public self-registration still creates a new isolated tenant.
4. Invite users or enable SAML/SCIM.
5. Each org admin completes `/settings/ai`, `/settings/email`, `/settings/calendar-sync` OAuth apps, and `/settings/integrations`. Tenant SMTP, AI keys, OAuth secrets, and SCIM tokens stay in the tenant UI.
6. Each user who wants calendar sync connects Google or Microsoft 365.
7. Each user who wants push/Telegram/ntfy configures `/settings/notifications`.

The platform super admin does not open tenant operational data (tasks, notes, PRs, SMTP secrets, AI keys, or OAuth tokens). Platform SMTP is configured at `/platform/settings` and is the deployment-wide fallback. Tenant `OWNER` accounts cannot set that platform mailbox.

That is the full enablement path: platform boot secrets in `.env`, customer keys in the tenant UI.
