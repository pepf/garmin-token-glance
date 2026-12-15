# Deploy the relay: another Docker host

Railway, Render, Koyeb, DigitalOcean App Platform, and other hosts that build
from a Dockerfile. Point the host at the `relay/` folder (its `Dockerfile`),
then set:

| Setting | Value |
|---|---|
| Secret `TOKEN` | `TOKEN` from the env file |
| Secret `CLAUDE_CODE_OAUTH_TOKEN` | `CLAUDE_TOKEN` from the env file |
| Variable `TZ` | `TZ` from the env file, e.g. `Europe/Amsterdam` |
| Memory | at least 1 GB (the relay starts the Claude Code binary) |
| Port | `8080` (or whatever the host sets in `PORT`) |
| Volume | persistent, mounted at `/data` |

Paste the secrets into the host's dashboard yourself, or pipe them into its
CLI. Never put them on a command line.

Write the public HTTPS address into the env file as `RELAY_URL=https://...`.

## Two things to check on your host

**Does it stay running?** The relay polls Claude every 10 minutes from inside
the server. If the host stops idle services (free tiers often do), set
`BUILTIN_CRON=off` and have an outside scheduler `POST` to `/poll` every 10
minutes with the header `Authorization: Bearer <TOKEN>`.
[cron-job.org](https://cron-job.org) does this for free and keeps the
header out of the URL.

**Does it have volumes?** Without one, `/data` is lost on every restart. Swap
the storage instead: in `relay/nitro.config.ts`, replace the `fs` driver of
the `data` mount with another [unstorage driver](https://unstorage.unjs.io/drivers),
such as S3 (works with Cloudflare R2, Backblaze B2 and MinIO) or Redis (for
example Upstash).
