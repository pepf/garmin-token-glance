# Deploy the relay: Google Cloud Run

Scales to zero, so it costs cents a month, but a billing account is
required. Because the service sleeps between requests, Cloud Scheduler calls
`POST /poll` every 10 minutes and the built-in poll is turned off. A private
bucket is mounted at `/data` for the stored JSON file.

Install the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install).

## gcloud configuration

A named gcloud configuration, `token-glance`, holds the Google account and
project for the relay. Every command below starts by selecting it, so gcloud
never uses your default account or project, and your default stays as it is.
If the configuration is missing, gcloud has no account and the command fails.
Don't set `CLOUDSDK_CORE_ACCOUNT` or `CLOUDSDK_CORE_PROJECT` in your shell:
they would override it.

**(you)** Create it and sign in with the Google account that should own the
relay:

```bash
gcloud config configurations create token-glance --no-activate
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
gcloud auth login
```

If that account already shows in `gcloud auth list`, skip the sign-in:
`CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance gcloud config set account <email>`.

## Project

```bash
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
PROJECT=token-glance-$RANDOM     # project ids are global; pick your own
gcloud projects create "$PROJECT"
gcloud config set project "$PROJECT"
gcloud billing accounts list     # (you) pick one
gcloud billing projects link "$PROJECT" --billing-account=<ACCOUNT_ID>
```

Write `GCP_PROJECT=$PROJECT`,
`GCP_SERVICE_ACCOUNT=usage-relay@$PROJECT.iam.gserviceaccount.com` and
`GCP_BUCKET=$PROJECT-usage` into the env file.

Expected: `CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance gcloud config list` shows
your account and the new project.

Enable the APIs:

```bash
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com storage.googleapis.com \
  secretmanager.googleapis.com cloudscheduler.googleapis.com
```

## Service account and bucket

Soft delete is off, so the overwrite every 10 minutes does not pile up old
copies. The role is `objectUser` because overwriting needs delete permission.

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
gcloud iam service-accounts create usage-relay --display-name="Token Glance relay"
gcloud storage buckets create "gs://$GCP_BUCKET" --location=europe-west4 \
  --uniform-bucket-level-access --public-access-prevention --soft-delete-duration=0
gcloud storage buckets add-iam-policy-binding "gs://$GCP_BUCKET" \
  --member="serviceAccount:$GCP_SERVICE_ACCOUNT" --role=roles/storage.objectUser
```

## Claude token in Secret Manager

Pipe it from the env file so it never appears on the command line:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
printf '%s' "$CLAUDE_TOKEN" | gcloud secrets create claude-token --data-file=-
gcloud secrets add-iam-policy-binding claude-token \
  --member="serviceAccount:$GCP_SERVICE_ACCOUNT" --role=roles/secretmanager.secretAccessor
```

## Deploy

Cloud Build builds `relay/Dockerfile`; the first deploy takes a few minutes.
The env file goes through a temp file, and `--format=none` stops gcloud from
printing `TOKEN`:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
envfile=$(mktemp)
printf 'TOKEN: "%s"\nTZ: "%s"\nBUILTIN_CRON: "off"\n' "$TOKEN" "$TZ" > "$envfile"
gcloud run deploy token-glance-relay --source=relay --region=europe-west4 \
  --service-account="$GCP_SERVICE_ACCOUNT" --allow-unauthenticated \
  --memory=1Gi --cpu=1 --timeout=60s --min-instances=0 --max-instances=1 \
  --execution-environment=gen2 \
  --add-volume=name=data,type=cloud-storage,bucket="$GCP_BUCKET" \
  --add-volume-mount=volume=data,mount-path=/data \
  --set-secrets=CLAUDE_CODE_OAUTH_TOKEN=claude-token:latest \
  --env-vars-file="$envfile" --quiet --format=none
rm -f "$envfile"
gcloud run services describe token-glance-relay --region=europe-west4 --format='value(status.url)'
```

Write the printed URL into the env file as `RELAY_URL=https://...`.

Public access takes a few minutes to reach all of Google's front ends after
the first deploy. Until then some requests get an HTML `401 Unauthorized`
page from Google rather than the relay's empty 401; wait and retry.

If the deploy fails on permissions for the Cloud Build service account, grant
`roles/cloudbuild.builds.builder` to
`<PROJECT_NUMBER>-compute@developer.gserviceaccount.com` and retry.

Logs:

```bash
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
gcloud run services logs read token-glance-relay --region=europe-west4
```

### Old images

Every deploy stores a new image (several hundred MB) in the
`cloud-run-source-deploy` repository, and Artifact Registry bills storage
past 0.5 GB. Keep the two newest and delete the rest:

```bash
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
p=$(mktemp)
cat > "$p" <<'EOF'
[
  {"name": "keep-newest", "action": {"type": "Keep"}, "mostRecentVersions": {"keepCount": 2}},
  {"name": "delete-rest", "action": {"type": "Delete"}, "condition": {"tagState": "any"}}
]
EOF
gcloud artifacts repositories set-cleanup-policies cloud-run-source-deploy \
  --location=europe-west4 --policy="$p" --no-dry-run
rm -f "$p"
```

Artifact Registry applies the policy about once a day.

## Scheduler

The header is passed from a file so the token stays off the command line:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
h=$(mktemp); printf -- '--headers: "Authorization=Bearer %s"\n' "$TOKEN" > "$h"
gcloud scheduler jobs create http usage-poll --location=europe-west1 \
  --schedule='*/10 * * * *' --time-zone=Etc/UTC \
  --uri="$RELAY_URL/poll" --http-method=POST \
  --attempt-deadline=90s --flags-file="$h" --format=none
rm -f "$h"
```

Expected: after the command below, wait 15 seconds, then `/usage` returns a
fresh `ts`.

```bash
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
gcloud scheduler jobs run usage-poll --location=europe-west1
```

## Updating

Run the deploy command again.

A new Claude token: put it in the env file, then add it as a new secret
version and redeploy so the service picks up `latest`:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
printf '%s' "$CLAUDE_TOKEN" | gcloud secrets versions add claude-token --data-file=-
```

A new `TOKEN`: redeploy, then update the scheduler header:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_ACTIVE_CONFIG_NAME=token-glance
h=$(mktemp); printf -- '--update-headers: "Authorization=Bearer %s"\n' "$TOKEN" > "$h"
gcloud scheduler jobs update http usage-poll --location=europe-west1 --flags-file="$h" --format=none
rm -f "$h"
```
