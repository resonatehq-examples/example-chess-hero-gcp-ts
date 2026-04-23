#!/bin/sh
# Provision GCP resources for example-chess-hero-gcp-ts.
# Run once. Safe to re-run — commands are idempotent.
#
# Required env:
#   GCP_PROJECT_ID
#   GCP_REGION          (e.g. us-central1)
#   PG_USER / PG_PASSWORD / PG_DATABASE
#   CLOUD_SQL_INSTANCE  (e.g. resonate-db)

set -eu

: "${GCP_PROJECT_ID:?set GCP_PROJECT_ID}"
: "${GCP_REGION:?set GCP_REGION}"
: "${PG_USER:?set PG_USER}"
: "${PG_PASSWORD:?set PG_PASSWORD}"
: "${PG_DATABASE:?set PG_DATABASE}"
: "${CLOUD_SQL_INSTANCE:=resonate-db}"

echo "→ Enabling APIs"
gcloud services enable \
  run.googleapis.com \
  cloudfunctions.googleapis.com \
  cloudbuild.googleapis.com \
  sqladmin.googleapis.com \
  secretmanager.googleapis.com \
  firestore.googleapis.com \
  --project="$GCP_PROJECT_ID"

echo "→ Creating Cloud SQL Postgres instance ($CLOUD_SQL_INSTANCE)"
gcloud sql instances create "$CLOUD_SQL_INSTANCE" \
  --database-version=POSTGRES_16 \
  --tier=db-f1-micro \
  --region="$GCP_REGION" \
  --project="$GCP_PROJECT_ID" \
  --edition=ENTERPRISE \
  --availability-type=ZONAL 2>/dev/null || echo "  (already exists — skipping)"

echo "→ Creating database $PG_DATABASE"
gcloud sql databases create "$PG_DATABASE" \
  --instance="$CLOUD_SQL_INSTANCE" \
  --project="$GCP_PROJECT_ID" 2>/dev/null || echo "  (already exists — skipping)"

echo "→ Setting Postgres user password"
gcloud sql users set-password "$PG_USER" \
  --instance="$CLOUD_SQL_INSTANCE" \
  --password="$PG_PASSWORD" \
  --project="$GCP_PROJECT_ID"

echo "→ Creating Firestore database (Native mode, default)"
gcloud firestore databases create \
  --location="$GCP_REGION" \
  --type=firestore-native \
  --project="$GCP_PROJECT_ID" 2>/dev/null || echo "  (already exists — skipping)"

echo "→ Done. Cloud SQL connection name:"
echo "   $GCP_PROJECT_ID:$GCP_REGION:$CLOUD_SQL_INSTANCE"
