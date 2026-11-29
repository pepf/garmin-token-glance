# Deploy the relay: Google Cloud Run

Scales to zero, so it costs cents a month, but a billing account is
required. Because the service sleeps between requests, Cloud Scheduler calls
`POST /poll` every 10 minutes and the built-in poll is turned off. A private
bucket is mounted at `/data` for the stored JSON file.

Install the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install).

## Project

**(you)** Sign in, then create the project and link billing:

```bash
gcloud auth login
```

Write your Google account email into the env file as `GCP_ACCOUNT=`, then:

```bash
source ~/.claude/token-glance/env
export CLOUDSDK_CORE_ACCOUNT="$GCP_ACCOUNT"
export PROJECT=token-glance-$RANDOM     # project ids are global; pick your own
gcloud projects create "$PROJECT"
gcloud billing accounts list            # (you) pick one
gcloud billing projects link "$PROJECT" --billing-account=<ACCOUNT_ID>
export CLOUDSDK_CORE_PROJECT="$PROJECT"
```

Write `GCP_PROJECT=$PROJECT`,
`GCP_SERVICE_ACCOUNT=usage-relay@$PROJECT.iam.gserviceaccount.com` and
`GCP_BUCKET=$PROJECT-usage` into the env file, then `source` it again.

Keep `CLOUDSDK_CORE_ACCOUNT` and `CLOUDSDK_CORE_PROJECT` exported for every
command below, so gcloud never targets a different default account.

Enable the APIs:

```bash
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com storage.googleapis.com \
  secretmanager.googleapis.com cloudscheduler.googleapis.com
```

## Service account and bucket

Soft delete is off, so the overwrite every 10 minutes does not pile up old
copies. The role is `objectUser` because overwriting needs delete permission.

```bash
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
envfile=$(mktemp)
printf 'TOKEN: "%s"\nBUILTIN_CRON: "off"\n' "$TOKEN" > "$envfile"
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

If the deploy fails on permissions for the Cloud Build service account, grant
`roles/cloudbuild.builds.builder` to
`<PROJECT_NUMBER>-compute@developer.gserviceaccount.com` and retry.

Logs: `gcloud run services logs read token-glance-relay --region=europe-west4`.

### Old images

Every deploy stores a new image (several hundred MB) in the
`cloud-run-source-deploy` repository, and Artifact Registry bills storage
past 0.5 GB. Keep the two newest and delete the rest:

```bash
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
h=$(mktemp); printf -- '--headers: "Authorization=Bearer %s"\n' "$TOKEN" > "$h"
gcloud scheduler jobs create http usage-poll --location=europe-west1 \
  --schedule='*/10 * * * *' --time-zone=Etc/UTC \
  --uri="$RELAY_URL/poll" --http-method=POST \
  --attempt-deadline=90s --flags-file="$h" --format=none
rm -f "$h"
```

Expected: `gcloud scheduler jobs run usage-poll --location=europe-west1`,
wait 15 seconds, then `/usage` returns a fresh `ts`.

## Updating

Run the deploy command again. A new Claude token:
`printf '%s' "$CLAUDE_TOKEN" | gcloud secrets versions add claude-token --data-file=-`,
then redeploy so the service picks up `latest`. A new `TOKEN`: redeploy, and
update the scheduler header with `gcloud scheduler jobs update http usage-poll --location=europe-west1`
and `--update-headers:` in the flags file.
