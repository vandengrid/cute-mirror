#!/usr/bin/env bash
# init_gh.sh — Create and populate cute-mirror's GitHub Actions environments
# ("windows-store", "play-store", "app-store", "web").
# Usage: gh auth login  (then run this script)
#        REPO=vandengrid/cute-mirror bash .github/init_gh.sh
#
# Fill in the real values below FIRST (from Partner Center/Entra ID for
# windows-store, Play Console for play-store -- the Vandengrid app playbook's
# store-deployment/windows.md and android.md say exactly where each one
# comes from) before running this. Re-run any time a value
# rotates (e.g. a client secret expires).

set -euo pipefail

REPO="${REPO:-vandengrid/cute-mirror}"

set_var() {
  local env=$1 name=$2 value=$3
  gh api --method POST "repos/$REPO/environments/$env/variables" \
    --input - <<< "{\"name\":\"$name\",\"value\":\"$value\"}" > /dev/null
  echo "  var    $name"
}

set_secret() {
  local env=$1 name=$2 value=$3
  gh secret set "$name" --body "$value" --env "$env" --repo "$REPO"
  echo "  secret $name"
}

# ─────────────────────────────────────────────
# windows-store environment
# ─────────────────────────────────────────────
echo "Creating environment: windows-store"
gh api --method PUT "repos/$REPO/environments/windows-store" > /dev/null

echo "Setting windows-store variables..."
# Product ID of Cute Mirror's listing, from Partner Center > Apps and games >
# Cute Mirror > App identity (NOT the Package/Identity Name used in pubspec.yaml).
set_var windows-store STORE_PRODUCT_ID    "9PXXXXXXXXXX"
# Keep this "false" until the very first submission is live in the Store --
# see the note in .github/workflows/windows-store-release.yml.
set_var windows-store WINDOWS_STORE_LIVE  "false"

echo "Setting windows-store secrets..."
# From Microsoft Entra admin center (entra.microsoft.com) > Identity > Overview.
set_secret windows-store AZURE_AD_TENANT_ID             "your-entra-tenant-id"
# From Entra admin center > Identity > Applications > App registrations >
# (the app you registered for Partner Center API access) > Application (client) ID.
set_secret windows-store AZURE_AD_APPLICATION_CLIENT_ID "your-entra-app-client-id"
# Same app registration > Certificates & secrets > new client secret VALUE
# (copy it the moment it's created -- it's never shown again).
set_secret windows-store AZURE_AD_APPLICATION_SECRET    "your-entra-app-client-secret"
# From Partner Center > Account settings > Organization profile ("Seller ID"/
# "Publisher ID" -- called Seller ID in the msstore docs).
set_secret windows-store SELLER_ID                      "your-partner-center-seller-id"

echo "windows-store environment ready."
echo

# ─────────────────────────────────────────────
# play-store environment
# ─────────────────────────────────────────────
echo "Creating environment: play-store"
gh api --method PUT "repos/$REPO/environments/play-store" > /dev/null

echo "Setting play-store variables..."
# com.vandengrid.camera_mirror -- Play Console > (app) > App content / App
# dashboard shows it too, but it's also just the applicationId in build.gradle.kts.
set_var play-store PLAY_PACKAGE_NAME "com.vandengrid.camera_mirror"
# Track to release to on every tag. "production" since the first submission
# is already live and auto-publishes (managed publishing is off) -- see
# android.md. Use "internal"/"beta" here instead if that ever changes.
set_var play-store PLAY_TRACK        "production"
# Already live 2026-10-09 (first submission went through Play Console by
# hand) -- leave "true". For the NEXT app, set "false" until ITS first
# submission is live, same shape as WINDOWS_STORE_LIVE.
set_var play-store PLAY_STORE_LIVE   "true"

echo "Setting play-store secrets..."
# Base64 of the shared Vandengrid upload keystore (NOT the keystore file
# itself -- GitHub secrets are text). Generate with:
#   base64 -w0 vandengrid-upload.keystore
# (the keystore itself is never committed; the playbook's android.md says where it's kept).
set_secret play-store ANDROID_KEYSTORE_BASE64   "base64-of-the-shared-keystore"
# Same STRONG_PASSWORD used for both storePassword and keyPassword when the
# keystore was generated (PKCS12 requires they match -- see android.md).
set_secret play-store ANDROID_KEYSTORE_PASSWORD "your-keystore-password"
set_secret play-store ANDROID_KEY_ALIAS         "vandengrid-upload"

echo "Setting play-store keyless Google auth variables..."
# No JSON key: the Google org enforces iam.managed.disableServiceAccountKeyCreation,
# so CI uses Workload Identity Federation. Not secrets -- resource names.
# Google Cloud > IAM & Admin > Workload Identity Federation > pool "github" >
# provider "github" > full resource name.
set_var play-store GCP_WIF_PROVIDER    "projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/github/providers/github"
# The service account invited in Play Console > Users and permissions with
# account-wide release permissions.
set_var play-store GCP_SERVICE_ACCOUNT "play-release@PROJECT_ID.iam.gserviceaccount.com"

echo "play-store environment ready."
echo

# ─────────────────────────────────────────────
# app-store environment
# ─────────────────────────────────────────────
echo "Creating environment: app-store"
gh api --method PUT "repos/$REPO/environments/app-store" > /dev/null

echo "Setting app-store variables..."
# developer.apple.com > Account > Membership details > Team ID (10 characters).
set_var app-store APPLE_TEAM_ID          "ABCDE12345"
# Must match PRODUCT_BUNDLE_IDENTIFIER in ios/Runner.xcodeproj and the app
# record in App Store Connect. Permanent once registered with Apple.
set_var app-store IOS_BUNDLE_ID          "com.vandengrid.cameraMirror"
# "true" once enrollment is done, the app record exists in App Store Connect,
# and the API key below is set -- CI then signs and uploads every tag to TestFlight.
set_var app-store APP_STORE_CONNECT_READY "false"
# "true" only after the first App Store submission (made by hand) is approved --
# CI then also submits each tag for review with its release notes.
set_var app-store APP_STORE_LIVE         "false"

echo "Setting app-store secrets..."
# App Store Connect > Users and Access > Integrations > App Store Connect API >
# Team Keys > "+" with the **Admin** role (cloud-managed signing needs it).
# Key ID is shown in the list; Issuer ID sits above the list.
set_secret app-store ASC_KEY_ID          "your-key-id"
set_secret app-store ASC_ISSUER_ID       "your-issuer-id"
# The AuthKey_<id>.p8 file downloads ONCE -- base64 it (base64 -w0 AuthKey_<id>.p8).
set_secret app-store ASC_KEY_P8_BASE64   "base64-of-the-p8-key"

echo "app-store environment ready."
echo

# ─────────────────────────────────────────────
# web environment
# ─────────────────────────────────────────────
echo "Creating environment: web"
gh api --method PUT "repos/$REPO/environments/web" > /dev/null

echo "Setting web variables..."
# The account ID is in every dash.cloudflare.com URL after the domain.
set_var web CLOUDFLARE_ACCOUNT_ID "your-cloudflare-account-id"
# The Pages project that serves the web app (Workers & Pages > the project's name).
set_var web CF_PAGES_PROJECT      "cute-mirror"

echo "Setting web secrets..."
# Cloudflare > Manage account > Account API tokens > Create token > Start from
# scratch > Developer Platform > Pages: Edit -- nothing else. Shown once.
set_secret web CLOUDFLARE_API_TOKEN "your-cloudflare-api-token"

echo "web environment ready."
echo
echo "Replace the dummy values above with real ones before running, or edit"
echo "them afterward from Settings > Environments > <env> in GitHub."
