# Deployment & API Reference

Quick reference for deploying WeredaConnect and understanding all API endpoints.

---

## Architecture Overview

```
                    CloudFront (CDN)
                   /       |        \
          website/     webapp/     admin/
          (Astro)    (Flutter)    (React)
             |           |           |
          S3 bucket   S3 bucket   S3 bucket

              API Gateway (HTTP API v2)
                     |
            JWT Authorizer (Cognito)
                     |
         ┌───────────┼───────────────┐
    14 Lambda Functions (.NET 10 AOT, ARM64)
         └───────────┼───────────────┘
                     |
              DynamoDB (12 tables)
              S3 (uploads bucket)
              Secrets Manager (prod secrets only)
              SSM Parameter Store (config + dev/staging secrets)
```

**Region**: `eu-north-1` (Stockholm) for dev; `me-south-1` (Bahrain) for staging/prod
**Compute**: Lambda on Graviton2 (ARM64), 512MB, 10s timeout
**Runtime**: .NET 10 Native AOT on `provided.al2023`

---

## Environments

| Env | Website | Webapp | Admin | Auto-Deploy |
|-----|---------|--------|-------|-------------|
| **dev** | `dev.weredaconnect.com` | `dev-app.weredaconnect.com` | `dev-admin.weredaconnect.com` | Push to `release/lite` while dev is the Lite release (WC-281). A push to `main` deploys dev only when `DEV_AUTO_DEPLOY_PAUSED` is not `true` (the website is paused the same way once its pause switch is on main). See "Lite release on dev (release/lite)". |
| **staging** | `staging.weredaconnect.com` | `staging-app.weredaconnect.com` | `staging-admin.weredaconnect.com` | Manual |
| **prod** | `www.weredaconnect.com` | `app.weredaconnect.com` | `admin.weredaconnect.com` | Manual |

Config source: `infra/lib/config/environments.ts`

---

## Prerequisites

1. **AWS CLI** configured with admin access: `aws sts get-caller-identity`
2. **CDK CLI**: `npm install -g aws-cdk` (v2.170+)
3. **GitHub CLI**: `gh auth login`
4. **.NET 10 SDK** (for local server builds)
5. **Docker** (for cross-compiling AOT to linux-arm64)
6. **Flutter 3.47.9** (for webapp builds)
7. **Node 20** (for CDK and admin dashboard)

---

## Deployment Procedures

### 1. First-Time Infrastructure Setup

```bash
# Deploy all CDK stacks (Database, API, Web, Monitoring, Certificate)
cd infra
npm install
npx cdk bootstrap aws://<ACCOUNT_ID>/eu-north-1

# NON-PROD ONLY, BEFORE cdk deploy: seed the SSM SecureString secrets.
# dev/staging secrets live in SSM Parameter Store, not Secrets Manager, and
# CloudFormation cannot create SecureStrings. Skipping this leaves every
# secret-reading Lambda failing with ParameterNotFound at cold start.
../scripts/seed-ssm-secrets.sh dev

# The AI reviewer Lambda's asset includes its node_modules (FRD-19); the synth
# fails without them.
(cd ../server/fraud-ai-reviewer && npm ci --omit=dev --ignore-scripts)

npx cdk deploy --all --context environment=dev

# Configure GitHub secrets from CDK outputs
./scripts/setup-gh-secrets.sh --env dev
```

### 2. Full Backend Deploy (Server + Infra)

```bash
# One command does it all: test → Docker build → seed → CDK deploy
./scripts/deploy.sh dev       # or staging, prod
```

Steps performed by `deploy.sh`:
1. `dotnet test` — run server tests
2. Docker build — .NET 10 AOT for linux-arm64 via `mcr.microsoft.com/dotnet/sdk:10.0`
3. `npx tsc`: compile CDK TypeScript, then `npm ci --omit=dev --ignore-scripts` in `server/fraud-ai-reviewer` (the AI reviewer's Claude API SDK, FRD-19)
4. `./scripts/seed-ssm-secrets.sh $ENV` (non-prod) — seed/verify SSM SecureString secrets
5. `npx cdk deploy --all --context environment=$ENV --require-approval broadening`

The step 2 binary is a compile check only: without `LAMBDA_BOOTSTRAP_PATH`, CDK
bundles its own bootstrap in the `provided.al2023` build image (glibc 2.34).

**CI builds the bootstrap against an old glibc.** `deploy-server.yml` cross-compiles
in `mcr.microsoft.com/dotnet-buildtools/prereqs:azurelinux-3.0-net10.0-cross-arm64`
against its arm64 sysroot (`-p:SysRoot=/crossrootfs/arm64 -p:LinkerFlavor=lld`), then
refuses any bootstrap that needs glibc above 2.34, before anything is deployed.
Lambda `provided.al2023` has glibc 2.34. Linked against the runner's 2.39,
ImageSharp's `fmod` bound to `GLIBC_2.38`, and on 2026-10-31 every dev function
failed at init (`Runtime.ExitError ... exit status 1`, API 500s). The
`aot-validation` job in `server-tests.yml` runs the same build and also boots the
health check in the `provided.al2023` image. To check a binary by hand:
`readelf -W --version-info bootstrap | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tail -1`.

### 3. Manual Backend Deploy (without script)

```bash
# Build server
cd server
dotnet publish -c Release -r linux-arm64 --self-contained

# NON-PROD ONLY: seed SSM secrets BEFORE cdk deploy — see §1. This step is
# MANDATORY: deploying without it deletes the legacy Secrets Manager secrets
# (no recovery window) and leaves the Lambdas pointing at missing parameters.
../scripts/seed-ssm-secrets.sh dev

# Deploy infra (the AI reviewer's node_modules first, FRD-19)
(cd fraud-ai-reviewer && npm ci --omit=dev --ignore-scripts)
cd ../infra
npm install
npx cdk deploy --all --context environment=dev
```

### 3b. Post-deploy on dev: dashboard admin user + admin API e2e

`deploy-server.yml` ends every **dev** run with two extra steps (SIM-18):

1. **Seed the dashboard admin user**: `scripts/seed-admin-user.sh` with
   `AdminUserPoolId` / `AdminClientId` taken from the deploy's own
   `--outputs-file`, so a replaced pool is seeded as well. Idempotent: creates
   the user once, resets the password to the documented dev value, ensures
   `admin` group membership, and fails the job if the login check fails
   (`SEED_ADMIN_STRICT=true`). It warns when the `COGNITO_ADMIN_USER_POOL_ID`
   GitHub secret (baked into the admin app by `deploy-admin.yml`) no longer
   matches the deployed pool. The IAM grant is `SeedAdminUser` in
   `github-actions-stack.ts` (non-prod only).
2. **Admin API e2e**: `python3 scripts/e2e_admin.py` logs in as that admin
   through Cognito and reads every dashboard endpoint (stats, users, escrows,
   transactions, audit, fraud signals, disputes, health, compliance,
   analytics) plus one detail per list. Non-blocking (`continue-on-error`);
   the result is in the run log.

Manual equivalent (any shell with AWS credentials, or CloudShell):

```bash
ADMIN_USER_POOL_ID=<AdminUserPoolId> ADMIN_CLIENT_ID=<AdminClientId> bash scripts/seed-admin-user.sh
python3 scripts/e2e_admin.py   # dev defaults; --base-url / --client-id to override
```

Staging and prod are never auto-seeded: create admins by hand (prod requires MFA).

### 3b2. Manual on dev: three-party acceptance (ESC-15, ESC-21)

After a dev deploy that touches orders, trips, deliveries, escrows or the notification
pipeline, run the three-party acceptance with the dev test users (`.ai/test-users.md`):

```bash
python3 scripts/e2e_three_party.py                 # all scenarios, about 5 minutes
python3 scripts/e2e_three_party.py --only A,B      # some of them
python3 scripts/e2e_three_party.py --cron-function wereda-connect-dev-order-cron  # with AWS credentials
```

It walks the sequential commitments (`order-lifecycle.md` 2.0.0) and checks after each
step what the server holds and what each party's inbox (`GET /notifications`) says:
A happy path (the trucker cannot answer before the farmer; the farmer accepts, then the
trucker; the trip's room goes down; the trucker creates the delivery), B the trucker
declines and the buyer cancels for a refund, C no buyer cancel on a funded order, D
self-pickup, E the farmer declines, F a trip without room refuses the second payment,
G the trucker cancels a trip with orders on it, H the farmer's deadline stamp (and,
with `--cron-function`, one `commitment_deadlines` run). With `COMMITMENTS_ENABLED` off
it runs only the legacy accept and skips the rest; without the notifications pipeline
it skips the inbox checks. It is not in CI (it writes orders, trips and listings under
the three test users, and the Actions budget is small). Exit code 1 on a failed check.

### 3c. Post-deploy on every environment: legacy trucker legs (ESC-04)

`deploy-server.yml` ends every run (dev, staging, prod), once the CDK deploy
succeeded, with one invocation of escrow-cron's `park_legacy_trucker_legs`
action. Before ESC-04 a release could complete an escrow with its trucker leg
unpaid (`completed` with `truckerPayoutPending = true`), and the runbook said
to pay such a leg by hand. The action moves each such escrow back to
`released` and puts the leg into Manual Payouts as `GATEWAY_OUTCOME_UNKNOWN`,
so the admin checks the portal before paying. It never calls Telebirr, is
idempotent (a parked row is no longer `completed`), and answers 500 when a row
could not be parked. The step retries an invoke error that may pass on its own
(throttling: escrow-cron's reserved concurrency of 2 can be busy with an hourly
run; `AccessDenied`: on the first run the new IAM grant may not have propagated
yet; a 5xx from the Lambda service) up to 6 times with backoff, fails at once on
any other invoke error, and fails after 2 attempts when the function itself
failed (a `FunctionError` such as a timeout, or a 500 answer), so the worst case
stays under 15 minutes. On failure re-run the workflow. The IAM grant is
`InvokeEscrowCronAfterDeploy` in `github-actions-stack.ts` (this one function).

The read is bounded by a marker in the escrow idempotency table
(`migration:esc-04:park_legacy_trucker_legs`, 30-day TTL): the first run that
finds nothing writes `clean`, a later run that finds nothing at least 15 minutes
after that writes `done`, and a `done` marker skips the read (the step logs
`skipped=true`). Delete the marker to make the next deploy read again.

A Lambda instance still running the old code when the deploy finishes can
complete a release with its trucker leg unpaid after the step ran. That row
(`completed` with `truckerPayoutPending`) waits for the next deploy's run: the
hourly trucker retry and the `TRUCKER_PAYOUT_OVERDUE` report read only
`released` rows. The two clean runs needed for `done` make sure a deploy after
this one still looks. A `released` row left pending by the old code (no
`truckerPayoutPendingSince`) is parked by the hourly retry the same way, never
paid again.

Manual equivalent:

```bash
# Count first (read-only): escrows completed with the trucker leg still owed
aws dynamodb scan --table-name wereda-connect-dev-escrows \
  --filter-expression "truckerPayoutPending = :t AND #s = :c" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":t":{"BOOL":true},":c":{"S":"completed"}}' --select COUNT

# Park them (the handler reads the action from the request body)
aws lambda invoke --function-name wereda-connect-dev-escrow-cron \
  --cli-binary-format raw-in-base64-out --cli-read-timeout 330 \
  --payload '{"body":"{\"action\":\"park_legacy_trucker_legs\"}"}' /dev/stdout

# Read again on the next run (removes the done marker)
aws dynamodb delete-item --table-name wereda-connect-dev-escrow-idempotency \
  --key '{"idempotencyKey":{"S":"migration:esc-04:park_legacy_trucker_legs"}}'
```

#### Rolling back ESC-04

The code before ESC-04 cannot close a trucker leg queued on a `released`
escrow (`manualPayoutFromStatus = released`, from a retry or a legacy park):
its close accepts only `escrowed`, `disputed` and `dispute_resolved`, so the
admin page answers 409 `ESCROW_INVALID_TRANSITION`. Its crash recovery would
also complete every `released` escrow with `truckerPayoutPending`, dropping the
owed leg silently again. Before reverting, list both kinds:

```bash
aws dynamodb scan --table-name wereda-connect-<env>-escrows \
  --filter-expression "#s = :r AND truckerPayoutPending = :t" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":r":{"S":"released"},":t":{"BOOL":true}}' \
  --projection-expression "escrowId,createdAt,manualPayout,manualPayoutReason,truckerId,truckerPayout"
```

After the revert, for each one find the trucker leg in the Telebirr portal
(`GATEWAY_OUTCOME_UNKNOWN`: it may already be paid) or pay it there, then close
the row by hand with the portal transaction id:

```bash
aws dynamodb update-item --table-name wereda-connect-<env>-escrows \
  --key '{"escrowId":{"S":"<id>"},"createdAt":{"S":"<createdAt>"}}' \
  --update-expression "SET #s = :c, truckerTelebirrRef = :ref, truckerPaidAt = :now, completedAt = :now, manualTruckerStatus = :paid, manualTruckerRef = :ref, manualTruckerPaidBy = :admin, manualTruckerPaidAt = :now REMOVE manualPayout, truckerPayoutPending, truckerPayoutBlockReason, truckerPayoutBlockReasonAt, truckerPayoutLockId, truckerPayoutLockAt" \
  --condition-expression "#s = :r" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":c":{"S":"completed"},":r":{"S":"released"},":paid":{"S":"paid"},":ref":{"S":"<portal transaction id>"},":admin":{"S":"<admin id>"},":now":{"S":"<ISO time>"}}'
```

The `manualTrucker*` fields apply only to a queued row; leave them out for a
row without `manualPayout`. The other new attributes (`truckerPayoutPendingSince`,
`truckerPaidAt`, the marker) are ignored by the old code.

After redeploying ESC-04 following a revert, delete the legacy marker, so the
next deploy reads the `completed` partition again for the rows the old code
completed in between (deleting it just before the redeploy lets that deploy's own
run read):

```bash
aws dynamodb delete-item --table-name wereda-connect-<env>-escrow-idempotency \
  --key '{"idempotencyKey":{"S":"migration:esc-04:park_legacy_trucker_legs"}}'
```

### 3d. Manual, once per environment: payout reference backfill (FUP-215, FUP-216)

Since escrow-protocol 2.12.0 (FUP-05) every admin record of a manual payout writes a
`payout-ref#{REFERENCE}` item in escrow-idempotency, so one Telebirr portal reference
records one leg (`409 ESCROW_047` for a second). References recorded before 2.12.0
have no item. escrow-cron's `backfill_payout_references` action writes them (escrow-protocol
2.14.0): every admin-recorded 1.x leg (`manual{Leg}Ref` with `manual{Leg}PaidBy` other than
`gateway`) and every ledger row done by an admin. Since escrow-protocol 2.34.0 (FUP-216) the
manual refund of an unapplied payment writes the item too, and the action also writes it for
every refund recorded before (escrow-audit `order_payment_refunded_manual` rows); each leg's
put is checked against the leg in the same transaction, so a leg corrected after the run
read it gets no stale item (FUP-311; still correct legs after the run, not during it:
FUP-638). It is not scheduled and not in the
deploy workflow: run it by hand once per environment (dev, staging, prod) after the
deploy that ships it, infra included (escrow-cron needs `dynamodb:ConditionCheckItem` on
the ledger table; without it every ledger row's put fails, `step=put`, and the marker stays
`retry`). An environment that already ran the 2.14.0 version runs it again: the marker key
changed in 2.34.0, and every leg it wrote reads `present`. It moves no money and changes no
escrow, ledger row or audit row; every put is conditional, so a rerun is safe.

Cost: one Scan of the escrows table and one of escrow-audit (every row read once, about one
read unit per 8 KB), one Query per ledger escrow and one put per recorded leg or refund. A run stops after 4 minutes
of the 5 minute Lambda, so pass `--cli-read-timeout 330` (the default 60 seconds would
cut the answer off, and the CLI may send the invoke again). A throttled invoke means
escrow-cron's reserved concurrency of 2 is busy with a scheduled run: wait a minute.

```bash
aws lambda invoke --function-name wereda-connect-<env>-escrow-cron \
  --cli-binary-format raw-in-base64-out --cli-read-timeout 330 \
  --payload '{"body":"{\"action\":\"backfill_payout_references\"}"}' out.json && cat out.json
```

Read the answer's body:

- `outcome: ok`: done. `marker: done` (or `skipped: true` on a later run: the marker
  in escrow-idempotency, `migration:fup-216:backfill_payout_references`, 30-day TTL,
  stops further reads; the 2.14.0 key `migration:fup-215:...` is ignored and expires).
  `refunds` counts the refund rows read.
- `scanCursor` present: the run stopped on time. Run again with it, until `outcome` is
  `ok`: `--payload '{"body":"{\"action\":\"backfill_payout_references\",\"scanFrom\":\"<scanCursor>\"}"}'`.
  A cursor that starts with `refunds|` resumes in the refunds, after the escrows.
- `failed` above 0 (a throttled page or put): `marker: retry`. Run again without
  `scanFrom` (a chain resumed after a failure cannot finish; the run from the start
  writes `marker: pending`, and then it or its resumed runs can finish as above); the
  log names each one (`PAYOUT_REF_BACKFILL_FAILED`).
- `changed` above 0: a leg was corrected on its escrow page while the run read it
  (`PAYOUT_REF_BACKFILL_CHANGED`). Nothing was written for it, and the correction wrote
  the item of its new reference itself. Nothing to do.
- `conflicts` above 0: one portal reference was recorded on two legs before 2.12.0, or on a
  leg and an unapplied refund (or two refunds) before 2.34.0. A record written since its rule
  existed already holds the item and keeps it; among the older records the first one the run met
  keeps it (legs are read before refunds). Nothing is overwritten. List them:

```bash
aws logs filter-log-events --log-group-name /aws/lambda/wereda-connect-<env>-escrow-cron \
  --filter-pattern '"PAYOUT_REF_BACKFILL_CONFLICT"' --query 'events[].message' --output text
```

  Each line names the reference, the leg that holds it (`heldBy=<escrowId>/<leg or ledger
  ref>`) and the other one (`alsoOn=`), with the admins who recorded them (a ledger ref
  shows `:` for `#`; a refund shows `escrow-order-<orderId>/unapplied-refund:<paymentOrderId>`). Check both payments in the merchant portal. The leg whose record is
  wrong is corrected by an admin on its escrow page (Correct reference, escrow-protocol
  2.18.0); a leg that was never paid at all still follows the escalation of 2.12.0 (known
  limits). Never delete or edit the reference item by hand to make room. When the leg
  corrected was the one holding the item, the other leg has no item until the backfill
  reads it again: remove the marker (below) and run it once more.
- `skippedLegs` above 0: a recorded leg without a readable `manual{Leg}PaidAt`, or a refund
  row without its reference, admin or payment (`PAYOUT_REF_BACKFILL_SKIPPED`, bad data only);
  escalate it.

Read again later (removes the marker):

```bash
aws dynamodb delete-item --table-name wereda-connect-<env>-escrow-idempotency \
  --key '{"idempotencyKey":{"S":"migration:fup-216:backfill_payout_references"}}'
```

### 3e. Manual, once per environment: delivery photo copies, then the uploads expiry (FUP-140)

Since delivery-verification-api 2.14.0 the `delivery_photo` attach copies each handoff photo
to `evidence/photos/` (never expired) and the reads sign that copy. `uploads/photos/` then only
holds uploads, and the lifecycle rule `DeliveryPhotoUploadsExpiry` (current versions after 30
days, noncurrent after 1 day) clears the ones never attached. Photos attached before 2.14.0 have
no copy: their reads still sign the upload key, so the rule would delete evidence. The rule is
deployed disabled; it goes on per environment only after the backfill below ran there.

Order, per environment (dev, then staging, then prod):

1. Deploy the release that ships 2.14.0 (the rule deploys disabled: `deliveryPhotoUploadExpiry:
   false` in `infra/lib/config/environments.ts`). From then on every new attach makes its copy.
2. Run order-cron's `backfill_delivery_photo_copies` until it answers `outcome: ok` (below).
3. In a reviewed PR, set `deliveryPhotoUploadExpiry: true` for that environment only, and deploy.
   Check in the S3 console (uploads bucket, Management) that `DeliveryPhotoUploadsExpiry` shows
   Enabled, and that no rule names `evidence/`.

The backfill is not scheduled and not in the deploy workflow. It reads the deliveries table with
one filtered Scan (every row read once, about one read unit per 8 KB), and for each photo without
a copy makes one S3 copy (at most 200 KiB, inside the bucket) and one conditional update that
moves neither the row's `version` nor `updatedAt` (no phone conflict, no push). A run stops
after 4 minutes of the 5 minute Lambda, so pass `--cli-read-timeout 330`. A throttled invoke
means order-cron's reserved concurrency of 6 is busy with scheduled runs: wait a minute.

```bash
aws lambda invoke --function-name wereda-connect-<env>-order-cron \
  --cli-binary-format raw-in-base64-out --cli-read-timeout 330 \
  --payload '{"body":"{\"action\":\"backfill_delivery_photo_copies\"}"}' out.json && cat out.json
```

Read the answer's body:

- `outcome: ok`: this run read to the end of the table with no failure. `copied` photos got their
  copy now; a row that has one is no longer read, so a rerun answers `copied: 0`.
- `scanCursor` present: the run stopped on time. Run again with it until the answer has no
  `scanCursor`: `--payload '{"body":"{\"action\":\"backfill_delivery_photo_copies\",\"scanFrom\":\"<scanCursor>\"}"}'`.
- `failed` above 0 (a throttled page, a copy or a write that failed; the log names each one,
  `DELIVERY_PHOTO_BACKFILL_FAILED step=..`): run again from the start, without `scanFrom`.
- The backfill is done when one run from the start, or a chain of runs (the start, then each
  `scanFrom`) where every run had `failed: 0`, ends without `scanCursor`. To be sure, one more
  run from the start must answer `outcome: ok` with `copied: 0`. Record the answers in the PR
  that turns the rule on.
- `missing` above 0: a row names a photo whose object (or version) is not in the bucket
  (`DELIVERY_PHOTO_BACKFILL_MISSING`, for example a photo that never went up before FRD-12): its
  read was already dead, and nothing is lost by the rule. Not a failure.
- `skipped` above 0: a row names a key without that delivery's shape for its type
  (`DELIVERY_PHOTO_BACKFILL_SKIPPED`, a value written before 1.25.0): no read signs it. Not a
  failure.
- `outcome: unconfigured`: the Lambda has no `UPLOADS_BUCKET` or `DELIVERIES_TABLE`; the deploy
  that ships 2.14.0 sets both.

Rolling back the rule: set `deliveryPhotoUploadExpiry: false` and deploy; it stops new
expirations. Objects already expired are gone (the bucket keeps no version past the rule), but
each attached photo is read from its copy, so only unattached uploads were removed.

### 4. Web App Deploys (CI/CD)

Automatic on push to `main` when files change in the relevant directory:

| Workflow File | Trigger Path | Build Command |
|---------------|-------------|---------------|
| `deploy-webapp.yml` | `mobile/**` | `flutter build web --release --dart-define=...` |
| `deploy-admin.yml` | `admin/**` | `npm run build` (Vite) |
| `deploy-website.yml` | `website/**` | `npm run build` (Astro) |

Manual trigger:
```bash
gh workflow run "Deploy Webapp (Flutter Web)" --field environment=dev
gh workflow run "Deploy Admin Dashboard (Vite)" --field environment=dev
gh workflow run "Deploy Website (Astro)" --field environment=dev
```

### 5. Manual Web App Deploy (without CI)

```bash
# Flutter webapp
cd mobile
flutter build web --release \
  --dart-define=ENVIRONMENT=dev \
  --dart-define=API_BASE_URL=$API_BASE_URL \
  --dart-define=COGNITO_USER_POOL_ID=$COGNITO_USER_POOL_ID \
  --dart-define=COGNITO_CLIENT_ID=$COGNITO_CLIENT_ID \
  --dart-define=COGNITO_REGION=eu-north-1
aws s3 sync build/web/ s3://wereda-connect-dev-webapp/ --delete
aws cloudfront create-invalidation --distribution-id <ID> --paths "/index.html" "/flutter_service_worker.js"

# Admin dashboard
cd admin
VITE_API_BASE_URL=$API_BASE_URL \
VITE_COGNITO_ADMIN_USER_POOL_ID=$COGNITO_ADMIN_USER_POOL_ID \
VITE_COGNITO_ADMIN_CLIENT_ID=$COGNITO_ADMIN_CLIENT_ID \
VITE_COGNITO_REGION=eu-north-1 \
npm run build
aws s3 sync dist/ s3://wereda-connect-dev-admin/ --delete
aws cloudfront create-invalidation --distribution-id <ID> --paths "/index.html"

# Marketing website (no env vars needed)
cd website && npm run build
aws s3 sync dist/ s3://wereda-connect-dev-website/ --delete
aws cloudfront create-invalidation --distribution-id <ID> --paths "/index.html"
```

### 6. Android App Release

```bash
cd mobile
# Update version in pubspec.yaml: version: 1.2.0+10
flutter build appbundle --release
# Upload build/app/outputs/bundle/release/app-release.aab to Google Play Console
# Staged rollout: 10% → 50% → 100%
```

---

## CDK Stacks

| Stack | Key | Resources |
|-------|-----|-----------|
| **DatabaseStack** | `{prefix}-db` | 12 DynamoDB tables, 2 S3 buckets (uploads, access-logs) |
| **ApiStack** | `{prefix}-api` | 14 Lambdas, API Gateway, 2 Cognito pools, EventBridge rules, Secrets Manager (prod) / SSM SecureString refs (dev+staging), SSM params |
| **WebStack** | `{prefix}-web` | 3 S3 buckets + 3 CloudFront distributions (website, webapp, admin) |
| **CertificateStack** | `{prefix}-cert` | ACM wildcard cert (`*.weredaconnect.com`) in us-east-1 |
| **MonitoringStack** | `{prefix}-monitoring` | CloudWatch dashboard + alarms. Not deployed in dev (`monitoringEnabled: false` in `infra/lib/config/environments.ts`, saves about $15 a month); `-c monitoringEnabled=true` deploys it there |

Stack source: `infra/lib/stacks/`

### Push notifications (FCM) — Step 5 additions

The buyer match-alert feature adds these resources (full setup + one-time Firebase
steps in **`.ai/push-notifications-setup.md`**):

| Stack | Adds |
|-------|------|
| **DatabaseStack** | `+2` tables (`intents`, `device-tokens`); DynamoDB Stream (`NEW_IMAGE`) on the crops table |
| **ApiStack** | `+2` Lambdas (`device-tokens` → `POST /device-tokens`; `crop-match-stream` stream consumer + crops-stream event-source mapping); IAM referencing the SNS platform application's deterministic ARN |

**One-time prerequisite before deploy** (CloudFormation has no resource for SNS platform
applications): create the Firebase project, then create the SNS Platform Application
`wereda-connect-{env}-fcm` (platform `GCM`) with the FCM v1 service-account credential via
the CLI (runbook §1–§2a). Then `cdk deploy --all`.

---

## DynamoDB Tables (12)

| Table | Partition Key | Sort Key | GSIs | TTL |
|-------|--------------|----------|------|-----|
| `users` | `userId` | — | PhoneIndex, RoleWaredaIndex, FaydaIdIndex | — |
| `crops` | `listingId` | — | — | — |
| `trips` | `tripId` | — | — | — |
| `orders` | `orderId` | — | — | — |
| `deliveries` | `deliveryId` | — | — | — |
| `escrows` | `escrowId` | — | — | — |
| `escrow-audit` | `escrowId` | `timestamp` | — | — |
| `escrow-idempotency` | `idempotencyKey` | — | — | 7 days |
| `payments` | `paymentId` | — | — | — |
| `fraud-signals` | `signalId` | — | — | 30 days |
| `rate-limits` | `key` | — | — | 15 min |
| `sync-metadata` | `userId` | `entityKey` | — | — |

Billing: PAY_PER_REQUEST (on-demand) for all tables.
Removal policy: RETAIN (prod), DESTROY (dev/staging).

ESC-06 adds the sparse `AdminQueueIndex` (`adminQueue` + `adminQueuedAt`) to `orders`: only orders in
the admin stuck-order queue carry the key, so the backfill is quick. CloudFormation adds one GSI per
table per update; do not combine it with another new `orders` index in the same deploy.

---

## API Endpoints

**Base URL**: `https://<api-id>.execute-api.eu-north-1.amazonaws.com` (dev) / `me-south-1` (staging/prod)
**Rate Limit**: 25 req/s sustained, 50 burst (API Gateway level)

### Authentication (public, no JWT required)

| Method | Path | Handler | Purpose |
|--------|------|---------|---------|
| POST | `/auth/register` | RegisterFunction | Phone + password registration with Fayda eKYC |
| POST | `/auth/login` | LoginFunction | Phone + password login (rate-limited: 3 fails = 15min lockout) |
| POST | `/auth/refresh` | RefreshFunction | Refresh expired access token |
| POST | `/auth/logout` | LogoutFunction | Revoke refresh token (requires Bearer token) |
| POST | `/auth/fayda-verify` | FaydaVerifyFunction | Exchange Fayda OIDC auth code for verification token |
| GET | `/health` | HealthCheckFunction | Health check + DynamoDB connectivity |

**Auth request/response shapes:**

```
POST /auth/register
  Request:  { phoneNumber, password, role, woreda, displayName, preferredLanguage, faydaVerificationToken }
  Response: { userId, tokens: { accessToken, refreshToken, idToken, expiresIn }, user: {...} }

POST /auth/login
  Request:  { phoneNumber, password, deviceFingerprint }
  Response: { tokens: { accessToken, refreshToken, idToken, expiresIn }, user: {...} }

POST /auth/refresh
  Request:  { refreshToken }
  Response: { tokens: { accessToken, idToken, expiresIn, tokenType } }

POST /auth/logout
  Request:  { refreshToken }
  Response: { loggedOut: true, message: "..." }

POST /auth/fayda-verify
  Request:  { authorizationCode, state, redirectUri }
  Response: { verified, faydaId, verifiedName, verificationToken, expiresAt }
```

### Data Endpoints (JWT required)

| Method | Path | Handler | Purpose |
|--------|------|---------|---------|
| GET | `/crops` | CropFunction | Browse crop listings (paginated, filterable) |
| GET | `/crops/{id}` | CropFunction | Single crop listing |
| GET | `/trips` | TripFunction | Browse trip listings (paginated, filterable) |
| GET | `/trips/{id}` | TripFunction | Single trip listing |
| GET | `/orders` | OrderFunction | Browse orders |
| GET | `/orders/{id}` | OrderFunction | Single order |
| GET | `/deliveries` | DeliveryFunction | Browse user's deliveries |
| GET | `/deliveries/{id}` | DeliveryFunction | Single delivery (participants only) |
| POST | `/deliveries/{id}/photos` | DeliveryFunction | Upload delivery photo (multipart, max 200KB WebP) |

**Common query params** (GET list endpoints):
`limit` (default 20, max 50), `nextToken` (pagination), `status`, plus entity-specific filters.

**Common response shape** (GET list endpoints):
```json
{ "items": [...], "nextToken": "...", "hasMore": true, "total": 42 }
```

### Sync Endpoint (JWT required)

| Method | Path | Handler | Purpose |
|--------|------|---------|---------|
| POST | `/sync` | SyncFunction | Offline-first batch sync (max 50 ops per request) |

```
POST /sync
  Request:  { syncBatchId, clientId, operations: [
    { operationId, idempotencyKey, entityType, entityId, action, clientVersion, data, timestamp }
  ]}
  Response: { syncBatchId, results: [
    { operationId, status: "success|conflict|error", serverVersion, serverData, message }
  ]}

  Entity types: crop_listing, trip, delivery, order, profile
  Actions: create, update, delete
  Idempotency key: {userId}:{entityType}:{entityId}:{action}:{timestamp}
```

### Escrow/Payment Endpoints (JWT required)

| Method | Path | Handler | Purpose |
|--------|------|---------|---------|
| POST | `/escrow/initiate` | EscrowFunction | Buyer initiates escrow payment |
| POST | `/escrow/release` | EscrowFunction | Release funds to farmer |
| POST | `/escrow/dispute` | EscrowFunction | Raise dispute (within 48h of delivery) |
| POST | `/escrow/refund` | EscrowFunction | Refund to buyer |
| GET | `/escrow/{id}` | EscrowFunction | Get escrow status |
| GET | `/escrow/history` | EscrowFunction | User's payment history (paginated) |

```
POST /escrow/initiate
  Request:  { deliveryId, buyerId, farmerId, amount, currency, idempotencyKey }
  Response: { escrowId, status, amount, commission, farmerPayout, message }

POST /escrow/release
  Request:  { escrowId, trigger, deliveryId, idempotencyKey }
  Response: { escrowId, status: "released", farmerPayout, telebirrRef, releasedAt }

POST /escrow/dispute
  Request:  { escrowId, disputedBy, reason, description, evidenceRefs, idempotencyKey }
  Response: { escrowId, status: "disputed", disputeId, disputeWindowEndsAt }

POST /escrow/refund
  Request:  { escrowId, trigger, reason, idempotencyKey }
  Response: { escrowId, status: "refunded", refundAmount, telebirrRef, refundedAt }
```

**Business rules:**
- Commission: 5% (SSM param)
- Dispute window: 48 hours after delivery confirmation (SSM param)
- Auto-release: After dispute window passes without dispute
- Auto-refund: After 7 days without delivery (SSM param)

### Admin Endpoints (Admin JWT required — separate Cognito pool)

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/admin/dashboard/stats` | Platform statistics |
| GET | `/admin/escrows` | List all escrows |
| GET | `/admin/escrows/held` | Held queue: escrows frozen for fraud review, oldest first, a Query on `StatusExpiresIndex` (FRD-07); release or refund them through `POST /escrow/release` and `POST /escrow/refund` with a reason |
| GET | `/admin/escrows/{id}` | Single escrow details |
| GET | `/admin/escrows/{id}/audit` | Escrow audit trail |
| GET | `/admin/disputes` | List disputes |
| GET | `/admin/fraud-signals` | List fraud signals of one status (`pending` by default, or `reviewed`) from the fraud-signals `StatusCreatedAtIndex`, newest first, with each user's risk score (FRD-07) |
| GET | `/admin/users` | List users |
| GET | `/admin/users/{id}` | Single user details, with `suspendReason` beside the user (FRD-07) and the newest 50 profile edits as `profileHistory` and `profileHistoryMore` (`?profileHistoryBefore={time}`: the 50 before that time, FUP-420, `user-entity.md` 2.5.0), or `profileHistoryHidden` for a deleting or deleted account (FUP-317, `user-entity.md` 2.3.0) |
| GET | `/admin/health/overview` | System health |
| GET | `/admin/compliance/summary` | Compliance metrics |
| GET | `/admin/analytics/revenue` | Revenue analytics |
| GET | `/admin/analytics/transactions` | Transaction analytics |
| GET | `/admin/payouts/manual` | Manual payout queue (ESC-02): settlements the live gateway could not make |
| POST | `/admin/disputes/{id}/resolve` | Record a dispute verdict: `farmer_wins` (action `release`) or `buyer_wins` (action `refund`), admin group only; the hourly sweep settles it (ESC-03) |
| POST | `/admin/fraud-signals/{id}/action` | Review a fraud signal: `approve`, `reject` (suspends the user, `fraud_confirmed`) or `whitelist` (FRD-05) |
| POST | `/admin/users/{id}/action` | Suspend, unsuspend, verify or change role (`fraud_confirmed` is not an accepted suspend reason) |
| POST | `/admin/payouts/{escrowId}/{ref}/complete` | Record an admin-paid manual payout leg (`{externalRef}`, admin group only) |
| POST | `/admin/deliveries/{id}/cancel` | Cancel a delivery picked up and never delivered, once every escrow behind it is settled (`{reason, expectedVersion}`, admin group only; moves no money or order status; FUP-19) |

#### Manual payout queue (live mode runbook, ESC-02)

The live Telebirr gateway has no payout API yet. In live mode (`enableTelebirrLive`)
every release and refund fails closed and the escrow waits in the manual payout
queue. Since ESC-05 an unknown gateway outcome (a timeout, a lost answer, a call that
threw) or a settlement lock older than 15 minutes (a crashed run) also lands here, in
mock mode (`TELEBIRR_MOCK=true`, dev) too.

1. Open the admin app, "Manual Payouts" (`/payouts`). Each row is one payee leg:
   escrow, order, operation (release or refund), reason, payee role, name,
   registered phone and the exact amount. Rows older than 24 hours are flagged.
   The page shows the oldest 50; "Load more" fetches the next 50. Only one
   admin works the queue at a time: there is no claim step, so two admins could
   both pay the same leg in the portal.
2. Check the reason before paying:
   - "Gateway has no payout API" (`PAYOUT_NOT_SUPPORTED`): nothing was paid. Pay
     that amount to that phone in the Telebirr merchant portal.
   - "Gateway returned no reference" (`GATEWAY_REF_MISSING`): the gateway said
     it paid, so the money has probably moved. Find that payment in the portal
     and record its id. Pay only if it is really missing.
   - "Gateway outcome unknown" (`GATEWAY_OUTCOME_UNKNOWN`, ESC-05): the gateway may
     have paid. Search the portal for the gateway reference the row shows
     (`release:<escrowId>`, `release:<escrowId>:trucker` or `refund:<escrowId>`); the row
     also shows how long ago the gateway was called. If it is not there, search
     again later before paying (a payment can show up late). Record its id if you
     find it; pay and record only if it is still missing. In mock mode (dev) no
     money exists: record any reference to close it. A `disputed` escrow in the
     queue (only a lock taken before ESC-03 can put one there) settles without a
     verdict: fix its order and delivery by hand. A row that warns "goes against the
     dispute verdict" (a lock taken before the verdict): do not pay it; check the
     escrow history and settle the case by hand.
   - A refund row that says the delivery was confirmed after the refund was
     queued: the goods arrived. Check with the buyer and the farmer before
     refunding. Queued escrows cannot be disputed (`ESCROW_038`); a delivery
     dispute on one shows up as `dispute_refused_manual_payout` in its audit.
3. Paste the portal's transaction id into "Telebirr transaction ID", click
   "Mark as paid" (or "Record reference") and confirm the amount and phone. The
   last leg of an escrow moves it to `completed` (release) or `refunded`
   (refund); until then the escrow keeps its status and stays locked against any
   other settlement.
4. Errors: `ESCROW_037` bad reference format; `ESCROW_036` the reference was
   already recorded for this escrow (another admin, or a replay with a different
   id); `ESCROW_029` the payee fails the identity gate (phone or Fayda), wait for
   them to verify (the leg stays in the queue and the overdue alarm stays on);
   `ESCROW_035` the leg is not open any more (reload). Refusals are audited as
   `manual_payout_refused`.
5. Alarm: the hourly escrow-cron logs `MANUAL_PAYOUT_OVERDUE` for every pending
   leg queued more than 24 hours ago, which feeds
   `${prefix}-manual-payouts-overdue` (ESC-13, see Monitoring below; it needs a
   subscriber on the alarm topic). The first run that reports a leg also logs
   `MANUAL_PAYOUT_NEWLY_OVERDUE` once for it (FUP-06), which feeds
   `${prefix}-manual-payouts-newly-overdue`, so a new leg notifies even while the
   first alarm is already in ALARM. The cron also logs `ESCROW_MANUAL_PAYOUT_WAITING` for
   every queued escrow a sweep skips, and the service logs
   `ESCROW_MANUAL_PAYOUT_QUEUED` when one enters the queue.

Every step is audited: escrow-audit `manual_payout_queued`, `manual_payout_paid`,
then `release` + `complete` or `refund` with metadata `manual`; transaction-audit
`admin_manual_payout`. A stale lock parked by the hourly recovery step (ESC-05) also
has `stale_lock_parked` just before its `manual_payout_queued` row.

Deploying ESC-05: the first hourly run after the deploy parks every settlement lock
that is already stale in each environment (they were stuck for good before). Count
them first (needs AWS credentials):

```bash
aws dynamodb scan --table-name wereda-connect-<env>-escrows \
  --filter-expression "attribute_exists(settlementLock) AND attribute_not_exists(manualPayout) AND #s IN (:e, :r, :d)" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":e":{"S":"escrowed"},":r":{"S":"dispute_resolved"},":d":{"S":"disputed"}}' \
  --select COUNT
```

Each one shows up in Manual Payouts as `GATEWAY_OUTCOME_UNKNOWN`, raises the
unknown-outcomes alarm once, and the overdue alarm after 24 hours.

### Scheduled Jobs (EventBridge, not HTTP)

| Function | Schedule | Purpose |
|----------|----------|---------|
| EscrowCronFunction | Hourly | Auto-release confirmed escrows, auto-refund expired escrows |
| EscrowCronFunction | Every 6 hours | Reconciliation with Telebirr |
| OrderCronFunction | Hourly | Auto-cancel unpaid expired orders; never fails an order whose verified Telebirr payment is pending in the webhook inbox (ESC-45) |
| TelebirrWebhookFunction (live gateway only) | Every 5 minutes | Replay webhook inbox rows left pending (`{"action":"webhook_inbox_replay"}`, ESC-45) |

---

## Cognito Authentication

**Two separate user pools:**

| Pool | Self-Signup | MFA | Token Validity | Use |
|------|------------|-----|----------------|-----|
| Mobile | Yes (phone) | Optional | Access: 15min, Refresh: 7d | Webapp + mobile app |
| Admin | No | Required (prod) | Access: 15min, Refresh: 7d | Admin dashboard |

**Custom attributes** (mobile pool): `role`, `woreda`, `displayName`, `preferredLanguage`
**Admin group**: `admin` (JWT `cognito:groups` claim)
**Auth flow**: `USER_PASSWORD_AUTH` (phone + password)

---

## GitHub Secrets (13)

Set via `./scripts/setup-gh-secrets.sh --env <env>`:

| Secret | Source |
|--------|--------|
| `AWS_DEPLOY_ROLE_ARN` | IAM OIDC role (auto-created by script); repo-wide, holds the dev role (see "CI deploy role trust (FUP-31)") |
| `API_BASE_URL` | CDK ApiStack `ApiUrl` output |
| `COGNITO_USER_POOL_ID` | CDK ApiStack `UserPoolId` output |
| `COGNITO_CLIENT_ID` | CDK ApiStack `UserPoolClientId` output |
| `COGNITO_ADMIN_CLIENT_ID` | CDK ApiStack `AdminClientId` output |
| `COGNITO_ADMIN_USER_POOL_ID` | CDK ApiStack `AdminUserPoolId` output |
| `COGNITO_REGION` | `eu-north-1` (dev) / `me-south-1` (staging/prod) |
| `WEBSITE_S3_BUCKET` | CDK WebStack output |
| `WEBAPP_S3_BUCKET` | CDK WebStack output |
| `ADMIN_S3_BUCKET` | CDK WebStack output |
| `WEBSITE_CF_DISTRIBUTION_ID` | CDK WebStack output |
| `WEBAPP_CF_DISTRIBUTION_ID` | CDK WebStack output |
| `ADMIN_CF_DISTRIBUTION_ID` | CDK WebStack output |

---

## Lambda Environment Variables

All functions receive:
- `COGNITO_USER_POOL_ID`, `COGNITO_CLIENT_ID`, `COGNITO_REGION`
- `{TABLE}_TABLE` — DynamoDB table names (e.g., `USERS_TABLE`, `CROPS_TABLE`)
- `{PARAM}_PARAM` — SSM parameter names (commission rate, dispute window, escrow timeout)
- `{SECRET}_ARN` — secret references (pagination secret, Fayda secrets): a Secrets
  Manager ARN in prod, an SSM SecureString parameter name in dev/staging (free tier;
  seeded by `scripts/seed-ssm-secrets.sh`, which CI runs before every non-prod deploy).
  The server routes on the value's shape — see
  `specs/decisions/secrets-backend-per-environment.md`.

Dev-only flags (blocked in prod by CDK guard):
- `DEV_FAYDA_BYPASS=true` — skip real Fayda verification
- `TELEBIRR_MOCK=true` — use mock Telebirr gateway
- `FAYDA_MOCK=true`: the mock Fayda eSignet provider is in use (`faydaMode: 'mock'`); also unlocks the web callback pages in `FAYDA_MOCK_WEB_REDIRECT_URIS`
- `FAYDA_SANDBOX=true` + `FAYDA_SANDBOX_REDIRECT_URI`: the real VeriFayda sandbox with its shared test client (`-c faydaMode=sandbox`); the provider is given the test client's redirect and a local relay forwards the callback (`specs/features/fayda-mock-server.md`, "Sandbox mode")

---

## CI/CD Workflows

| Workflow | Trigger | What |
|----------|---------|------|
| `deploy-webapp.yml` | Push to `main` or `release/lite` (mobile/**), to dev; by hand for staging and prod | Build Flutter web, sync to S3, invalidate CloudFront |
| `deploy-admin.yml` | Push to `main` or `release/lite` (admin/**), to dev; by hand for staging and prod | Build Vite, sync to S3, invalidate CloudFront |
| `deploy-website.yml` | Push to `main` or `release/lite` (website/**), dev only | Build Astro, sync to S3, invalidate CloudFront |
| `mobile-tests.yml` | PRs | Flutter analyze + unit/widget tests |
| `server-tests.yml` | PRs | .NET unit + integration tests (LocalStack), AOT validation |
| `infra-tests.yml` | PRs | `npx cdk synth` validation |
| `pr-validation.yml` | PRs | Linting, type checks |

Auth: GitHub OIDC → AWS STS AssumeRoleWithWebIdentity (no stored credentials).

### Pausing the dev auto-deploy (WC-281)

`deploy-server.yml`, `deploy-webapp.yml`, `deploy-admin.yml` and `deploy-website.yml` deploy to dev on
every push to `main` that touches their paths.
While another branch owns dev (the Lite release on `release/lite`), set the repository variable
`DEV_AUTO_DEPLOY_PAUSED` to `true`: the deploy job of those four workflows is then skipped for a push
to `main`. Only main is paused. On `release/lite` the same four workflows deploy to dev on a push to
that branch, as they do on main for the full app.
A manual run (workflow_dispatch) is never paused, so staging and prod deploys work as before, and so
does a deliberate dev deploy.

```bash
gh variable set DEV_AUTO_DEPLOY_PAUSED --body true    # pause
gh variable delete DEV_AUTO_DEPLOY_PAUSED             # resume
```

It must be a repository variable, not an environment one: a job's `if` is evaluated before its
environment is loaded. After resuming, run the four workflows once by hand, because the pushes
that were skipped are not replayed. `deploy-website.yml` is paused the same way once its pause switch
is on main; until then a push to main that touches `website/**` still deploys main's site.

### CI deploy role trust (FUP-31)

The deploy role `wereda-connect-<env>-github-deploy` (`infra/lib/stacks/github-actions-stack.ts`)
trusts one OIDC subject (with `aud` = `sts.amazonaws.com`):

```
repo:mitikutesh/WeredaConnect:environment:<env>:ref:refs/heads/main
```

The dev role trusts a second one (WC-281), for the Lite release that CI deploys to dev from its own branch:

```
repo:mitikutesh/WeredaConnect:environment:dev:ref:refs/heads/release/lite
```

Only a job that runs on `main` (push to main, or a dispatch from main; for dev also `release/lite`)
and sets `environment: <env>` can assume it. Staging and prod trust main only.
A dispatch from another branch, a job without `environment:`, or a job that names
another environment fails at "Configure AWS credentials" with
`Not authorized to perform sts:AssumeRoleWithWebIdentity`.

`main` and `release/lite` carry the same two refs for dev (`deployRefs` in the stack, PR #575), so
deploying the GithubActions stack from either branch leaves the dev trust as it is. Taking
`release/lite` out is a code change, see "Going back to the full app on dev" below.

The main-only rule is only as strong as write control on main. main has no branch protection on
GitHub Free, so a job on any branch that holds `contents: write` and `actions: write` can push to main
and dispatch `deploy-server.yml` there. That is not a regression (the old trust let any branch in
directly); closing it needs branch protection on main, which needs GitHub Pro (open follow-up).

This depends on a repo setting, the OIDC subject template, set on 2026-10-17. GitHub environment
branch rules would do the same job, but on a private repo they need GitHub Pro.

```bash
export GH_TOKEN=$(gh auth token --user mitikutesh) && gh api repos/mitikutesh/WeredaConnect/actions/oidc/customization/sub
# expected:
# {"use_default":false,"use_immutable_subject":false,"include_claim_keys":["repo","context","ref"],"sub_claim_prefix":"repo:mitikutesh/WeredaConnect"}
# PUT body that set it (PUT repos/mitikutesh/WeredaConnect/actions/oidc/customization/sub):
# {"use_default": false, "use_immutable_subject": false, "include_claim_keys": ["repo", "context", "ref"]}
```

Rules:
- Change the trust of every deploy role BEFORE you reset the template to default, opt in to immutable
  subject claims or edit `include_claim_keys`. Otherwise CI cannot assume the role, so it cannot deploy
  the fix either (recovery below).
- Renaming or transferring the repo: GitHub docs say renames and transfers after 2026-07-15 move the repo
  to the immutable subject format (`repo:OWNER@OWNER-ID/REPO@REPO-ID:...`), which cuts CI off. Update the
  trust (and `githubRepo` in `infra/bin/wereda-connect.ts`) first.
- Only `push` and `workflow_dispatch` jobs may get `id-token: write`. Every other event that runs on the
  default branch (`pull_request_target`, `workflow_run`, `schedule`, `issue_comment`, `repository_dispatch`,
  `issues`, `discussion`, `check_suite`, `delete` and so on) runs with ref `refs/heads/main`, so with
  `environment: <env>` such a job matches the trust while handling input from outside.
- `AWS_DEPLOY_ROLE_ARN` is one repo-wide secret and holds the dev role (environment secrets need GitHub
  Pro on a private repo). A dispatch with `environment=staging` or `prod` presents that environment to the
  dev role and fails. CI deploys to staging/prod need their own role ARN first.
- CI only redeploys the dev role. A staging or prod role (or any other role that trusts
  `token.actions.githubusercontent.com`) gets the trust by hand, in CloudShell:

```bash
aws iam list-roles --query "Roles[?contains(to_string(AssumeRolePolicyDocument), 'token.actions.githubusercontent.com')].RoleName" --output text
for e in staging prod; do
  aws iam get-role --role-name "wereda-connect-$e-github-deploy" --query 'Role.AssumeRolePolicyDocument' --output json || echo "$e: no role"
done
e=prod   # repeat for each role that exists
cat > "/tmp/trust-$e.json" <<JSON
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
 "Principal":{"Federated":"arn:aws:iam::471112574693:oidc-provider/token.actions.githubusercontent.com"},
 "Action":"sts:AssumeRoleWithWebIdentity",
 "Condition":{"StringEquals":{"token.actions.githubusercontent.com:aud":"sts.amazonaws.com",
   "token.actions.githubusercontent.com:sub":"repo:mitikutesh/WeredaConnect:environment:$e:ref:refs/heads/main"}}}]}
JSON
aws iam update-assume-role-policy --role-name "wereda-connect-$e-github-deploy" --policy-document "file:///tmp/trust-$e.json"
```

  If the role belongs to a CloudFormation stack (`wereda-connect-<env>-github-actions`), that is drift
  until the stack is next deployed from main, which writes the same trust.

Which subject GitHub really sent (CloudTrail, CloudShell, region of the job):

```bash
aws cloudtrail lookup-events --region eu-north-1 \
  --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity \
  --max-results 5 --output json | jq -r '.Events[].CloudTrailEvent | fromjson | .userIdentity.userName'
```

Rollback and recovery:
- Undo the template change: safe ONLY while every deploy role still has the old wildcard trust
  (`repo:mitikutesh/WeredaConnect:*`), that is before the FUP-31 trust was deployed anywhere.
  `export GH_TOKEN=$(gh auth token --user mitikutesh) && gh api -X PUT repos/mitikutesh/WeredaConnect/actions/oidc/customization/sub --input - <<<'{"use_default": true}'`
- Main can no longer assume the dev role (the exact trust is deployed): put the subject from CloudTrail into
  `/tmp/trust-dev.json` (same JSON as above with `dev`) and run `aws iam update-assume-role-policy` for
  `wereda-connect-dev-github-deploy`, then merge the matching change to `github-actions-stack.ts`.
  Otherwise the next deploy writes the stack's condition back.
- Last resort, when the right subject cannot be found: restore the old wildcard trust on the dev role. This
  reopens the any-branch hole until the exact trust is back, so fix forward right after.

```bash
cat > /tmp/trust-dev-wildcard.json <<'JSON'
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
 "Principal":{"Federated":"arn:aws:iam::471112574693:oidc-provider/token.actions.githubusercontent.com"},
 "Action":"sts:AssumeRoleWithWebIdentity",
 "Condition":{"StringEquals":{"token.actions.githubusercontent.com:aud":"sts.amazonaws.com"},
   "StringLike":{"token.actions.githubusercontent.com:sub":"repo:mitikutesh/WeredaConnect:*"}}}]}
JSON
aws iam update-assume-role-policy --role-name wereda-connect-dev-github-deploy --policy-document file:///tmp/trust-dev-wildcard.json
```

### Lite release on dev (release/lite) (WC-281)

The Lite release (`specs/contracts/lite-mode.md`) is the dev environment as the `release/lite` branch
builds it: `paymentsEnabled: false` and `faydaEnabled: false` on the dev entry of
`infra/lib/config/environments.ts`. It is not an environment of its own. CI deploys it: a commit on
`release/lite` starts `deploy-server.yml`, `deploy-webapp.yml`, `deploy-admin.yml` and
`deploy-website.yml` for dev, by the same path rules as on main (owner's decision, 2026-12-27; the
website since the 2027-01-01 audit, because main's marketing site sells Telebirr escrow and Fayda
checks that the Lite app does not have).

Prerequisites:
- Owner approval for this deploy. It replaces the full app on dev.
- Fresh AWS credentials for the dev account on the machine that runs step 1.
- `release/lite` checked out and up to date, `npm ci` done in `infra/`.
- Main's dev auto-deploy paused (step 0). It needs the pause switch on main (PR #574) merged first.

Step 0, pause main's dev auto-deploy (owner's decision, 2026-12-27). A repository variable; while it is
`true`, a push to `main` skips the deploy job of `deploy-server.yml`, `deploy-webapp.yml`,
`deploy-admin.yml` and `deploy-website.yml` (the website one only once its pause switch is on main,
see step 2). A hand-started run is never paused:

```bash
export GH_TOKEN=$(gh auth token --user mitikutesh)
gh variable set DEV_AUTO_DEPLOY_PAUSED --body true
```

Step 1, once: the dev deploy role must trust `release/lite`. Main carries that trust (PR #575) and
main's own `deploy-server.yml` run applies it, so no local AWS credentials are needed. Until that run
has finished, a run from `release/lite` fails at "Configure AWS credentials". By hand it would be:

```bash
cd infra && npx cdk deploy WeredaConnect-dev-GithubActions --exclusively -c environment=dev
```

After it the dev role trusts `main` and `release/lite`, each only with the `dev` GitHub environment.

Step 2: nothing to do for a normal change, the commit on `release/lite` deploys itself. The first time,
or to redeploy everything, start the four by hand on `release/lite`, environment `dev`, in this order.
Wait for each to finish before the next:

```bash
export GH_TOKEN=$(gh auth token --user mitikutesh)
gh workflow run deploy-server.yml --ref release/lite -f environment=dev
gh workflow run deploy-webapp.yml --ref release/lite -f environment=dev
gh workflow run deploy-admin.yml  --ref release/lite -f environment=dev
gh workflow run deploy-website.yml --ref release/lite -f environment=dev
```

The website step publishes the Lite marketing site (no escrow, Telebirr or verified-identity promise,
the draft Terms page at `/terms/`, the Lite privacy and delete-account pages) to
`https://dev.weredaconnect.com`. It only ever goes to dev: a push deploys to dev, and a dispatch with
`environment=staging` or `prod` fails at "Configure AWS credentials" (the role trust above). Check it
afterwards:

```bash
curl -s -o /dev/null -w '%{http_code}\n' https://dev.weredaconnect.com/terms/      # 200
curl -s https://dev.weredaconnect.com/ | grep -ci 'escrow\|telebirr'                # 0
```

Until the pause switch of `deploy-website.yml` is on main as well, a push to main that touches
`website/**` still deploys main's site over the Lite one. After such a push, run the website line
above again.

The site's main button opens the web app of the environment (`PUBLIC_WEB_APP_URL`, set by the
workflow: `https://dev-app.weredaconnect.com/` for dev). The "Download for Android" button and the
install steps stay hidden until `/downloads/version.json` exists on the website bucket, so they
appear once a release publishes the APK and that file together (WC-280, not built yet). The website
sync leaves `downloads/` alone.

`deploy-server.yml` reads the Lite flags from the CDK config, skips the escrow-cron invoke and runs the
admin API e2e with `--lite`. The web app is built with `--dart-define=LITE=true` and the admin with
`VITE_LITE=true`, because the environment is dev.

What a Lite deploy removes from dev:
- The `escrow`, `escrow-cron`, `telebirr-webhook` and `auth-fayda-verify` Lambdas, with their log
  groups, routes and schedules (`/escrow/*`, `/webhooks/telebirr`, `/auth/fayda-*`, `/user/fayda-*`,
  the admin money routes, the three escrow-cron rules).
- The Fayda mock provider (the `fayda-mock` Lambda) and its codes table.
- The Fayda SSM parameters stay, but their values change to placeholders:
  `/wereda-connect-dev/fayda/client-id` becomes `PLACEHOLDER` and `/wereda-connect-dev/fayda/issuer-url`
  the live default. The signing secret is kept (it is the OTP HMAC key).
- Nothing in the Database stack: every table stays, the escrow and payments tables included.
- No Monitoring stack is built for Lite, and `-c monitoringEnabled=true` is refused.

It adds `POST /contact/reveal`.

> **WARNING: main and Lite cannot both own dev.** Any push to `main` that touches `server/**` or
> `infra/**` (and `mobile/**`, `admin/**`, `website/**` for the web builds and the site) redeploys the
> FULL app to dev: the escrow and Fayda pieces come back and the Lite web builds and website are
> replaced. The role trust does not change: main carries the `release/lite` trust too (PR #575), so
> the next commit on `release/lite` deploys Lite over it again. Step 0 prevents the first half. If
> `DEV_AUTO_DEPLOY_PAUSED` is not `true`, or the pause switch is not on main yet, do not start a
> Lite deploy. A hand-started run from `main` to dev is not paused and has the same effect: after
> one, run step 2 again.

#### Going back to the full app on dev

Do this only with the owner's approval: it replaces Lite on dev with the full app as `main` builds it.
No step needs local AWS credentials. Every step is a pull request or a `gh` command. Do them in order.

Why running main's workflows is not enough:

- The dev deploy role trusts `main` and `release/lite`, and it still trusts both after a deploy from
  main, because main's `infra/lib/stacks/github-actions-stack.ts` lists the same two refs
  (`deployRefs`, PR #575). A deploy from main does not take the trust away.
- On `release/lite` the four deploy workflows (server, web app, admin, website) start on every push to
  that branch (`branches: [main, release/lite]` under `on.push`), and `DEV_AUTO_DEPLOY_PAUSED` only
  stops a push to `main`.

So without steps 1 and 2 the next commit on `release/lite` puts Lite back over the full app, with no
warning.

Step 1, stop `release/lite` from deploying on a push (a pull request into `release/lite`):

- In `.github/workflows/deploy-server.yml`, `deploy-webapp.yml`, `deploy-admin.yml` and
  `deploy-website.yml`, change
  `branches: [main, release/lite]` to `branches: [main]`.
- `infra/test/unit/lite-mode.test.ts` ("the deploy workflows on the release/lite branch") expects the
  two-branch list. Change that expectation in the same pull request, then run
  `cd infra && CI=true npm test`.
- Merging it starts no deploy: GitHub reads the triggers from the pushed commit, and that commit no
  longer names the branch.

After step 1 a push no longer deploys, but a run started by hand on `release/lite` still can.

Step 2, take `release/lite` out of the dev role trust (a pull request into `main`):

- In `infra/lib/stacks/github-actions-stack.ts` make `deployRefs` `["main"]` for every environment.
- Update the two tests in `infra/test/unit/stack.test.ts` that expect
  `refs/heads/release/lite` in the dev trust, then run `cd infra && CI=true npm test`.
- When that `main` is later merged back into `release/lite`, the two dev trust tests in
  `infra/test/unit/lite-mode.test.ts` ("the dev (Lite) role trusts main and release/lite" and "a dev
  that is not Lite trusts the same two branches") fail there. Change them in that merge.
- Merge it while `DEV_AUTO_DEPLOY_PAUSED` is still `true`, so the merge deploys nothing by itself.
  Step 3 applies it.

After steps 2 and 3, a run from `release/lite` fails at "Configure AWS credentials". Skip step 2 only
if Lite is coming back to dev within days; then step 1 is the only lock.

Step 3, deploy the full app from `main` by hand, in this order. Wait for each run to finish before
starting the next:

```bash
export GH_TOKEN=$(gh auth token --user mitikutesh)
gh workflow run deploy-server.yml --ref main -f environment=dev
gh workflow run deploy-webapp.yml --ref main -f environment=dev
gh workflow run deploy-admin.yml  --ref main -f environment=dev
gh workflow run deploy-website.yml --ref main -f environment=dev
gh run list --workflow deploy-server.yml --limit 1    # repeat for the other three
```

`deploy-server.yml` deploys the GithubActions stack first (this is what applies step 2), then the
rest. The `escrow`, `escrow-cron`, `telebirr-webhook` and `auth-fayda-verify` Lambdas, their routes and
schedules and the Fayda mock come back, the Fayda parameters get the full app's values again, and
`POST /contact/reveal` is removed. Main's workflows do not set `LITE` or `VITE_LITE`, so the web app
and the admin are the full ones.

Step 4, check that dev is the full app. No sign-in is needed:

```bash
API=https://vhhm8gh9c1.execute-api.eu-north-1.amazonaws.com
curl -s -o /dev/null -w '%{http_code}\n' "$API/escrow/history"          # expect 401 (Lite answers 404)
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$API/contact/reveal"  # expect 404 (Lite answers 401)
curl -s https://dev.weredaconnect.com/ | grep -ci 'escrow\|telebirr'    # expect above 0 (Lite answers 0)
```

Then open `dev-app.weredaconnect.com` and `dev-admin.weredaconnect.com` with a hard reload (the old
bundle is cached): registration shows the Fayda step, and the admin sidebar lists Escrows, Disputes and
Manual again.

Step 5, resume main's auto-deploy:

```bash
gh variable delete DEV_AUTO_DEPLOY_PAUSED
```

Pushes that were skipped while it was paused are not replayed. Step 3 already deployed the head of
`main`, so nothing is missing.

Step 6, deal with what Lite left on the dev tables. The deploy cleans nothing: Lite and the full app
share every table.

- Accounts registered in Lite have no Fayda link (the Fayda attributes are empty). The full app
  treats them as unverified. How Lite users move to the full app is not decided (`TASK.md`, LITE-03).
- Requests are order rows with no money, in `created`, `accepted`, `settled`, `rejected` or
  `cancelled`. From now on the full app's order rules and screens apply to them. Nobody has tested
  that, so read the open ones before testers use dev again, and cancel them if in doubt.
- Smaller leftovers: `blockedUserIds` on user rows, user reports (`listingType: "user"`) in the
  listing reports queue, `contact_revealed` rows in the transaction audit, and ratings of buyers
  (`rateeRole: buyer`), which the full app never writes.
- Update `STATE.md` (the Lite section) and the Lite rows in `TASK.md`.

To bring Lite back later, undo steps 1 and 2 and follow this runbook from step 0.

---

## S3 Cache Strategy

| File Type | Cache-Control | CloudFront Invalidated |
|-----------|---------------|----------------------|
| Static assets (JS, CSS, images) | `max-age=31536000, immutable` | No (content-hashed) |
| `index.html` | `max-age=0, must-revalidate` | Yes |
| `flutter_service_worker.js` | `max-age=0, must-revalidate` | Yes |
| `flutter_bootstrap.js` | `max-age=0, must-revalidate` | Yes |
| `fayda-callback.html`, `fayda-callback.js` | `max-age=0, must-revalidate` | Yes |

The webapp deploy invalidates `/*`. `version.json` is uploaded but never served: the webapp CloudFront distribution answers `/version.json` with 404 on purpose (T-SEC-05), and the app does not read it. Details: `docs/developer/deployment.md`, "S3 Cache Strategy".

---

## Rollback Procedures

### Lambda Rollback
```bash
aws lambda list-versions-by-function --function-name <name>
aws lambda update-alias --function-name <name> --name live --function-version <prev>
```

### Full Stack Rollback
```bash
git checkout <previous-tag>
cd infra && npx cdk deploy --all --context environment=prod
```

### DynamoDB Rollback
```bash
aws dynamodb restore-table-to-point-in-time \
  --source-table-name <table> \
  --target-table-name <table>-restored \
  --restore-date-time <ISO8601>
```

---

## Monitoring

```bash
# Tail Lambda error logs
aws logs tail /aws/lambda/<function-name> --follow --filter-pattern "ERROR"

# Search specific errors
aws logs filter-log-events \
  --log-group-name /aws/lambda/<function-name> \
  --filter-pattern "NullReferenceException" \
  --start-time $(date -u -v-1H +%s)000
```

Key alarms (CloudWatch). Every alarm notifies the `wereda-connect-<env>-alarms` SNS topic
(the stack outputs its ARN as `AlarmTopicArn`). Without a confirmed subscriber the alarms fire
into nothing. FUP-06: `alarmEmails` in `infra/lib/config/environments.ts` subscribes email
addresses in code (default empty: no subscription is made and one added by hand is left alone).
Use a shared operations address, never a personal one, and set it there rather than with `-c`
(the CI deploy passes only `environment`, so a context value would be dropped by the next
deploy). Each address gets an AWS confirmation mail and receives nothing until it is confirmed.
Check each environment after a deploy (staging and prod; dev only when deployed with
`-c monitoringEnabled=true`):

```bash
TOPIC=$(aws cloudformation describe-stacks --region <region> --stack-name wereda-connect-<env>-monitoring \
  --query "Stacks[0].Outputs[?OutputKey=='AlarmTopicArn'].OutputValue" --output text)
# At least one row whose SubscriptionArn is an ARN, not PendingConfirmation
aws sns list-subscriptions-by-topic --region <region> --topic-arn "$TOPIC" \
  --query 'Subscriptions[].[Protocol,Endpoint,SubscriptionArn]' --output table
```

- Platform: Lambda errors across the critical functions, API Gateway 5xx rate, DynamoDB
  throttles, cold start duration, order-cron errors, auth brute force, escrow dispute rate.
- `<prefix>-escrow-dispute-rate`: more than 5 disputes in one hour. It counts every
  `POST /escrow/dispute` that froze an escrow (the escrow Lambda's `ESCROW`/`DISPUTE` audit line
  with outcome `success`, since FUP-81; a refused request is not counted, a replay of the same
  idempotency key is) and, since FUP-27, every delivery dispute through sync that froze an escrow
  (`DELIVERY_DISPUTE_FROZEN escrowId=.. orderId=.. deliveryId=..` in the sync log group; an escrow
  already disputed, a refused dispute and escrow-cron's freeze of an old disputed trade are not
  counted). First action: look for one account or one trip behind most lines (fraud, or a trucker
  whose deliveries keep failing); the disputes themselves wait for an admin verdict as usual.
- Money (ESC-13; token formats and sources in `specs/contracts/escrow-protocol.md`,
  "Additions in 1.8.1"):

| Alarm | Meaning | First action |
|---|---|---|
| `<prefix>-escrow-settlement-failures` | a release, refund or trucker leg failed, or a sweep hit an exception (`ESCROW_SETTLEMENT_FAILED` in the escrow or escrow-cron log group); a payout queued for an admin (`202 ESCROW_034`) is not counted | find the line by escrowId. `outcome=failed` (a definite refusal, a failure before the settlement lock, or a bookkeeping failure after the payout was recorded: the escrow row is `released` or `refunded`, and the crash recovery completes a `released` one): `release_failed` and `refund_failed`: the next sweep retries; `trucker_release_failed`: the farmer is paid and the escrow stays `released` with `truckerPayoutPending`; the hourly trucker retry pays the leg with the same reference (ESC-04), so do not pay the trucker by hand (`<prefix>-trucker-payouts-overdue` fires if it is still owed after 24 hours). `outcome=unknown`: see the next row |
| `<prefix>-escrow-settlement-unknown-outcomes` | (ESC-05) a line above with `outcome=unknown`: a Telebirr timeout or lost answer, a gateway call that threw, a queue write that failed after the gateway answered, an exception after the settlement lock, or a stale lock parked by the recovery step (`action=stale_lock_parked`); the money may have moved and nothing retries it | never release or refund it by hand. Open Manual Payouts (`/payouts`): the escrow is there as `GATEWAY_OUTCOME_UNKNOWN` (or `GATEWAY_REF_MISSING`), or will be within about 75 minutes. Search the portal for the row's gateway reference, record it if found, pay only if it is still missing (runbook above). `ESCROW_SETTLEMENT_PAID_UNRECORDED` lines in the same log group carry the gateway references of a payout that was made but not recorded |
| `<prefix>-escrow-cron-errors` | escrow-cron was killed (5 minute timeout, out of memory) or crashed; a run killed mid-settlement logs no token; 4 periods of 5 minutes, clears 20 to 25 minutes after the last error | find the failed RequestId (REPORT line, "Task timed out") and the last escrowId it logged. An escrow left holding its settlement lock is parked in Manual Payouts by the next hourly run once the lock is 15 minutes old (ESC-05, `stale_lock_parked` line and the unknown-outcomes alarm); treat it as an unknown outcome |
| `<prefix>-order-escrow-problems` | `ORDER_ESCROW_CREATE_FAILED`, `_LINK_FAILED` or `_REFUND_SCHEDULE_FAILED` in the sync Lambda (since ESC-18 `_REFUND_SCHEDULE_FAILED` also from the Telebirr webhook, for an order cancelled because its listing's stock was gone at funding); since ESC-06 also `ORDER_TRANSPORT_CANCEL_LATE_DELIVERY orderId=.. deliveryId=.. status=..` (a buyer cancelled an accepted order after a transport failure and a delivery that was not pending held its slot right after) and `ORDER_TRANSPORT_CANCEL_PICKUP_REFUSED orderId=.. deliveryId=.. status=..` (a pickup synced after that cancel had already cancelled the delivery: the reverse offline race); since FUP-42 also `QR_GATE_UNDECIDED deliveryId=.. orderId=.. reason=.. detail=..` (a delivery pickup or confirm with no QR on record could not read the escrow that decides whether it needs one; the op is answered `deferred` and is never failed, so only this alarm shows it is stuck) | create self-heals at delivery linkage; link: tie the delivery to the order escrow by hand; refund schedule: set the escrow expiry by hand so the sweep refunds (`reason=no_escrow`: the order is cancelled and its money has no escrow record; refund the Telebirr payment by hand and record it); late delivery: if `status=pickedUp` (or later) the goods left the farm on an order being refunded: call the trucker, farmer and buyer before the refund lands, and decide by hand; `status=unknown`: read the order's `activeDeliveryId` and its delivery; pickup refused: the trucker has the goods of a cancelled order: call the trucker, farmer and buyer and arrange the return or a new order by hand; with `reason=late_pickup_evidence` (ESC-34) the scan reached the server after the pickup judgement: reconcile with the parties, then, while the order is still `accepted` (both present or an unmeasured arrival), re-open it from its transaction page (Pickup judgement, "Re-open the pickup", FUP-287: back to pending with a new deadline, or the handoff confirmed); a no-show judgement is not re-opened there (the refund paths, and a wrong `NO_SHOW` excused on the party's reputation); QR gate undecided: one line is a transient read error that the device's next sync clears; repeated lines for the same `deliveryId` mean the escrows table read keeps failing (read `reason` and `detail`: throttling, IAM, a missing table), fix that and the queued op then passes, or defers on the QR as usual |
| `<prefix>-manual-payouts-overdue` | a manual payout leg (ESC-02) has waited more than 24 hours (`MANUAL_PAYOUT_OVERDUE ... ref=<op>:<leg>`, one line per leg per run); it stays in ALARM while any leg is overdue, so a later leg notifies through the next row instead | open Manual Payouts (`/payouts`), check the reason before paying (runbook above) and record the portal transaction id |
| `<prefix>-manual-payouts-newly-overdue` | (FUP-06) a manual payout leg has just passed 24 hours in the queue (`MANUAL_PAYOUT_NEWLY_OVERDUE escrowId=.. ref=.. ageHours=..` in the escrow-cron log group, once per leg: `ref=<op>:<leg>` from the hourly report for a 1.x payout, the ledger ref with `#` as `.` from the 15 minute ledger sweep). Edge-triggered: it fires even while `manual-payouts-overdue` is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the payout | the same as the row above for that escrow: open Manual Payouts (`/payouts`), check the reason, pay and record. Several legs in one run are one notification, so read the lines. The same leg announced again on a later run means its marker could not be written (a warning line next to it says the newly overdue marker of that escrow was not written, with the exception type): fix the throttling or IAM on the escrows or escrow-ledger table |
| `<prefix>-trucker-payouts-overdue` | (ESC-04) a trucker leg is still owed more than 24 hours after the farmer was paid (`TRUCKER_PAYOUT_OVERDUE escrowId=.. reason=.. ageHours=..` in the escrow-cron log group); the escrow stays `released` and the hourly retry keeps trying | `reason=phone_unverified` or `fayda_required`: ask the trucker to verify; the next hourly run pays the leg (with the live gateway it moves to Manual Payouts). `reason=no_trucker`, `profile_missing` or `trucker_mismatch`: the escrow has no payable trucker. The hourly run copies the truckerId from the order when the delivery names the same trucker; if the order has none, the leg has no payee until ESC-20. Escalate, and never edit the escrow row by hand. `reason=gateway_refused` or `queue_failed`: see the settlement-failures row. It stays in ALARM while any leg is overdue, so a later leg notifies through the next row |
| `<prefix>-trucker-payouts-newly-overdue` | (FUP-436) a trucker leg has just passed 24 hours owed (`TRUCKER_PAYOUT_NEWLY_OVERDUE escrowId=.. reason=.. ageHours=..` in the escrow-cron log group, once per leg: a 1.x leg keyed on `truckerPayoutPendingSince`, a ledger escrow's transport leg on its `releasedAt`). Edge-triggered: it fires even while `trucker-payouts-overdue` is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the payout | the same as the row above for that escrow. Several legs in one run are one notification, so read the lines. The same leg announced again on a later run means its marker could not be written (a warning line next to it says the newly overdue marker of that escrow was not written, with the exception type): fix the throttling or IAM on the escrows table |
| `<prefix>-releases-blocked-overdue` | (FUP-41) a release the payout identity gate blocks has waited more than 24 hours (`RELEASE_BLOCKED_OVERDUE escrowId=.. leg=farmer\|trucker reason=.. ageHours=..` in the escrow-cron log group, one line per escrow per hourly run while it lasts; `ageHours` counts from when the gate first gave that reason). `leg=farmer`: the farmer release (1.x or ledger, or the farmer of a split verdict); `leg=trucker`: the trucker of a split verdict. No money moved; the escrow stays `escrowed` (or `dispute_resolved`) and the sweep tries every hour. Level-triggered: one notification per episode, it clears 75 to 90 minutes after the last line, and a second escrow that becomes overdue meanwhile notifies through the next row | open `/escrows/<escrowId>`: the "Sweep block" row shows the stored reason and since when. `reason=phone_unverified` or `fayda_required`: ask that party to verify the phone or Fayda in the app; the next hourly run pays (with the live gateway it moves to Manual Payouts). `reason=profile_missing`: the payee's account is gone; escalate (FUP-346). A suspended or CRITICAL payee is the `risk-settlement-skipped` row instead. Never edit the escrow row by hand, and never release by hand: an admin release meets the same gate |
| `<prefix>-releases-blocked-newly-overdue` | (FUP-436) a release the payout identity gate blocks has just passed 24 hours (`RELEASE_BLOCKED_NEWLY_OVERDUE escrowId=.. leg=.. reason=.. ageHours=..` in the escrow-cron log group, once per stored block, keyed on `settlementBlockReasonAt`: a reason that changes, or a block stored again after the gate passed, is announced again). Edge-triggered: it fires even while `releases-blocked-overdue` is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the payee | the same as the row above for that escrow. The same block announced again on a later run means its marker could not be written (a stdout line says the newly overdue marker of that escrow was not written, with the exception type): fix the throttling or IAM on the escrows table |
| `<prefix>-ledger-rows-newly-overdue` | (FUP-436) an escrow ledger row has just passed 24 hours open in `pending`, `sent` or `failed` (`LEDGER_ROW_NEWLY_OVERDUE escrowId=.. ref=.. status=.. ageHours=..` in the escrow-cron log group, from the 15 minute ledger sweep, once per row, keyed on its `createdAt`, so a move between those statuses is not announced again). Edge-triggered: it fires even while `ledger-rows-overdue` (the same line without `NEWLY`, every sweep) is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the row | `status=pending`: the payee fails the identity gate (`lastCode` `PAYEE_BLOCKED`) or the sweep cannot call; ask the payee to verify. `status=sent`: the gateway outcome is unknown; do NOT pay by hand, search the merchant portal for the row's `gatewayRef` first. `status=failed`: the gateway keeps refusing; after 3 refusals the row moves to Manual Payouts. Never edit a ledger row or the escrow by hand. A row announced again means its marker could not be written: fix the throttling or IAM on the escrow-ledger table |
| `<prefix>-admin-queue-overdue` | an order escrow held 21 days after funding (ESC-06) has been due in the admin stuck-order queue for 24 hours (`ADMIN_QUEUE_OVERDUE orderId=.. reason=.. ageHours=..`, `ageHours` counts from when it became due); nothing moves the money by itself | open `/transactions/<orderId>` in the admin app (it shows the queue reason and the pickup deadline). Exits by case: **`accepted` past its pickup deadline**: the buyer can cancel in the app for a full refund; ask them to. If the buyer cannot be reached, an admin-group refund (`POST /escrow/refund`, trigger `admin_override`) is safe since ESC-09: it cancels the order (and its pending delivery) first, gives the stock back, then refunds; it refuses with `422` once the goods were picked up. **`pickup_confirmed` or `in_transit`** (goods moving): the buyer or the farmer opens a dispute (`/escrow/dispute`) and the admin verdict settles it (ESC-03), or the delivery gets confirmed. **`disputed` with an `escrowed` escrow** (a legacy order-level dispute) or **`payment_submitted`**: escalate (manual path, ESC-24). **`reason=order_missing`** (the escrow names an order that does not exist): escalate. The entry clears itself within the hour once the escrow is refunded, released, disputed, confirmed or in Manual Payouts. It stays in ALARM while any entry is overdue, so a later entry notifies through the next row |
| `<prefix>-admin-queue-newly-overdue` | (FUP-466) an admin queue entry has just been due for 24 hours (`ADMIN_QUEUE_NEWLY_OVERDUE orderId=.. reason=.. ageHours=..` in the escrow-cron log group, the fields of the row above, with `escrowId=..` for `reason=no_order`). Once per queue entry and due time: keyed on the due time the line counts from (its `adminQueuedAt`, or the later `pickupDeadlineAt` of an `accepted` order). An entry whose deadline a pickup reopen moved, and that goes overdue again, is announced again, as is an escrow queued again. The due time comes from stored times only, so no setting change re-announces anything. Once per capped escrow whose order is missing or that has none, keyed on its hold cap (funding plus 21 days). The marker is on the escrow row (`adminQueueOverdueLoggedFor`), never on the order row the parties sync. Edge-triggered: it fires even while `admin-queue-overdue` is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the entry | the same as the row above for that order. Several entries in one run are one notification, so read the lines. The same entry announced again with no new due time (no pickup reopen, no new queue entry) means its marker could not be written (a warning line next to it says the newly overdue marker of that escrow was not written, with the exception type): fix the throttling or IAM on the escrows table. An entry due from a later deadline is also announced once more when its order leaves `accepted` or its review fails (both count from the queue time) |
| `<prefix>-dispute-verdict-settlement-blocked` | a dispute verdict's settlement failed closed in three of the last four hourly periods (1 hour periods, 3 of 4 datapoints, so sweep jitter that leaves one hour empty does not hide it) (`DISPUTE_VERDICT_SETTLEMENT_BLOCKED escrowId=.. op=.. legs=..` in the escrow-cron log group, ESC-03): `read:<error>` (the order or delivery cannot be read), `cancel:<reason>` or `restock:<reason>` (a `buyer_wins` order could not be cancelled or its stock given back before the refund); no money moved | find the escrow (escrow-audit row `dispute_settlement_blocked` has the legs), fix the cause (Lambda permissions, throttling, the order or listing row), and let the next sweep settle it; it clears once a sweep is no longer blocked |
| `<prefix>-dispute-verdict-order-mismatch` | a dispute verdict was not settled because its order or delivery is in a status the verdict cannot follow (`DISPUTE_VERDICT_ORDER_MISMATCH escrowId=.. op=.. legs=..` in the escrow or escrow-cron log group, ESC-03); usually a dispute raised while the goods were moving, or a `farmer_wins` before delivery; no money moved and the hourly sweep retries | find the escrow by escrowId (the escrow-audit row `dispute_verdict_mismatch` carries the legs). `farmer_wins`: it settles by itself once the delivery is confirmed and the order reaches `delivered`. `buyer_wins` with the goods moving: choose `return_to_farmer` or `delivered_anyway` in Disputes > Awaiting settlement. No goods choice fits (a missing order or delivery row, another verdict on the delivery, an order closed or paid out): choose "Settle as it is" (`settle_as_is`, FUP-64) with a reason; the next sweep settles it. `overrideOrderMismatch` no longer settles a verdict (escrow-protocol 2.21.0). If even `settle_as_is` is refused (`ADMIN_016`: a `farmer_wins` whose goods never left the farm, came back, or whose order shows a payout), escalate |
| `<prefix>-dispute-verdict-wait-overdue` | a `farmer_wins` verdict whose admin chose `wait_for_delivery` has waited seven days or more and its order is still not delivered (`DISPUTE_VERDICT_WAIT_OVERDUE escrowId=.. op=.. ageDays=.. legs=..` in the escrow-cron log group, one line per escrow per hourly sweep, FUP-64); no money moved | open Disputes > Awaiting settlement and the order in `/transactions/<orderId>`: once the goods were picked up and the trucker stopped, choose `settle_now`; otherwise keep waiting. An order cancelled meanwhile alarms on dispute-verdict-order-mismatch instead (`settle_as_is` is the exit). The alarm stays in ALARM while any wait is overdue, so a later wait notifies through the next row |
| `<prefix>-dispute-verdict-wait-newly-overdue` | (FUP-467) a recorded `wait_for_delivery` has just passed seven days (`DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE escrowId=.. op=.. ageDays=.. legs=..` in the escrow-cron log group, the fields of the row above). Once per wait, keyed on `disputeDispositionAt` (else `disputeResolvedAt`). Sending the same wait again is a replay and keeps that time, so it is not announced again; only a wait recorded after a different choice is. Only the hourly sweep's call writes the marker (`disputeWaitOverdueLoggedFor` on the escrow row); an admin's own release or refund of the escrow logs the level line in the escrow log group and never marks it. Edge-triggered: it fires even while `dispute-verdict-wait-overdue` is in ALARM and clears by itself 5 to 15 minutes later; that OK says nothing about the wait | the same as the row above for that escrow. The same wait announced again on a later sweep means its marker could not be written (a stdout line says the newly overdue marker of that escrow was not written, with the exception type): fix the throttling or IAM on the escrows table |
| `<prefix>-dispute-propagation-failed` | (FUP-27) a dispute froze the escrow but its delivery or order did not follow (`DISPUTE_PROPAGATION_FAILED escrowId=.. orderId=.. deliveryId=.. legs=..` in the escrow, sync or escrow-cron log group, one line per failed mirror call; the escrow-audit row `dispute_propagation_failed` has the raw legs). `legs`: `lookup:<error>` or `delivery:<error>` (a read or write failed: throttling, IAM), `order:conflict` (three version conflicts in a row), `order:<code>` (the order write was refused). The money is frozen, so nothing pays out, but the order may still show `delivered` and stay open to ratings | fix the cause first (an IAM or throttling error repeats on the next dispute). Then open `/transactions/<orderId>` in the admin app and check the order and delivery status. Operators cannot re-run the mirror: only a party's repeated dispute does (the buyer or farmer sends `POST /escrow/dispute` again on the disputed escrow, or the app resends the delivery dispute through sync), and that repair is skipped while a manual payout or a settlement lock is open on the escrow. Your lever is the admin verdict (`POST /admin/disputes/{id}/resolve`, ESC-03): it moves the order and the delivery with the verdict, and again before it settles. Never edit the order, delivery or escrow rows by hand |
| `<prefix>-escrow-delivery-stamp-failures` | (ESC-16) a delivery was confirmed but its escrow was not stamped `deliveryConfirmedAt` (`ESCROW_DELIVERY_STAMP_FAILED deliveryId=.. source=sync reason=[..]` when the buyer's confirmation could not stamp it, `... escrowId=.. source=escrow-cron` when the hourly repair failed too). Until the stamp lands the auto-release never pays the farmer or the trucker; with the commitments on the refund sweep does not look at the escrow again before its 21 day cap | `source=sync` alone: wait for the next escrow-cron run, whose order-money sweep stamps it (its summary counts `deliveryStampsRepaired`). `source=escrow-cron`: the repair keeps failing; fix the cause (throttling, IAM on the escrows table) and check the trade in `/transactions/<orderId>`. Never release by hand while the stamp is missing, and never edit the escrow row by hand |
| `<prefix>-order-money-mismatch` | (ESC-09) an order does not show what its escrow's money says and the hourly order-money sweep could not fix it (`ORDER_MONEY_MISMATCH orderId=.. escrowId=.. orderStatus=.. escrowStatus=.. reason=..` in the escrow-cron log group) | `reason=write_failed`: the order could follow but its writes keep failing (throttling, IAM on the orders table); fix the cause, the next hourly run retries. `reason=cannot_follow` (money moved that the order cannot show, for example a refund behind a `delivered` order) or `order_ahead` (the order is `disbursing` or `settled` over money that did not move): logged once per escrow (escrow-audit row `order_money_mismatch` or `order_money_ahead`, and a row on the order's timeline in `/transactions/<orderId>`); read the escrow audit, never edit the order or escrow rows by hand, escalate (FUP-16 admin actions). `reason=sweep_truncated`: a sweep cycle (several runs of 30 s or 2,000 orders each, resumed from a cursor) is still unfinished 24 hours after it started: check escrow-cron duration and throttles; persistent, it needs ESC-16's deadline index. `reason=sweep_failed`: a page query failed (throttling, permissions) |
| `<prefix>-risk-settlement-skipped` | (FRD-03, FUP-29, FUP-176) the fraud risk gate left money unmoved (`RISK_SETTLEMENT_SKIPPED escrowId=.. sweep=.. reason=.. holdReason=..` in the escrow-cron log group, one line on every run that asks). Two sources: a settlement sweep left an escrow unsettled (`sweep=auto-release`, `auto-refund` or `dispute`; `reason=flag_off` while `FRAUD_HOLD_ENABLED` is off), or the payout gate (escrow-protocol 2.6.0) left a farmer or trucker leg unpaid (`sweep=payout-farmer` or `payout-trucker`, `reason=payee_flagged`). `holdReason` says why: `fraud_confirmed` (rejected in Fraud Review), `account_suspended` or `risk_critical`. No money moved | find the party from the escrow in the admin app. Exits: unsuspend the party if the suspension was not about fraud, or review the signals behind the tier in Fraud Review (approve the false ones); the next run settles or pays as before. A skipped sweep can also be settled by hand (`POST /escrow/release` or `/escrow/refund`, admin group); a blocked trucker leg on a `released` escrow waits for the unsuspend or the review (FUP-175). `reason=user_read_failed` or `score_unavailable`: a party row or risk score could not be read (IAM, throttling on the users or fraud-signals table); fix the cause and the next run decides again |
| `<prefix>-order-deadline-refund-stalled` | (FUP-231) an order cancel or refund the crons keep retrying, a line in three of the last four hourly periods (one metric, `OrderDeadlineRefundStalled`): `ORDER_DEADLINE_ROW_FAILED orderId=.. reason=[..]` (order-cron, every 15 minute run: a due order's deadline decision throws and the row stays due), `ORDER_DEADLINE_REFUND_WAITING orderId=.. cancelReason=.. reason=escrow_busy\|escrow_changed` (order-cron, FUP-210: a paid order's deadline cancel waits because its refund cannot be armed with it; nothing is written and the row comes back an hour later) and `ORDER_STOCK_RESTORE_FAILED orderId=.. listingId=..` (escrow-cron: a cancelled order's quintals could not go back on its listing, so the hourly sweep defers its refund). The buyer is still waiting for the cancel or the refund | read the lines: one `orderId` again and again is one stuck order, many ids are a shared cause. Row failed: the exception type names it (throttling, IAM, a table missing from the order-cron env); fix it and the next run decides the row. Refund waiting: open `/transactions/<orderId>`; `escrow_busy` means the money is disputed, under a settlement lock or in Manual Payouts: settle that first (the dispute verdict, the payout) and the next look cancels and arms the refund in one write. Stock restore failed: `reason=restock:conflict` is a listing that keeps changing, `restock:[<exception>]` a failed write; check the listing row and the crops table grants. Fix the restore rather than refunding by hand (a refund by hand leaves the quintals off the listing), and never edit the order, escrow or listing rows by hand |
| `<prefix>-order-deadline-unstamped` | (FUP-255) any line in an hour (one metric, `OrderDeadlineUnstamped`): `ORDER_DEADLINE_STAMP_FAILED orderId=.. reason=[..]` (raw stdout of `OrderRepository`, in the log group of any Lambda that writes orders: admin, deliveries, escrow, escrow-cron, messages, order-cron, orders, reputation-stream, sync, and the webhook when live: the row's next deadline was not stamped, so the order is off `DeadlineIndex` and no sweep sees it until the repair) or `ORDER_DEADLINE_REPAIR_FAILED reason=[..]` (order-cron: the repair pass `commitment_deadlines` runs once a day per container threw; every 15 minute run tries again). A failed stamp with a failing repair leaves a paid order's farmer, trucker or buyer deadline unsettled | stamp failed: the exception type names the cause (throttling, IAM, a table missing from that Lambda's env); fix it, then invoke order-cron with the payload `{"body":"{\"action\":\"deadline_repair\"}"}` (the invoke of section 3e) and check its summary stamped the order. Repair failed: fix the cause and the next run repairs; with both lines, invoke the repair by hand once the fix is in. Never edit the order rows by hand |
| `<prefix>-order-deadline-stuck` | (FUP-255) a due order deadline the commitment sweep could not act on, a line in three of the last four hourly periods (`OrderDeadlineStuck`): `ORDER_DEADLINE_STUCK orderId=.. kind=.. at=..` (order-cron: the row was due and the sweep decided nothing, so it moved it one hour on). The party the deadline protects is still waiting | read the lines: one `orderId` again and again is one stuck order. Open `/transactions/<orderId>` and check its status, escrow and the `kind`; fix what holds it (a dispute, a settlement lock, a row another write keeps changing) and the next run decides it. Never edit the rows by hand |
| `<prefix>-delivery-photo-keep-failed` | (FUP-405) three or more lines in 15 minutes (`DeliveryPhotoKeepFailed`): `DELIVERY_PHOTO keep failed for <deliveryId>: [<exception>]` (sync: the attach could not copy an uploaded handoff photo from `uploads/photos/` to `evidence/photos/`, answered `deferred`, and the phone retries). Every handoff photo waits until the copy works | check the sync Lambda's grants on the uploads bucket (read on `uploads/photos/*`, put on `evidence/photos/*`), the bucket policy and the exception type (`AccessDenied`, throttling). The photos attach on their own at the phones' next sync once it works; nothing to replay |


ESC-10 lines on these alarms (escrow-cron log group; `specs/contracts/escrow-protocol.md`, "Additions in 1.15.0"):

- `ESCROW_SETTLEMENT_FAILED escrowId=- action=sweep_truncated code=<sweep>:<pages|rows|time>` (settlement failures): a
  paged sweep (`release_query`, `refund_query`, `dispute_query`, `reconciliation`, or the trucker retry's
  `trucker_retry_query:500`) stopped at its budget, so rows behind the stop wait. `time` once after a slow run is
  harmless; on every run, the partition has outgrown the budget: count the rows (scan in the ESC-10 PR body) and escalate
  (ESC-16's deadline index is the fix). Never raise the Lambda timeout instead.
- `ESCROW_SETTLEMENT_FAILED escrowId=<id> action=auto_release_blocked|auto_refund_blocked code=<op>:trade:<reason>`
  (settlement failures, once per escrow and reason): the order and delivery check stopped a release or refund. The
  escrow's audit trail has the row with `orderStatus` and `deliveryStatus`. `repo_unavailable`: the escrow-cron
  Lambda lacks `DELIVERIES_TABLE` or `ORDERS_TABLE` (deploy). `dispute_resolved`, `order_<status>`,
  `delivery_<status>`, `delivery_missing`, `order_missing`, `double_escrow`, `freeze_*`: the trade and the money
  disagree; decide in the admin app, never by editing the escrow row. `delivery_moving`: goods are on the road
  behind an order that ended; a dispute and its verdict settle it. `double_escrow` (an `/escrow/initiate` escrow
  next to the order's own escrow, which holds or paid the money, a `completed` one included since FUP-41): open
  `/escrows/<escrowId>`; the "Second payment for this order" card refunds this escrow to the buyer (admin group, a
  reason, a confirm step). The order, its delivery and the order's own escrow do not change. With the live gateway
  the refund waits in Manual Payouts like any refund. A second escrow blocked before the FUP-41 deploy with another
  reason (for example `order_settled` next to a `completed` order escrow) is blocked again as `double_escrow` on the
  next run (one more alarm line) and the page offers the same card.
- `ESCROW_SETTLEMENT_FAILED escrowId=<id> action=reconciliation_exception`: one initiated escrow's cancel failed; the
  next reconciliation retries it.
- `ADMIN_QUEUE_OVERDUE orderId=- reason=no_order ageHours=<n> escrowId=<id>` (admin queue overdue): an
  `/escrow/initiate` escrow without an order has held goods on the road for 21 days plus 24 hours; there is no
  queue entry. Open the escrow by id; a dispute and its verdict, or a confirmed delivery, end it. The first run that
  reports it also logs `ADMIN_QUEUE_NEWLY_OVERDUE` with the same fields (admin queue newly overdue, FUP-466).
- `ESCROW_RELEASE_BLOCKED escrowId=<id> code=ESCROW_029` (Information, no alarm): the farmer must verify (phone or
  Fayda); the next hourly run pays once they have. Audited once per reason (`release_blocked_kyc`). Once the same
  reason is 24 hours old the release logs `RELEASE_BLOCKED_OVERDUE` every run (alarm row above, FUP-41).

Order notifications (ESC-21; contract `specs/contracts/notifications-api.md`). The
`<prefix>-order-notify-stream` Lambda reads the orders, deliveries and escrows streams, writes each
party's inbox row, then sends the FCM message. A lost FCM message is not alarmed (the inbox and the
app's Action-needed cards still show it); a lost inbox row is:

| Alarm | Meaning | First action |
|---|---|---|
| `<prefix>-notify-dlq-messages` | a stream batch failed every retry (3 attempts, bisected) or aged past 24 hours, and its shard and sequence range landed in `<prefix>-notify-dlq`. The message holds that metadata, not the records, and stream retention is 24 hours, so the records cannot be replayed from the queue | read the stream Lambda's log group for the failing record (inbox write or rule error) and fix the cause. The parties still see the order state in the app; their inbox misses those rows. Delete the queue messages once handled |
| `<prefix>-notify-stream-iterator-age` | the stream Lambda is more than 15 minutes behind on a stream: it keeps failing a batch, is throttled, or the table had a burst | check the Lambda's errors and throttles; a poison record retries until it is bisected out or 24 hours old (then it goes to the queue above) |
| `<prefix>-notify-stream-errors` | the stream Lambda crashed or timed out (30 s); a failed record reported back to Lambda is not an error | find the RequestId in the log group and fix the cause; Lambda retries the batch |

Live Telebirr webhook (ESC-45; only with `enableTelebirrLive`; contract `escrow-protocol.md` "Additions in 1.16.0",
decision record `specs/decisions/telebirr-webhook-delivery-and-recovery.md`):

| Alarm | Meaning | First action |
|---|---|---|
| `<prefix>-order-payment-problems` with `reason=replay_exhausted` | a verified order payment was replayed 8 times (about 4 h 20 min) and never applied; its inbox row is in the `exhausted` partition of `InboxReplayIndex` and the order hold lapses within about 75 minutes, after which the hourly order cron can fail the order | read the line's `cause=`, fix it (permissions, throttling, a bad row), then requeue the row (below) before the hold lapses. To refund instead, first read the order: if its `telebirrPaymentOrderId` is this payment it is funded, never refund it; refund only once the order has left that payment attempt |
| `<prefix>-order-payment-problems` with `ORDER_PAYMENT_QUERY_UNRESOLVED` (escrow-cron) | (FUP-37) the 15-minute queryOrder reconciliation (`order_payment_reconcile`) asked Telebirr about a checkout of an order near or past its payment deadline and the answer settled nothing: a gateway error (`error=`), a payment still payable or refunded (`state=Pending`, `Refunded`), an unknown status, a paid answer without its payment id or that could not be written to the inbox, or more than 10 checkouts in the attempt. The order stays `payment_submitted` and is asked again every run; `reason=gave_up` a day past the deadline means the order may now fail (escrow audit `order_payment_query_gave_up`) | look up the line's `merchOrderId` in the merchant portal. Not paid: nothing to do (it fails after a `not_paid` verdict, or after `gave_up`). Paid: a later run hands it to the inbox, which funds the order; after `gave_up`, refund it by hand only once the order has left that payment attempt, and never if the order's `telebirrPaymentOrderId` is this payment. A gateway error on every line: check the Telebirr credentials, the egress IP and the token |
| `<prefix>-order-payment-problems` with `ORDER_PAYMENT_QUERY_OVERDUE` (order-cron) | (FUP-37) an order with a Telebirr checkout is more than 2 hours past its payment deadline with no current queryOrder verdict on its checkout slot, so the hourly payment-failed step keeps waiting: the reconciliation is not reaching it | check the rule `<prefix>-escrow-cron-payment-reconcile` and the escrow-cron log group (`ORDER_PAYMENT_RECONCILE_RUN` with `truncated=true`, `ORDER_PAYMENT_RECONCILE_UNCONFIGURED`, "could not be read"). A paid checkout found by the reconciliation shows as `ORDER_PAYMENT_RECONCILED` and is funded by the inbox sweep |
| `<prefix>-telebirr-inbox-replay-stalled` | no `TELEBIRR_INBOX_REPLAY_RUN` line in the webhook log group for 30 minutes: the 5-minute rule is disabled, the Lambda fails, or the `InboxReplayIndex` query fails | check the rule `<prefix>-telebirr-inbox-replay`, the webhook log group ("inbox index could not be read") and the index; pending payments are not applied until it runs again |
| `<prefix>-telebirr-webhook-5xx` | (FUP-39) the webhook route answered 5 or more `5xx` in 15 minutes. One `500` is normal (ESC-45 D1: a verified payment not yet recorded or applied, so Telebirr sends it again, and the inbox sweep applies it); five means several payments failing, or one failing again and again | in the webhook log group: `ORDER_PAYMENT_UNPROCESSED` (no inbox row; `order-payment-problems` fires too), `ORDER_PAYMENT_REPLAY_PENDING` (the sweep retries; find the shared cause, such as throttling or permissions), "answered 500 for a retry" (the `/escrow/initiate` path, no inbox row), or no line for the request (API Gateway could not invoke the Lambda: check the route's integration, the Lambda permission and throttling in the access log `/aws/apigateway/<prefix>-http-api/access`, `routeKey` `POST /webhooks/telebirr`). A payment with no inbox row comes back only through Telebirr's retries, whose schedule is undocumented |
| `<prefix>-telebirr-webhook-errors` | (FUP-39) the webhook Lambda failed: a crash, the 15 second timeout or an out-of-memory kill, on the public route or the 5-minute replay sweep; a deliberate `500` never counts; 3 periods of 5 minutes, it clears 10 to 15 minutes after the last error | find the RequestId in the webhook log group (REPORT line, "Task timed out"), fix the cause, then check `order-payment-problems` and the `exhausted` partition of `InboxReplayIndex` |
| `<prefix>-telebirr-webhook-throttles` | (FUP-39) the webhook Lambda was throttled: more invocations at once than its concurrency allows (reserved 10 outside dev, the account limit in dev), on the public route or the replay sweep. A throttled notification never ran and is recorded nowhere; a throttled sweep run is retried by Lambda. 3 periods of 5 minutes, it clears 10 to 15 minutes after the last throttle | check the webhook Lambda's `ConcurrentExecutions` and the access log for a burst on `POST /webhooks/telebirr` (a flood is refused by the signature check but still uses concurrency); raise the reserved concurrency only for real payment volume; then check `order-payment-problems` |

Since FUP-39 the API-wide `<prefix>-high-api-5xx-rate` alarm leaves the webhook route out (detailed
metrics on that one route only, subtracted from the API totals), so a webhook `500` no longer pages it;
the three alarms above watch the route. A broken route integration or invoke permission (API Gateway
never reaches the Lambda, so no Lambda error or throttle) is seen only by the 5xx volume alarm: at one
or two payments per 15 minutes it does not page.

**After the first deploy with the live gateway on**, check that the route's metrics exist under the
dimensions the alarms read. Send one request to the webhook first (a real payment, or an empty `POST`,
which the webhook refuses with `200`); a new metric can take up to 15 minutes to be listed:

```bash
aws cloudwatch list-metrics --namespace AWS/ApiGateway --metric-name Count \
  --dimensions Name=ApiId,Value=<apiId> Name=Resource,Value=/webhooks/telebirr
```

The result must show the dimensions `Method=POST` and `Stage=$default` next to that `Resource`. If it is
empty or the values differ, two alarms degrade with no error anywhere: `<prefix>-high-api-5xx-rate`
subtracts nothing and pages on the webhook's deliberate `500`s again (as before FUP-39; it never hides
another route's `5xx`), and `<prefix>-telebirr-webhook-5xx` never fires. Fix the dimension values in
`webhookRouteMetric` (`infra/lib/stacks/monitoring-stack.ts`) to match what the command shows.

```bash
P=wereda-connect-dev   # or -staging, -prod

# Rows given up by the sweep (oldest first)
aws dynamodb query --table-name "$P-escrow-idempotency" --index-name InboxReplayIndex \
  --key-condition-expression "inboxReplay = :x" \
  --expression-attribute-values '{":x":{"S":"exhausted"}}'

# Requeue one row after fixing the cause (the next 5-minute run replays it and holds the order again)
aws dynamodb update-item --table-name "$P-escrow-idempotency" \
  --key '{"idempotencyKey":{"S":"webhook-inbox:<merchOrderId>:<paymentOrderId>:Completed"}}' \
  --update-expression "SET inboxReplay = :p, replayAttempts = :z, inboxReplayAt = :now" \
  --condition-expression "inboxReplay = :x" \
  --expression-attribute-values "{\":p\":{\"S\":\"pending\"},\":z\":{\"N\":\"0\"},\":x\":{\"S\":\"exhausted\"},\":now\":{\"S\":\"$(date -u +%Y-%m-%dT%H:%M:%S.0000000Z)\"}}"
```

The settlement-failure, the unknown-outcome, the verdict-mismatch, the dispute-propagation, the trucker-payouts and the two queue alarms evaluate 5 periods of 15 minutes, so an
hourly producer keeps them in ALARM without flapping; they clear by themselves 75 to 90
minutes after the last line. The newly overdue twins (FUP-06, FUP-436, FUP-466, FUP-467: manual payouts, trucker
payouts, releases blocked, ledger rows, the admin queue, dispute waits) evaluate 2 periods of 5 minutes on a line
logged once per item, so each new overdue item
notifies within minutes, also while its level alarm is in ALARM, and they clear 5 to 15 minutes later.
Order escrow problems uses one 15 minute period. The settlement-blocked and
order-deadline-refund-stalled alarms (FUP-231) and order-deadline-stuck (FUP-255) need a line in three of four
1 hour periods, so one failed run never fires them; they clear once fewer than three of the last four hours have
a line. Order-deadline-unstamped (FUP-255) fires on any line in an hour and clears the next quiet hour.
`DELIVERY_FIELD_DROPPED` (FUP-267, sync: a `gpsPickup` or `gpsDropoff` a crafted client sent outside its own
handoff, dropped) is counted as `DeliveryFieldDropped` with no alarm: a crafted client controls its volume.

Synthetic test of the money alarms (after a deploy; needs AWS credentials, see the script
header for the exact permissions):

```bash
# Read-only: deployed filter patterns match the server's exact lines, alarm shapes, current states
scripts/money_alarms_synthetic.sh --env dev

# Fire every money alarm once from synthetic log lines plus one failed escrow-cron invocation
# (no money moves; subscribers get one ALARM and later one OK per alarm), then wait for them to clear
# (up to 2 hours). An alarm already in ALARM is reported as not proven and the run fails.
scripts/money_alarms_synthetic.sh --env dev --fire --wait-clear
```

Fraud signals and risk alarms (FRD-16; design, metrics and cost in
`specs/architecture/fraud-detection-architecture.md` section 23.1). The dashboard row "Fraud Signals"
shows the 15 minute total with its anomaly band, the signal types (metric `FraudSignalsByType`,
dimension `SignalType`) and the risk lines:

| Alarm | Meaning | First action |
|---|---|---|
| `<prefix>-fraud-signal-volume-spike` | (composite of `-fraud-signal-volume-anomaly` and `-fraud-signal-volume-floor`, which notify nothing themselves) the fraud signal rows written in one 15 minute period (`FRAUD_SIGNAL_RECORDED` lines) are above the learned band and at least 10; each row is one user, one type, one hour | find the type in "Fraud Signals by Type". One type from many users after a release (`ROLE_FORBIDDEN`, `IMMUTABLE_FIELD_CHANGE`, `STALE_VERSION_BURST`, `QR_HANDOFF_FAILURE`, `HANDOFF_FIELD_DROPPED`): a client bug, roll it back. New accounts, a relationship type or `IDOR_CREATE_CONFLICT` probes: open Fraud Review. A run of `scripts/e2e_fraud_personas.py` or the synthetic script fires it too. Nothing acts automatically on this alarm; the per-user risk tiers do |
| `<prefix>-risk-score-unavailable` | a risk score read failed (`RISK_SCORE_UNAVAILABLE userId=.. error=..`); at a sync or escrow gate the user was scored LOW (only the baseline step-up applied), in a sweep the escrow was skipped | `error=EmptyUserId`: a caller bug. Otherwise check throttling on the fraud-signals table, the Lambda role's `dynamodb:Query` and its `FRAUD_SIGNALS_TABLE` |
| `<prefix>-risk-score-truncated` | a user's signal rows did not fit in `RISK_MAX_PAGES` pages, so the user is CRITICAL (held, `FRAUD_ACCOUNT_HELD`) | Fraud Review: reject if it is abuse. Honest rows (a client bug): raise `RISK_MAX_PAGES` (at most 10) on sync, escrow, escrow-cron and admin; otherwise the tier holds until rows leave the 30 day window. Never delete rows by hand |
| `<prefix>-risk-score-unknown-record` | a score read counted rows with an unknown `recordType` as signals | deploy one server build to every Lambda; a kind not in section 20 of the fraud spec: find who wrote it |
| `<prefix>-risk-hold-order-mismatch` | an admin refund of a held escrow was refused (422) because its order cannot follow it (`RISK_HOLD_ORDER_MISMATCH escrowId=.. heldFor=.. legs=order:<status>`); nothing moved | open `/transactions/<orderId>`, reconcile the order with the parties, then release instead (goods delivered) or refund again once the order can be cancelled |
| `<prefix>-risk-table-unconfigured` | escrow-cron's settlement gate reads no risk tier (`FRAUD_SIGNALS_TABLE` empty), so a CRITICAL party is paid as if LOW; logged once per hourly run | check the escrow-cron configuration and deploy the api stack |
| `<prefix>-outcome-label-failed` | (FUP-142) an FRD-18 outcome label row was not written (`OUTCOME_LABEL_FAILED case=.. outcome=.. caseId=.. error=..` in the admin, escrow or escrow-cron log group); the decision itself stands, only the label is missing from `scripts/export_outcome_labels.py` | check throttling and `dynamodb:PutItem` on the transaction-audit table and the Lambda's `TRANSACTION_AUDIT_TABLE`. A dispute verdict heals when the admin sends the same verdict again; a Fraud Review decision or a held exit does not repeat: once the cause is fixed, run `scripts/backfill_outcome_labels.py --env <env>` (dry run, then `--apply`; `.ai/testing.md`, "Outcome label backfill"), which writes the missing labels and skips the ones already there |
| `<prefix>-label-snapshot-failed` | (FUP-158) a Fraud Review label was written without its FRD-20 feature snapshot (`LABEL_SNAPSHOT_FAILED` in the admin log group): `userId=.. error=..`, a snapshot read failed (the user's fraud-signals rows, the users row or the role's escrow index); `caseId=.. stage=write error=..`, the label row was refused with the snapshot and written again without it. The decision and its label stand | check throttling and the admin Lambda's `dynamodb:Query` on fraud-signals and the escrows party indexes and `GetItem` on users; for `stage=write`, the row's size. Nothing backfills a snapshot (it is the state at decision time), so note the time; a steady rate thins the FRD-20 dataset |
| `<prefix>-reputation-fraud-hook-failed` | (FUP-201, ESC-33; only with `reputationPenalties` on) a fraud signal a recorded reputation event should have written was lost (`REPUTATION_FRAUD_HOOK_FAILED hook=reliability\|buyer_decline\|repeat_restriction code=.. [..]` in the reputation-stream or order-cron log group). The event and its points stand; the hook never runs again for it | fix the cause: throttling or IAM on the fraud-signals table (`PutItem`, `Query`) or the orders `BuyerIdCreatedAtIndex`, or `FRAUD_SIGNALS_TABLE` or `ORDERS_TABLE` missing from the Lambda. The line has no ids: if the party matters, find the event by its code and time in the admin reputation history and review the party in Fraud Review by hand |

`CLEAN_DELIVERY_CREDIT_FAILED` (FRD-10) is a dashboard metric only, by design (a lost credit only leaves a party's
risk score higher), counted in the escrow-cron and (FUP-155) admin log groups. escrow-cron's next hourly run tries its
own failures again from the journal. The admin's (the credit after a manual payout close, `escrowId=..` in the line)
is not retried, and neither is a credit an admin Lambda timeout cut off after the close: to heal one, record the same
leg again with the same reference (`POST /admin/payouts/<escrowId>/<leg>/complete` with `{"externalRef": "<ref>"}`
as an admin-group user; it answers `Already recorded`, moves no money and writes only the missing credit rows). The
admin page lists only open legs, so this is an API call. The attribution guard's
`FRAUD_ATTRIBUTED_SIGNAL_SKIPPED signalType=.. reason=..` (FUP-201, sync) is a dashboard metric only too: the graph "Attributed Signals Skipped by
Reason (hourly)" counts each reason; a rising `SourceCapped` or `TargetCapped` is one buyer, or a ring, hammering one
trucker (open Fraud Review on that trucker's `GPS_ANOMALY` rows). The risk alarms use the
money alarm shape (clear 75 to 90 minutes after the last line); the spike clears 15 to 30 minutes after
the burst. The spike needs a trained anomaly model, so fire it a day or more after the first FRD-16
deploy.

```bash
# Read-only: deployed filters match the server's exact lines (bare and behind the runtime prefix),
# the per-type dimension, the spike alarm's wiring, alarm and anomaly model states
scripts/fraud_alarms_synthetic.sh --env dev

# Fire every fraud alarm once (30 synthetic signal lines plus one line per risk alarm; no
# fraud-signals row, no money), then wait for them to clear (up to 2 hours)
scripts/fraud_alarms_synthetic.sh --env dev --fire --wait-clear
```

---

## Troubleshooting

| Error | Fix |
|-------|-----|
| `UPDATE_ROLLBACK_COMPLETE` | `cdk destroy <stack>` then redeploy |
| Insufficient permissions | Verify `aws sts get-caller-identity`; need CF/Lambda/APIGW/DDB/S3/IAM:PassRole |
| Lambda not updating | Force: `aws lambda update-function-code --function-name <name> ...` |
| GitHub Actions "Credentials could not be loaded" | Run `./scripts/setup-gh-secrets.sh` |
| "Not authorized to perform sts:AssumeRoleWithWebIdentity" | Run from `main`, the job must set `environment:` (dev only while the ARN secret is the dev role), check the OIDC subject template: see "CI deploy role trust (FUP-31)" |
| Webapp "App setup incomplete" | `API_BASE_URL` / `COGNITO_*` secrets are empty |
| Admin loads without login | `VITE_COGNITO_*` secrets missing |
| CloudFront stale content | `aws cloudfront create-invalidation --distribution-id <ID> --paths "/*"` |

---

## Key File Paths

| Category | Path |
|----------|------|
| CDK entry point | `infra/bin/wereda-connect.ts` |
| CDK stacks | `infra/lib/stacks/` |
| CDK constructs | `infra/lib/constructs/` |
| Environment config | `infra/lib/config/environments.ts` |
| Lambda bootstrap | `server/src/Program.cs` |
| Lambda handlers | `server/src/Functions/` |
| Business logic | `server/src/Services/` |
| DynamoDB repos | `server/src/Data/` |
| API contracts | `specs/contracts/` |
| Deploy script | `scripts/deploy.sh` |
| GH secrets script | `scripts/setup-gh-secrets.sh` |
| CI/CD workflows | `.github/workflows/` |
| Deployment guide | `docs/developer/deployment.md` |

---

**Last Updated**: 2026-03-07
