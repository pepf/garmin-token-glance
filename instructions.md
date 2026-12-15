# Setup instructions

Step-by-step setup for Token Glance, from nothing to the glance on
your wrist. Written so a person or a coding agent (Claude Code,
Cursor, Codex, ...) can follow it top to bottom. Read the [README](README.md)
first for how the pieces fit together.

> **Agents:** run the steps in order, including the ones in the generated
> `DEPLOY.md`, and check each one's expected result
> before moving on. Never print, log, commit or paste the values of
> `CLAUDE_TOKEN` or `TOKEN`. Read them from `~/.claude/token-glance/env` with
> `source`, and pass them to commands through variables or files. Steps marked
> **(you)** need the person at the keyboard: a browser sign-in, a payment
> method, or the physical watch.

Time: about 45 minutes. Cost: depends on the host you pick in step 2,
from cents to a few dollars a month.

## 0. Prerequisites

- A Claude Pro or Max subscription.
- A Garmin watch with Connect IQ glances. The supported ones are
  listed in the [README](README.md#supported-models); for another see step 5.
- macOS, Linux or Windows (WSL) with:
  - [Claude Code](https://docs.claude.com/en/docs/claude-code) (`claude`)
  - The tools for the host you pick in step 2 (Docker, `fly` or `gcloud`);
    its guide lists them
  - Node.js 22 (only to run the relay locally with `npm run dev`; optional)
  - Java 17+ (the Connect IQ compiler needs it)
  - [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/):
    install the latest SDK and the device files for your watch. **(you)**,
    it needs a Garmin account sign-in.

## 1. Local secrets file

All secrets live in one file outside the repo.

```bash
mkdir -p ~/.claude/token-glance
cp env.example ~/.claude/token-glance/env
chmod 600 ~/.claude/token-glance/env
```

Generate the relay token (26 chars of `a-z2-7`, the only characters the
Garmin settings keyboard can type) and write it into the file:

```bash
t=$(LC_ALL=C tr -dc 'a-z2-7' </dev/urandom | head -c 26)
sed -i.bak "s/^TOKEN=.*/TOKEN=$t/" ~/.claude/token-glance/env && rm ~/.claude/token-glance/env.bak
unset t
```

**(you)** Create a long-lived Claude Code token and paste it after
`CLAUDE_TOKEN=` in the env file yourself:

```bash
claude setup-token
```

Write your time zone after `TZ=`, the one your watch is in. The relay
starts each day of the usage history at midnight there:

```bash
tz=$(readlink /etc/localtime | sed 's|.*/zoneinfo/||')   # e.g. Europe/Amsterdam
sed -i.bak "s|^TZ=.*|TZ=$tz|" ~/.claude/token-glance/env && rm ~/.claude/token-glance/env.bak
```

Expected: `grep -c '=.\+' ~/.claude/token-glance/env` counts at least 3
filled lines.

## 2. Deploy the relay

Pick where the relay runs. It is one Docker image, so any host that runs
containers with 1 GB of memory works (it starts the Claude Code binary, which
rules out edge and serverless functions).

| Host | Polling | Storage | Cost |
|---|---|---|---|
| `docker`: your own always-on machine (home server, NAS, VPS) | built in | Docker volume | your machine; needs HTTPS in front (Tailscale Funnel or your own domain) |
| `fly`: Fly.io, one always-on machine | built in | Fly volume | a few dollars a month |
| `cloud-run`: Google Cloud Run, scales to zero | Cloud Scheduler | mounted bucket | cents a month; billing account required |
| `other`: Railway, Render, Koyeb, ... | built in, or an outside scheduler | volume, or another storage driver | depends on the host |

**(you)** Pick one, then write its guide:

```bash
./relay/setup.sh            # asks; or pass the host: ./relay/setup.sh fly
```

This writes `DEPLOY.md` in the repo root (gitignored): the steps for that host
and the checks at the end. Follow it from the top. Run the script again to
switch hosts.

Expected: `RELAY_URL` is in the env file and the checks at the end of
`DEPLOY.md` pass.

## 3. Developer key

Connect IQ builds are signed with a key you create once. Keep it; a new key
means reinstalling the app.

```bash
cd watch
openssl genrsa -out developer_key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in developer_key.pem -out developer_key -nocrypt
rm developer_key.pem
cd ..
```

`watch/developer_key` is gitignored.

## 4. Build the watch app

Sideloaded apps cannot be configured from Garmin Connect, so the relay host
and token are compiled in:

```bash
source ~/.claude/token-glance/env
host=${RELAY_URL#https://}; host=${host%/}
mkdir -p watch/resources/properties
cat > watch/resources/properties/properties.xml <<EOF
<?xml version="1.0"?>
<properties>
    <property id="relayHost" type="string">$host</property>
    <property id="token" type="string">$TOKEN</property>
</properties>
EOF
./watch/build.sh
```

`properties.xml` is gitignored. `watch/properties.example.xml` is the
committed template.

`build.sh` finds the SDK through
`~/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg`, which the
SDK Manager writes on macOS. On Linux, edit the `SDK=` line to point at your
SDK folder.

Expected: `watch/bin/claude-usage-<device>.prg` for every device in the
[README](README.md#supported-models). `build.sh` needs the device files for all
of them.

Optional, in the simulator: start it from the SDK Manager, then
`./watch/build.sh run venu445mm`. Use **Settings > Glance Launch Mode >
Launch in Glance Mode** to see the glance. The background fetch only fires
after you confirm its dialog.

## 5. Other watch models

Add your device id to `<iq:products>` in `watch/manifest.xml` and to the loop
in `watch/build.sh`. Device ids are the folder names under the SDK's
`Devices/` directory. The device must support glances and API level 4.0+.
Check the launcher icon size the device wants (see `resources-venu441mm/` for
an override example). Colour screens count as AMOLED; for a 64-colour screen
other than 260x260 or 280x280, add its family to `monkey.jungle` too.

## 6. Sideload to the watch (you)

1. Connect the watch by USB.
2. macOS: open [OpenMTP](https://openmtp.ganeshrvel.com/) (the watch uses MTP
   and does not appear in Finder). Windows/Linux: open it as a media device.
3. Copy the `.prg` for your size into `GARMIN/APPS/`.
4. Unplug, then add **Claude Usage** to the glance loop in the watch's glance
   settings.

Expected: within about 5 minutes, with the phone and Garmin Connect nearby,
the glance shows your percentages. Before that it shows `Waiting for data`.

Updating an installed app works the same way, with one catch: the watch keeps
the relay host and token it already has. When either changed, delete the
app's `.SET` file in `GARMIN/APPS/SETTINGS/` before unplugging.

## Maintenance

Host-specific commands are under **Updating** in your `DEPLOY.md`.

- **Rotate the relay token:** generate a new `TOKEN` (step 1), update it on
  the relay (and the scheduler, on Cloud Run), then rebuild and resideload
  the watch (steps 4 and 6), deleting the app's `.SET` file as step 6
  describes.
- **Claude token expires after a year:** run `claude setup-token` again,
  paste it into the env file, and update `CLAUDE_CODE_OAUTH_TOKEN` on the
  relay.
- **Update the relay:** pull, then redeploy the way `DEPLOY.md` describes.
