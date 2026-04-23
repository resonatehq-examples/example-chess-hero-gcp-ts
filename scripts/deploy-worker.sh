#!/bin/sh
# Deploy the worker as a Cloud Function Gen 2.

set -eu

: "${GCP_PROJECT_ID:?set GCP_PROJECT_ID}"
: "${GCP_REGION:?set GCP_REGION}"
: "${RESONATE_SERVER_URL:?set RESONATE_SERVER_URL (the Cloud Run URL from deploy-server.sh)}"
: "${FUNCTION_NAME:=chess-hero-worker}"

echo "→ Building TypeScript"
npm run build

echo "→ Deploying $FUNCTION_NAME"
gcloud functions deploy "$FUNCTION_NAME" \
  --gen2 \
  --region="$GCP_REGION" \
  --project="$GCP_PROJECT_ID" \
  --runtime=nodejs22 \
  --source=. \
  --entry-point=handler \
  --trigger-http \
  --allow-unauthenticated \
  --memory=512Mi \
  --timeout=540s \
  --set-env-vars="RESONATE_URL=$RESONATE_SERVER_URL"

FUNCTION_URL=$(gcloud functions describe "$FUNCTION_NAME" --region="$GCP_REGION" --project="$GCP_PROJECT_ID" --format="value(serviceConfig.uri)")
echo "→ Worker URL: $FUNCTION_URL"

echo
echo "Kick off the perpetual game:"
echo "  resonate invoke chess-hero-live-1 \\"
echo "    --func playGame \\"
echo "    --server $RESONATE_SERVER_URL \\"
echo "    --target $FUNCTION_URL \\"
echo "    --timeout 720h"
