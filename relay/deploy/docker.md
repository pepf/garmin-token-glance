# Deploy the relay: Docker on your own machine

For a machine that stays on: a home server, NAS, Raspberry Pi 4/5 or a VPS.
It needs Docker and about 1 GB of free memory. The relay polls Claude on its
own every 10 minutes and keeps its data in a Docker volume.

The watch only talks HTTPS to a public host name, so the machine also needs
one of:

- [Tailscale Funnel](https://tailscale.com/kb/1223/funnel) (free, no domain
  needed): a fixed `https://<machine>.<tailnet>.ts.net` address.
- Your own domain pointed at the machine, with
  [Caddy](https://caddyserver.com/docs/quick-starts/reverse-proxy) in front
  for the certificate.

## Build and start

Run on the machine itself, from the repo root:

```bash
docker build -t token-glance-relay relay
set -a; source ~/.claude/token-glance/env; set +a
CLAUDE_CODE_OAUTH_TOKEN="$CLAUDE_TOKEN" docker run -d --name token-glance-relay \
  --restart unless-stopped -p 127.0.0.1:8080:8080 -v token-glance-data:/data \
  -e TOKEN -e CLAUDE_CODE_OAUTH_TOKEN -e TZ token-glance-relay
```

`-e NAME` without a value copies it from the shell, so the secrets stay off
the command line. Anyone who can run `docker inspect` on this machine can
still read them.

Expected: `docker logs token-glance-relay` shows `Listening on`.

## HTTPS

Tailscale Funnel:

```bash
tailscale funnel --bg 8080
tailscale funnel status
```

Or Caddy, with a `Caddyfile` of:

```
relay.example.com {
    reverse_proxy localhost:8080
}
```

Write the public address into the env file as `RELAY_URL=https://...`.

## Updating

Rebuild, then remove and start the container again with the same
`docker run` command. The volume keeps the data:

```bash
docker build -t token-glance-relay relay && docker rm -f token-glance-relay
```

Changing a secret (`TOKEN`, or a new `CLAUDE_TOKEN`) also means removing and
starting the container again.
