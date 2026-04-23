#!/bin/sh
# Deploy the Resonate server to Cloud Run, backed by the Cloud SQL Postgres
# instance provisioned by bootstrap.sh.
#
# The password appears in the revision config on the first deploy. See the
# resonate-server-deployment-cloud-run skill for the Secret-Manager-wrapper
# mitigation; this script keeps things simple for the example.

set -eu

: "${GCP_PROJECT_ID:?set GCP_PROJECT_ID}"
: "${GCP_REGION:?set GCP_REGION}"
: "${PG_USER:?set PG_USER}"
: "${PG_PASSWORD:?set PG_PASSWORD}"
: "${PG_DATABASE:?set PG_DATABASE}"
: "${CLOUD_SQL_INSTANCE:=resonate-db}"
: "${SERVICE_NAME:=resonate-server}"

CONNECTION_NAME="$GCP_PROJECT_ID:$GCP_REGION:$CLOUD_SQL_INSTANCE"
ENCODED_SOCKET=$(python3 -c "import urllib.parse; print(urllib.parse.quote('/cloudsql/$CONNECTION_NAME', safe=''))")
PG_URL="postgres://$PG_USER:$PG_PASSWORD@$ENCODED_SOCKET/$PG_DATABASE"

echo "→ Cloning resonatehq/resonate (for its Dockerfile)"
rm -rf /tmp/resonate-deploy
git clone --depth 1 https://github.com/resonatehq/resonate.git /tmp/resonate-deploy

# First deploy: placeholder --server-url, so the service comes up and we can
# learn its URL. Cloud Run URLs are deterministic per service/project/region,
# so one iteration is enough.
echo "→ First deploy (placeholder --server-url)"
gcloud run deploy "$SERVICE_NAME" \
  --source=/tmp/resonate-deploy \
  --region="$GCP_REGION" \
  --project="$GCP_PROJECT_ID" \
  --allow-unauthenticated \
  --port=8001 \
  --min-instances=1 \
  --memory=512Mi \
  --add-cloudsql-instances="$CONNECTION_NAME" \
  --args="serve,--server-url=https://placeholder,--aio-store-postgres-url=$PG_URL"

SERVER_URL=$(gcloud run services describe "$SERVICE_NAME" --region="$GCP_REGION" --project="$GCP_PROJECT_ID" --format="value(status.url)")

echo "→ Second deploy with real --server-url=$SERVER_URL"
gcloud run deploy "$SERVICE_NAME" \
  --source=/tmp/resonate-deploy \
  --region="$GCP_REGION" \
  --project="$GCP_PROJECT_ID" \
  --allow-unauthenticated \
  --port=8001 \
  --min-instances=1 \
  --memory=512Mi \
  --add-cloudsql-instances="$CONNECTION_NAME" \
  --args="serve,--server-url=$SERVER_URL,--aio-store-postgres-url=$PG_URL"

echo "→ Server ready at $SERVER_URL"
