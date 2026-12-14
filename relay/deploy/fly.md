# Deploy the relay: Fly.io

One always-on Fly Machine with 1 GB of memory and a 1 GB volume. The relay
polls Claude on its own every 10 minutes. Fly bills it as an always-on
`shared-cpu-1x` machine with 1 GB; check [Fly pricing](https://fly.io/pricing)
for the current monthly price. The config is `relay/fly.toml`.

Install [flyctl](https://fly.io/docs/flyctl/install/), then **(you)** sign in:

```bash
fly auth login
```

## Create the app

App names are global. Pick one and a [region](https://fly.io/docs/reference/regions/)
near you, and write both into the env file as `FLY_APP=` and `FLY_REGION=`:

```bash
source ~/.claude/token-glance/env
fly apps create "$FLY_APP"
fly volumes create data --app "$FLY_APP" --region "$FLY_REGION" --size 1 --yes
```

Pipe the secrets in so they never appear on the command line:

```bash
source ~/.claude/token-glance/env
printf 'TOKEN=%s\nCLAUDE_CODE_OAUTH_TOKEN=%s\nTZ=%s\n' "$TOKEN" "$CLAUDE_TOKEN" "$TZ" \
  | fly secrets import --app "$FLY_APP" --stage
```

## Deploy

```bash
source ~/.claude/token-glance/env
cd relay && fly deploy --app "$FLY_APP" --primary-region "$FLY_REGION" --ha=false; cd ..
```

Write `RELAY_URL=https://$FLY_APP.fly.dev` into the env file.

Expected: `fly status --app "$FLY_APP"` shows one machine, `started`.
Logs: `fly logs --app "$FLY_APP"`.

## Updating

Run the deploy command again. To change a secret, pipe it to
`fly secrets import` as above, without `--stage`; that restarts the machine.
