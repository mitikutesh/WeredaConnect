# Operations and configuration

What this chapter covers: every switch that changes how the platform behaves and where it is set, the parameters and secrets the server reads, the scheduled jobs, tables, functions and queues, the limits that protect the API, the alarms and what to do when one fires, backups and retention, how each environment is deployed and rolled back, and the operator questions the repository answers.

Names below use the prefix `wereda-connect-{env}`, where `{env}` is `dev`, `staging` or `prod`. A function called `sync` is the Lambda `wereda-connect-dev-sync` in dev, and so on.

## 1. Where configuration lives

There are five places a setting can come from. Each table in this chapter says which one.

| Place | What is there | How to change it |
|-------|---------------|------------------|
| `infra/lib/config/environments.ts` | One block per environment (dev, staging, prod): region, domains, feature flags, alarm emails, Telebirr and Fayda settings. | Edit the file in a reviewed pull request and deploy that environment. The CI deploy passes only `environment`, so this file is the durable place for a setting. |
| CDK context (`-c name=value` on `cdk deploy`) | One-deploy overrides: `environment`, `monitoringEnabled`, `enableTelebirrLive`, `telebirrNatEipAllocationId`, `faydaMode` (dev only), `telebirrRequirePayerMatch`. | Pass it on a manual `cdk deploy`. The next CI deploy does not pass it, so the value is lost then. |
| SSM Parameter Store (plain String) | Tunable values the server reads at run time: commission rate, order timings, reputation policy, Fayda client id and issuer. | Edit the parameter in the AWS console or with `aws ssm put-parameter --overwrite`. A Lambda reads it once per container (see each row), so the change applies as containers recycle. A later CDK deploy writes the value in the code back. |
| Secrets (Secrets Manager in prod, SSM SecureString in dev and staging) | Pagination signing key, Fayda keys, Telebirr merchant credentials, the Claude API key of the AI reviewer. | Prod: `aws secretsmanager put-secret-value`. Dev and staging: `aws ssm put-parameter --type SecureString --overwrite`, using the default `aws/ssm` key (never `--key-id`: the Lambdas can only decrypt with the default key). |
| Lambda environment variables | Set by the CDK stack from the places above. A few server settings have code defaults and no CDK value (section 4). | Change the code or config and deploy. A value typed into the Lambda console is replaced by the next deploy. |

The server picks the secret backend from the shape of the value: a Secrets Manager ARN in prod, an SSM parameter name in dev and staging.

Sources: `infra/lib/config/environments.ts` (EnvironmentConfig comments), `infra/lib/stacks/api-stack.ts` (envScopedSecret, tryGetContext calls), `infra/bin/wereda-connect.ts`, `.ai/telebirr-testing.md` (Go-live sequence step 4)

## 2. Feature flags and configuration switches

Values are as committed today. "Not set" means the key is absent in that environment's block, so the default applies.

| Config key | Lambda variable(s) and where | What it turns on | Default | dev | staging | prod |
|-----------|------------------------------|------------------|---------|-----|---------|------|
| `monitoringEnabled` (also `-c monitoringEnabled=true or false`) | None. Decides whether the Monitoring stack is built. | The CloudWatch dashboard, all alarms, log metric filters and the alarm email topic (about 15 USD a month per environment). Turning it off does not delete a deployed Monitoring stack; run `npx cdk destroy WeredaConnect-{env}-Monitoring -c environment={env} -c monitoringEnabled=true` once. | true | false | not set (true) | not set (true) |
| `alarmEmails` | None. Email subscriptions on the topic `wereda-connect-{env}-alarms`. | Each address gets an AWS confirmation mail and receives nothing until it confirms. Use a shared operations address. Empty: no subscription is made in code, and a subscriber added by hand is left alone. | empty | not set | not set | not set |
| `enableTelebirrLive` (also `-c enableTelebirrLive=true`) | Removes `TELEBIRR_MOCK`; adds `TELEBIRR_SECRET_ARN`, `TELEBIRR_NOTIFY_URL` on escrow, escrow-cron, telebirr-webhook; adds `TELEBIRR_QUERY_ORDER_ENABLED=true` on order-cron. | The real Telebirr path: the credentials secret, a VPC with one t4g.nano NAT instance and a fixed Elastic IP for Telebirr's allow-list, the public `POST /webhooks/telebirr` route and its Lambda, the 5 minute inbox replay job, the 15 minute payment reconcile job, and the Telebirr alarms. | false | not set (mock) | not set (mock) | not set |
| `telebirrAllowedIps` | `TELEBIRR_ALLOWED_IPS` on the three Telebirr Lambdas (live only) | A comma-separated list of Telebirr source IPs allowed to post the webhook. Empty: no IP check (the signature is still checked). | empty | not set | not set | not set |
| `telebirrNatEipAllocationId` (also `-c`) | None | Binds the NAT instance to an Elastic IP you allocated first, so you can give Telebirr the IP before deploying. Unset: CDK allocates one and prints it as the output `TelebirrNatEipOut`. | unset | not set | not set | not set |
| `-c telebirrRequirePayerMatch=true` (context only) | `TELEBIRR_REQUIRE_PAYER_MATCH=true` on telebirr-webhook | Enforces that the paying wallet is the buyer's registered phone. Off: a mismatch is only recorded as an audit and fraud signal. | off | off | off | off |
| `faydaMode` (`-c faydaMode=` allowed in dev only) | Dev: `FAYDA_MOCK`, or `FAYDA_SANDBOX` with `FAYDA_SANDBOX_REDIRECT_URI`, plus `FAYDA_MOCK_WEB_REDIRECT_URIS` on auth-fayda-verify | `mock`: deploys the mock Fayda provider and points the server at it. `sandbox`: the real VeriFayda sandbox with its shared test client. `live`: the real issuer; needs `faydaClientId`. `mock` is refused when `isProd`, `sandbox` outside dev, and a context override outside dev fails the synth. | unset | `mock` | not set | not set |
| `faydaClientId`, `faydaIssuerUrl` | Written to SSM `/{prefix}/fayda/client-id` and `/{prefix}/fayda/issuer-url` | The live Fayda client id and issuer. Issuer default `https://esignet.ida.fayda.et`. Client id default `PLACEHOLDER`. | unset | not set (mock values) | not set | not set |
| `faydaSandboxClientId`, `faydaSandboxRedirectUri` | Used only in sandbox mode | The shared sandbox test client and its redirect (default `http://localhost:3000/callback`). | unset | client id set | not set | not set |
| `fraudHoldEnabled` | `FRAUD_HOLD_ENABLED` on sync and escrow-cron | A settlement sweep writes escrow status `held` for a suspended, fraud-confirmed or CRITICAL party, instead of skipping that escrow. Turn on only once the apps parse `held`. | false | true | not set (false) | not set (false) |
| `commitmentsEnabled` | `COMMITMENTS_ENABLED` on sync, order-cron, telebirr-webhook, escrow, escrow-cron, trips, deliveries, orders, admin | Farmer then trucker must accept a paid order; the `awaiting_transport` status; the 15 minute commitment deadline job does work; trips report `orderLeadHours`. Needs `minOrderAppBuild` of 3 or more. | false | true | not set (false) | not set (false) |
| `minOrderAppBuild` | `MIN_ORDER_APP_BUILD` on sync | `/sync` refuses every order operation from an app whose `X-App-Build` header is lower (`APP_UPDATE_REQUIRED`; no header: `ORDER_VALIDATION`). 0 turns the gate off. | 0 | 3 | 3 | 3 |
| `reputationPenalties` | `REPUTATION_PENALTIES_ENABLED` on reputation-stream, order-cron, sync, crops, trips, match, ratings, reputation, admin, escrow-cron, account-deletion | Reputation events are recorded from the orders stream, the daily reputation job runs, buyers stop seeing restricted owners, admin reputation writes work (they answer 503 while off). | false | false | false | false |
| `timeoutPenalties` | `REPUTATION_TIMEOUT_PENALTIES_ENABLED` on reputation-stream and order-cron | A `RESPONSE_EXPIRED` event carries its point. Off: recorded with 0 points. | false | false | false | false |
| `reputationPublicTags` | `REPUTATION_PUBLIC_TAGS_ENABLED` on crops, trips, match, ratings, reputation, sync, crop-match-stream | Buyers see the farmer's or trucker's public tier, effective rating and reliability; the new-listing alert scores with the stamped reliability. | false | false | false | false |
| `conductRewards` | `CONDUCT_REWARDS_ENABLED` on reputation, reputation-stream, order-cron | The reputation answers carry `verifiedPct` and `verifiedOrders90d`; a fully earned completion banks a credit and a 1 point penalty spends one (only while penalties record events). | false | false | false | false |
| `pickupClassification` | `PICKUP_CLASSIFICATION_ENABLED` on sync and order-cron | An accepted order is judged at its pickup deadline by the arrival check-ins: trucker no-show to `awaiting_transport`, farmer or self-pickup buyer no-show cancelled with a full refund, both present without a scan to the admin queue. Works only with commitments on. | false | false | false | false |
| `dropoffClassification` | `DROPOFF_CLASSIFICATION_ENABLED` on sync, deliveries, order-cron, admin, orders | T8: no drop-off check-in 72 hours after pickup freezes the escrow and disputes the order (`delivery_overdue`). T9: 48 hours after the trucker's drop-off check-in the delivery is confirmed for a silent buyer, or disputed (`silent_buyer`). Works only with commitments on. | false | false | false | false |
| `deliveryPhotoUploadExpiry` | None. Enables the uploads bucket rule `DeliveryPhotoUploadsExpiry`. | Expires `uploads/photos/` objects 30 days after upload (noncurrent versions after 1 day). Turn on only after the photo copy backfill answered `outcome: ok` in that environment (section 11). | false | false | false | false |
| `buyerCancelFeeRate` | `BUYER_CANCEL_FEE_RATE` on sync | The buyer's cancel fee on orders created from now on, a fraction above 0 and at most 0.1 (chapter 04, section 10.1). Acts only with `commitmentsEnabled` and `escrowLedgerEnabled`. Orders that carry the fee keep it after the switch goes off. | not set (off) | 0.01 | not set (off) | not set (off) |
| `escrowLedgerEnabled` | `ESCROW_LEDGER_ENABLED` on sync and telebirr-webhook | New order escrows are created on the escrow ledger (one row per money movement). Escrows already on the ledger keep settling there after the flag goes off. | false | true | not set (false) | not set (false) |
| `aiReviewEnabled` | `FRAUD_AI_REVIEW_ENABLED` on fraud-advisory, `AI_REVIEW_ENABLED` on fraud-ai-reviewer; also enables the hourly rule | Hourly AI advisory review of users the fraud rules just put at HIGH or CRITICAL; writes one `AI_ADVISORY` signal row. Advice only. | false | true | false | false |
| `aiReviewModelId` | `AI_REVIEW_MODEL_ID` on fraud-ai-reviewer | The Claude API model id (`claude-...`; the synth fails on anything else, such as a Bedrock id). | `claude-opus-5-5` | `claude-haiku-5-5` | `claude-opus-5-5` | `claude-opus-5-5` |
| `aiReviewMaxPerRun` | `FRAUD_AI_REVIEW_MAX_PER_RUN` on fraud-advisory (only when set) | Most reviews one hourly run may send. Whole number 1 to 20, else the synth fails. Unset: server default 5. | unset (5) | not set | not set | not set |
| `extraCorsOrigins` | None. Added to the API and bucket CORS lists (non-prod only). | Extra browser origins. | empty | `https://d32f0lzad1ens5.cloudfront.net` | not set | not set |
| (environment name) | `DEV_OTP_BYPASS=true`, `SMS_ENABLED=false` on auth-register and auth-verify-otp; `DEV_FAYDA_BYPASS=true` on auth-fayda-verify | Dev only: no SMS is sent and the code `123456` is accepted; the Fayda bypass. | Not applicable | set | not set | not set |
| (isProd, live flag) | `TELEBIRR_MOCK=true` on sync, escrow, escrow-cron | The mock gateway. Sync also verifies a submitted payment by itself (`payment_submitted` to `funded`). Set when the environment is not prod and the live gateway is off. | Not applicable | set | set | never |

Production guard: the API stack refuses to synthesize if any Lambda in prod carries `DEV_FAYDA_BYPASS`, `TELEBIRR_MOCK`, `DEV_OTP_BYPASS`, `FAYDA_MOCK`, `FAYDA_SANDBOX` or `FAYDA_SANDBOX_REDIRECT_URI`.

What prod looks like today: `enableTelebirrLive` is not set in prod, and prod never gets the mock. The escrow Lambdas then have neither `TELEBIRR_MOCK` nor `TELEBIRR_SECRET_ARN`, so any step that builds the real gateway fails with "No Telebirr config source". Prod payments need `enableTelebirrLive` before launch.

Rollout order the code comments require:

1. `minOrderAppBuild` at 3 or more before `commitmentsEnabled` (a test pins this).
2. `commitmentsEnabled` before `reputationPenalties`, `pickupClassification` or `dropoffClassification`, which only act with it. `dropoffClassification` also needs `minOrderAppBuild` at an app build that carries the drop-off check-in and the queued notice's inbox text (FUP-400): an older build's inbox says the money stays held for a queued order that has no escrow.
3. `reputationPenalties`, then the client screens, then `reputationPublicTags`; `timeoutPenalties` last, after push delivery is confirmed on real Android devices. Run order-cron `reputation_stamp_owner_copies` once before `reputationPublicTags`.
4. `deliveryPhotoUploadExpiry` only after the backfill in section 11.
5. `fraudHoldEnabled` only once the web app and store builds parse `held`.
6. `commitmentsEnabled` and `escrowLedgerEnabled` before `buyerCancelFeeRate`, and the escrow, escrow-cron, order-cron and admin Lambdas with the fee code before the sync Lambda gets the rate. In production also the terms of service (ESC-43) and an app build that shows the fee first.

Sources: `infra/lib/config/environments.ts` (EnvironmentConfig, environments), `infra/lib/stacks/api-stack.ts` (flag constants, each WeredaLambda environment, ProductionBypassGuard, faydaMode checks, enableTelebirrLive block, aiReviewMaxPerRun check), `infra/lib/stacks/database-stack.ts` (DeliveryPhotoUploadsExpiry), `infra/bin/wereda-connect.ts` (monitoringEnabled), `server/src/Services/TelebirrGatewayFactory.cs` (LoadConfigOrThrow), `server/src/Functions/EscrowFunction.cs` (gateway choice)

## 3. SSM parameters and secrets

### 3.1 Plain parameters (String)

| Name | Default written by CDK | Contents | Read by | Notes |
|------|------------------------|----------|---------|-------|
| `/{prefix}/escrow/commission-rate` | `0.05` | Platform commission rate on new orders | sync (`COMMISSION_RATE_PARAM`) | Cached 15 minutes per container. A value that is not a number strictly between 0 and 1 is ignored and 0.05 is used. The variable is also set on escrow and escrow-cron, but their code does not read it. An admin can set another rate on one unpaid order (chapter 6). |
| `/{prefix}/escrow/dispute-window-hours` | `48` | Dispute window after delivery confirmation | Nobody | Wired as `DISPUTE_WINDOW_PARAM` on escrow and escrow-cron, but the server uses its own constant of 48 hours. Changing the parameter has no effect. |
| `/{prefix}/escrow/timeout-days` | `7` | Escrow auto-refund timeout | Nobody | Wired as `ESCROW_TIMEOUT_PARAM`, but the server uses its own constant of 7 days. Changing it has no effect. |
| `/{prefix}/orders/unpaid-expiry-hours` | `24` | T1: an unpaid order is cancelled this long after it was created or entered `pending_payment` | Lambdas below | All order timings: read once per container in one call; a missing value or one outside 1 to 720 hours keeps the default and logs `ORDER_TIMINGS_DEFAULTED`; an SSM failure keeps every default. |
| `/{prefix}/orders/payment-verification-hours` | `24` | T2: a submitted payment not verified in this time fails | same | |
| `/{prefix}/orders/response-window-hours` | `24` | T3 and T4: the farmer's and the trucker's time to answer; also the order-create lead before departure | same | |
| `/{prefix}/orders/departure-margin-hours` | `12` | T3 and T4 end at least this long before the trip departs | same | |
| `/{prefix}/orders/buyer-choice-window-hours` | `48` | T5: the buyer's time to decide after transport failed | same | |
| `/{prefix}/orders/reminder-lead-hours` | `6` | The reminder before T3, T4 and T5 is due this long before the deadline | same | |
| `/{prefix}/orders/pickup-grace-hours` | `48` | T7, trip order: pickup is overdue this long after the trip departs | same | |
| `/{prefix}/orders/self-pickup-window-hours` | `168` | T7, self-pickup: pickup is overdue this long after the farmer accepted | same | |
| `/{prefix}/orders/delivery-overdue-hours` | `72` | T8: a delivery still on the road this long after pickup is overdue | same | Never below 24 in the code. |
| `/{prefix}/orders/silent-buyer-hours` | `48` | T9: the buyer's time to confirm or dispute after the trucker's drop-off check-in | same | |
| `/{prefix}/reputation/policy` | JSON, below | Points, caps, tiers and windows of the reputation system | sync, reputation-stream, order-cron, ratings, reputation, admin (admin reads it only while penalties are on) | Read once per container. A missing parameter, bad JSON, or a key that is missing, not a number or out of range falls back to its default, key by key, and logs `REPUTATION_POLICY_INVALID` (alarmed). After editing, invoke order-cron `reputation_recompute_all` to apply it to stored aggregates. |
| `/{prefix}/fayda/client-id` | mock client id in dev mock mode, else `faydaClientId`, else `PLACEHOLDER` | Fayda OIDC client id | auth-fayda-verify | |
| `/{prefix}/fayda/issuer-url` | mock issuer in dev, else `faydaIssuerUrl`, else `https://esignet.ida.fayda.et` | Fayda OIDC issuer | auth-fayda-verify | |

Lambdas that read the order timings (`ORDER_TIMINGS_PARAM_PATH=/{prefix}/orders/`): sync, deliveries, escrow, escrow-cron, telebirr-webhook (live), orders, messages, order-cron, admin, trips, order-notify-stream.

Reputation policy defaults (the value CDK writes, and the server's own fallback):

| Key | Default | Key | Default |
|-----|---------|-----|---------|
| `declinePoints` | 1 | `restrictAt` | 10 |
| `expiryPoints` | 1 | `restrictionDays` | 14 |
| `cancelPoints` | 3 | `repeatWindowDays` | 365 |
| `lateCancelPoints` | 4 | `ratingDeductionPerPoint` | 0.1 |
| `tripCancelPoints` | 3 | `ratingDeductionMax` | 1.0 |
| `tripLateCancelPoints` | 4 | `reliabilityMinOrders` | 3 |
| `noShowPoints` | 5 | `earnBackMinOrderEtb` | 500 |
| `overduePoints` | 5 | `earnBackPer30Days` | 2 |
| `lateCancelHours` | 24 | `earnBackBuyerRepeatDays` | 90 |
| `pointsLifeDays` | 90 | `appealWindowDays` | 7 |
| `pairCapDays` | 30 | `tagMaxDays` | 90 |
| `dailyCapPoints` | 6 | `adminRestrictMaxDays` | 365 |
| `expiryMinWindowHours` | 12 | `buyerDeclineSignalCount` | 3 |
| `requestPointsMax` | 9 | `buyerDeclineSignalDays` | 30 |
| `warningAt` | 3 | `eventsReadCap` | 2000 |
| `lowAt` | 6 | | |

Chapter 8 explains what each key does.

### 3.2 Secrets

| Name | Contents | Read by | How it is created |
|------|----------|---------|-------------------|
| `/{prefix}/pagination-secret` | HMAC key that signs the paging tokens of list answers | crops, trips, deliveries, escrow, orders, ratings, reputation, messages, notifications, admin (`PAGINATION_SECRET_ARN`) | Prod: generated by CloudFormation (64 characters). Dev and staging: `scripts/seed-ssm-secrets.sh` writes a random value. |
| `/{prefix}/fayda/signing-secret` | HMAC key for Fayda verification tokens; also the OTP HMAC key | auth-register, auth-verify-otp, auth-fayda-verify (`FAYDA_SIGNING_SECRET_ARN`) | Same as above. |
| `/{prefix}/fayda/client-private-key` | The relying party private key for Fayda `private_key_jwt` (base64 JWK, JWK or PEM) | auth-fayda-verify (`FAYDA_CLIENT_PRIVATE_KEY_ARN`) | Seeded as `PLACEHOLDER` (non-prod) or a generated value (prod). The dev mock fills it on first use; for live Fayda, put the key registered at the Fayda partner portal. |
| `/{prefix}/anthropic/api-key` | The Claude API key of the AI advisory reviewer (FRD-19), from a Claude Console workspace with a spend limit | fraud-ai-reviewer (`ANTHROPIC_API_KEY_ARN`) | Prod: a Secrets Manager secret CloudFormation creates with a random value; put the real key with `aws secretsmanager put-secret-value`. Dev and staging: seeded as `PLACEHOLDER`; put the key with `aws ssm put-parameter --type SecureString --overwrite --value file://<key file>`. Any value that does not start with `sk-ant-` makes every review fail with `api_key_unconfigured`. A running reviewer keeps the key it read until a 401. |
| `/{prefix}/telebirr/credentials` (live only) | Merchant credentials JSON: `fabricAppId`, `appSecret`, `merchantAppId`, `merchantCode`, `shortCode`, `baseUrl`, `webUrl`, `merchantPrivateKeyPem`, `telebirrPublicKeyPem`, `returnUrl`, `signPadding`, `httpProxy` | escrow, escrow-cron, telebirr-webhook (`TELEBIRR_SECRET_ARN`) | Seeded with placeholders; fill it by hand (section 1). SSM standard tier caps values at 4 KB, so use an RSA-2048 merchant key. `httpProxy` is the Ethiopian egress proxy for outbound calls (the `TELEBIRR_HTTP_PROXY` variable wins over it). |

In dev and staging the secrets must exist before the API stack deploys. CloudFormation cannot create SecureString parameters, so CI runs `scripts/seed-ssm-secrets.sh {env}` before every non-prod deploy. A missing parameter makes every Lambda that reads it fail at start with `ParameterNotFound`.

Out-of-band resource: the SNS platform application for Firebase push, `{prefix}-fcm` (platform `GCM`), is created by hand with the FCM v1 service account key, because CloudFormation has no resource for it. Runbook: `.ai/push-notifications-setup.md` section 2a.

Sources: `infra/lib/stacks/api-stack.ts` (CommissionRate, DisputeWindow, EscrowTimeout, orderTimings, REPUTATION_POLICY_JSON, FaydaClientId, FaydaIssuerUrl, PaginationSecret, FaydaClientPrivateKey, FaydaSigningSecret, TelebirrCredentials, AnthropicApiKey, readsOrderTimings, fcmPlatformAppArn), `server/src/Functions/SyncFunction.cs` (GetCommissionRate, CommissionRateCacheTtl, DefaultCommissionRate), `server/src/Services/EscrowService.cs` (DisputeWindowHours, EscrowExpiryDays), `server/src/Helpers/OrderTimings.cs`, `scripts/seed-ssm-secrets.sh`, `.ai/telebirr-testing.md`

## 4. Server settings with code defaults and no CDK value

These variables are read by the server but set by no stack today, so the code default always applies. They can only be changed by adding them to the stack and deploying. Out-of-range values keep the default.

| Variable | Default | Allowed range or rule | What it controls |
|----------|---------|-----------------------|------------------|
| `STEP_UP_THRESHOLD_ETB` | 10,000 | 0 or more | Payment amount from which a fresh Fayda check is asked (`AUTH_041`) |
| `STEP_UP_MAX_AGE_SECONDS` | 300 | above 0 | How recent that check must be |
| `NEW_DEVICE_SMS_ENABLED` | off | `true` turns it on | SMS to the user when they sign in on a new device (login function) |
| `RISK_WINDOW_DAYS` | 30 | 1 to 30 (capped at the signal life) | Days of fraud signals counted in a risk score |
| `RISK_TIER_MEDIUM`, `RISK_TIER_HIGH`, `RISK_TIER_CRITICAL` | 30, 60, 100 | must stay in rising order, else all three fall back | Risk tier thresholds |
| `RISK_CREDIT_CAP` | 30 | 0 or more | Cap on clean-delivery credits in a score |
| `RISK_ADVISORY_CAP` | 10 | 0 or more | Cap on AI advisory weight in a score |
| `RISK_MAX_PAGES` | 2 | 1 to 10 | Signal pages read per score; more rows than fit scores the user CRITICAL (`RISK_SCORE_TRUNCATED`) |
| `RISK_REJECT_TYPE_CAP`, `RISK_PATTERN_TYPE_CAP` | 50, 50 | 0 or more | Per-type caps |
| `FRAUD_WHITELIST_DAYS` | 30 | 1 to 365 | How long a Fraud Review whitelist lasts |
| `FRAUD_PATTERN_WINDOW_DAYS` | 90 | 1 to 365 | Transaction pattern lookback |
| `FRAUD_PATTERN_MAX_PAGES` | 2 | 1 to 10 | Pages read for pattern rules |
| `FRAUD_NEW_ACCOUNT_DAYS` | 7 | 0 to 90 | Age below which an account counts as new |
| `FRAUD_NEW_ACCOUNT_LARGE_ETB` | 5,000 | 1 to 500,000 | A large amount for a new account |
| `FRAUD_KYC_BAND_WINDOW_DAYS` | 30 | 1 to 365, at most the pattern window | Window of the near-limit amount rule |
| `FRAUD_RELATIONSHIP_LOOKBACK_HOURS` | 48 | 1 to 168 | Orders funded in this window are scanned hourly for relationship patterns |
| `FRAUD_PAIR_WINDOW_DAYS` | 7 | 1 to 90 | Repeated buyer and farmer pair window |
| `FRAUD_AI_REVIEW_LOOKBACK_HOURS` | 2 | 1 to 24 | How far back the AI advisory run looks |
| `PAYOUT_DELAY_TRUSTED_HOURS`, `PAYOUT_DELAY_NEW_HOURS`, `PAYOUT_DELAY_FLAGGED_HOURS` | 24, 72, 72 | 0 to 168 each, and trusted at most new at most flagged, else all three fall back | Wait before a payee's release, by payee class |
| `PAYOUT_TRUSTED_MIN_ACCOUNT_DAYS` | 30 | 0 to 365 | Account age to count as trusted |
| `PAYOUT_TRUSTED_MIN_COMPLETED` | 3 | 0 to 50 | Completed escrows to count as trusted |
| `TELEBIRR_HTTP_PROXY` | empty | URL | Ethiopian egress proxy for outbound Telebirr calls (overrides the secret's `httpProxy`) |

Sources: `server/src/Helpers/StepUpPolicy.cs`, `server/src/Functions/LoginFunction.cs`, `server/src/Services/RiskScoreCalculator.cs` (From), `server/src/Services/FraudDetectionService.cs` (DefaultRisk*, DefaultWhitelistDays, WhitelistDaysFrom, SignalTtlDays), `server/src/Services/TransactionPatternRules.cs`, `server/src/Services/RelationshipPatternRules.cs`, `server/src/Services/FraudAdvisory.cs`, `server/src/Services/PayoutDelayPolicy.cs`, `server/src/Services/TelebirrGatewayFactory.cs`

## 5. Scheduled jobs

All rules are Amazon EventBridge rules named `{prefix}-{rule}`. Each sends `{"body": "{\"action\": \"...\"}"}` to its Lambda. A run's time budget is the share of the Lambda timeout a sweep may use before it stops and leaves the rest for the next run.

| Rule | Schedule | Lambda | Action | What it does | Run budget |
|------|----------|--------|--------|--------------|-----------|
| `escrow-cron-hourly` | every hour | escrow-cron | `auto_release_and_refund` | Auto-release of confirmed escrows, auto-refund of expired ones, dispute verdict settlement, trucker leg retry, recovery of stale settlement locks (parked after 15 minutes), the order money sweep, overdue reports | Lambda 5 min. Release sweep stops at 90 s into the run, refund at 135 s, dispute at 165 s, reconciliation at 180 s; the order money sweep gets 30 s with a 30 s reserve; the trucker retry keeps 90 s in reserve. |
| `escrow-cron-ledger` | every 15 min | escrow-cron | `ledger_sweep` | Calls pending ledger rows, checks sent rows with the gateway, retries failed rows, reports overdue rows | 4 min slice, 30 s reserve |
| `escrow-cron-reconciliation` | every 6 hours | escrow-cron | `reconciliation` | Reconciliation with Telebirr | within the 5 min Lambda |
| `escrow-cron-payment-reconcile` (live only) | every 15 min | escrow-cron | `order_payment_reconcile` | Asks Telebirr `queryOrder` about checkouts of orders about to fail payment and stuck (`unknown`) checkouts | 4 min slice |
| `telebirr-inbox-replay` (live only) | every 5 min | telebirr-webhook | `webhook_inbox_replay` | Replays verified order payment notifications left pending in the inbox | Lambda 15 s |
| `order-cron-hourly` | every hour | order-cron | `auto_cancel_expired` | Cancels expired unpaid orders (never one whose verified Telebirr payment is still in the webhook inbox) | Lambda 5 min |
| `order-cron-commitments` | every 15 min | order-cron | `commitment_deadlines` | Settles due farmer, trucker and buyer deadlines (and the pickup and drop-off judgements when those flags are on). Does nothing while `COMMITMENTS_ENABLED` is off. | Sweep stops 3 min into the run |
| `order-cron-deadline-repair` | every day | order-cron | `deadline_repair` | Stamps the next deadline on paid orders that lack it or carry a wrong one; decides nothing | 4 min |
| `order-cron-relationship-patterns` | every hour | order-cron | `relationship_patterns` | Writes `SELF_TRADE`, `SHARED_DEVICE_TRADE` and `REPEATED_PAIR` fraud signals for orders funded in the last 48 hours | 4 min |
| `order-cron-reputation-daily` | `cron(0 0 * * ? *)`: 00:00 UTC, 03:00 Ethiopia time | order-cron | `reputation_daily` | Expires points past 90 days, ends restrictions and overrides, retries copy refreshes, logs overdue reviews and appeals. Does nothing while penalties are off. Looks back 7 days by default. | 4 min |
| `order-cron-reputation-unpark` | every hour | order-cron | `reputation_unpark` | Replays parked reputation stream records, up to 100 a run | 4 min |
| `order-cron-rating-reminders` | every hour | order-cron | `rating_reminders` | Stamps a reminder on orders whose delivery was confirmed 48 to 51 hours ago and whose buyer has not rated every party; the notifier sends `rating_reminder` once per order | 4 min |
| `fraud-advisory-hourly` | every hour; the rule is disabled unless `aiReviewEnabled` (on in dev only) | fraud-advisory | `ai_review` | AI advisory review of users newly at HIGH or CRITICAL | Lambda 3 min; at most 5 reviews a run by default; no automatic retry |
| `account-deletion-sweep` | every 6 hours | account-deletion-sweep | `sweep` | Finishes or aborts account deletions started more than an hour ago, within the 24 hour bound | Lambda 5 min |

order-cron has reserved concurrency 7 so one run of each of its seven rules fits at once. A hand invoke that is throttled means the scheduled runs are using it: wait a minute.

### 5.1 Actions run by hand (no schedule)

| Lambda | Action | When |
|--------|--------|------|
| order-cron | `reputation_backfill_ratings` | Once per environment, to stamp rating aggregates |
| order-cron | `reputation_recompute_all` | After a reputation policy change |
| order-cron | `reputation_stamp_owner_copies` | Once per environment before `reputationPublicTags` goes on |
| order-cron | `reputation_daily` with `catchUpDays` (1 to 100) | To catch up missed days |
| order-cron | `deadline_repair` | Right after the deploy that added the deadline index, after the `order-deadline-unstamped` alarm, or after lowering `silent-buyer-hours` or raising `reminder-lead-hours` (once the Lambdas that read the timings have new containers: chapter 04, section 12.1, "Changing a timing") |
| order-cron | `backfill_delivery_photo_copies` | Once per environment before `deliveryPhotoUploadExpiry` (section 11) |
| escrow-cron | `park_legacy_trucker_legs` | Run by every server deploy (CI step), idempotent |
| escrow-cron | `backfill_payout_references` | Once per environment (`.ai/deployment.md` 3d) |
| account-deletion-sweep | `sweep` | To resume a stuck deletion; every step is idempotent |
| account-deletion-sweep | `reapply` | After a backup restore, to re-apply deletions |

Example invoke (replace the action):

```bash
aws lambda invoke --function-name wereda-connect-<env>-order-cron \
  --cli-binary-format raw-in-base64-out --cli-read-timeout 330 \
  --payload '{"body":"{\"action\":\"deadline_repair\"}"}' out.json && cat out.json
```

Sources: `infra/lib/stacks/api-stack.ts` (every `new events.Rule`, orderCronFn reservedConcurrentExecutions, fraudAdvisoryFn configureAsyncInvoke), `server/src/Functions/EscrowCronFunction.cs` (action switch, ReleaseSweepUntil, RefundSweepUntil, DisputeSweepUntil, ReconciliationSweepUntil, OrderMoneySweepSlice, TruckerRetryTimeReserve, LedgerSweepSlice, PaymentReconcileSlice), `server/src/Functions/OrderCronFunction.cs` (action switch, RelationshipScanTime, ReputationRunTime), `server/src/Functions/OrderCronFunction.Deadlines.cs` (DeadlineSweepTime, RepairWalkTime), `server/src/Functions/OrderCronFunction.RatingReminders.cs`, `server/src/Services/ReputationJobs.cs` (DefaultLookbackDays, MaxCatchUpDays), `server/src/Functions/AccountDeletionFunction.cs`, `server/src/Functions/CronRunBudget.cs`, `.ai/deployment.md` 3d and 3e

## 6. Data stores

### 6.1 DynamoDB tables

Every table below is on-demand billing (`PAY_PER_REQUEST`), has point-in-time recovery on, and is kept (`RETAIN`) if the prod stack is deleted (destroyed with the stack in dev and staging). Table names are `{prefix}-{name}`.

| Table | Purpose | Key (partition / sort) | Indexes | TTL attribute | Stream and consumers |
|-------|---------|------------------------|---------|---------------|----------------------|
| `users` | User profiles | `userId` | `PhoneIndex` (phoneNumber), `RoleWaredaIndex` (role, woreda), `FaydaIdIndex` (faydaId) | none | none |
| `rate-limits` | Rate limit counters, Fayda login state | `pk` / `sk` | none | `expiresAt` | none |
| `crops` | Crop listings | `cropId` / `createdAt` | `StatusCreatedAtIndex`, `FarmerIdCreatedAtIndex`, `CropTypeCreatedAtIndex` | none | New image; crop-match-stream (inserts only) |
| `trips` | Trip listings | `tripId` / `createdAt` | `StatusDepartureDateIndex`, `TruckerIdCreatedAtIndex` | none | none |
| `sync-metadata` | Sync idempotency records | `idempotencyKey` / `timestamp` | none | `expiresAt` (7 days per the stack comment) | none |
| `deliveries` | Deliveries | `deliveryId` / `tripId` | `ListingIndex`, `StatusIndex` (status, confirmedAt), `StatusCreatedAtIndex`, `TripIdIndex`, `ParticipantIndex`, `FarmerIdCreatedAtIndex`, `TruckerIdCreatedAtIndex` | none | New and old images; order-notify-stream (inserts, and the truck-nearby stamp) |
| `payments` | Telebirr payment tracking | `paymentId` / `deliveryId` | `FarmerIndex`, `StatusIndex` (status, escrowedAt) | none | none |
| `escrows` | Escrows | `escrowId` / `createdAt` | `DeliveryIndex`, `BuyerStatusIndex`, `FarmerStatusIndex`, `TruckerStatusIndex`, `StatusExpiresIndex` (status, expiresAt), `OrderIndex`, `ManualPayoutIndex` (manualPayout, manualPayoutQueuedAt) | none | New and old images; order-notify-stream (modifications) |
| `escrow-audit` | Immutable escrow history | `escrowId` / `timestamp` | none | none (kept) | none |
| `escrow-ledger` | One row per money movement of a ledger escrow | `escrowId` / `ref` | `LedgerOpenIndex` (openStatus, dueAt) | none (kept) | none |
| `transaction-audit` | Who, what, when, where of order and delivery steps and admin actions | `transactionId` / `timestamp` | `EntityIndex` (entityId, timestamp) | none (kept) | none |
| `escrow-idempotency` | Escrow idempotency keys, webhook inbox, checkout slots | `idempotencyKey` | `InboxReplayIndex` (inboxReplay, inboxReplayAt) | `expiresAt` (30 days per the stack comment) | none |
| `delivery-qr-secrets` | Pickup QR nonces, kept off the delivery row | `deliveryId` | none | `expiresAt` | none |
| `fraud-signals` | Fraud signals and review state | `userId` / `signalKey` | `StatusCreatedAtIndex` (Fraud Review queue) | `expiresAt` (30 days) | none |
| `orders` | Orders | `orderId` / `createdAt` | `BuyerIdCreatedAtIndex`, `FarmerIdCreatedAtIndex`, `StatusCreatedAtIndex`, `ListingIdIndex`, `TripIdIndex`, `TruckerIdCreatedAtIndex`, `AdminQueueIndex` (adminQueue, adminQueuedAt), `DeadlineIndex` (deadlineShard, nextDeadlineAt; keys only) | none | New and old images; order-notify-stream (modifications) and reputation-stream (five filters) |
| `intents` | Buyer requests | `buyerId` / `intentId` | `CropTypeStatusIndex` | none | none |
| `device-tokens` | Phone push endpoints | `userId` / `endpointArn` | none | none | none |
| `match-events` | Match telemetry | `intentId` / `eventId` | none | `ttl` (90 days) | none |
| `ratings` | Ratings | `ratingId` | `RateeIdCreatedAtIndex` | none | none |
| `messages` | Chat messages | `messageId` | `ConversationIdCreatedAtIndex`, `RecipientIdCreatedAtIndex`, `SenderIdCreatedAtIndex` | none | New image; message-stream (inserts) |
| `notifications` | In-app notification inbox | `userId` / `sortKey` | local index `WrittenAtIndex` | `expiresAt` (90 days) | none |
| `trip-locations` | Trucker location check-ins | `tripId` / `sortKey` | none | `expiresAt` (60 days after capture) | none |
| `listing-reports` | Buyers' reports on listings | `listingId` / `reporterId` | `StatusCreatedAtIndex` | `expiresAt` (180 days) | none |
| `reputation-events` | Reputation points, restrictions, tiers, appeals | `userId` / `eventId` | `AppealStatusIndex` (appealStatus, appealedAt), `DueIndex` (dueDay, dueAt; keys only) | `purgeAt` (400 days for penalties, restrictions, overrides and tiers; 100 days for completions; 7 days for heal markers) | New image; order-notify-stream (penalty and tier inserts, decided appeals) |

Dev only, with the mock Fayda provider: `{prefix}-fayda-mock-codes` (TTL `expiresAt`), created by the mock construct, not by the shared table construct.

A DynamoDB TTL attribute can never be renamed on a live table. DynamoDB deletes expired rows on its own schedule, which can lag; the rate limiter checks expiry in code for that reason.

### 6.2 Queues

| Queue | Retention | Purpose |
|-------|-----------|---------|
| `{prefix}-notify-dlq` | 14 days | Metadata of order notification stream batches that failed all retries or were older than one day |
| `{prefix}-reputation-parked` | 14 days, visibility 6 min | Reputation stream records that failed; order-cron replays them hourly. After 5 receives a message moves to the parked DLQ. |
| `{prefix}-reputation-parked-dlq` | 14 days | Parked records that failed 5 replays |
| `{prefix}-reputation-dlq` | 14 days | Metadata of orders stream records the reputation stream could neither process nor park |

### 6.3 S3 buckets

| Bucket | Contents | Lifecycle | Other |
|--------|----------|-----------|-------|
| `{bucketPrefix}-uploads-{account}` | Delivery and handoff photos (`uploads/photos/`, kept copies under `evidence/photos/`), appeal photos, temporary files | `temp/` expires after 7 days. `uploads/photos/` expires 30 days after upload, noncurrent versions after 1 day, only when `deliveryPhotoUploadExpiry` is on (off everywhere). `evidence/photos/` never expires. No archive class for photos. | Versioned, encrypted, public access blocked, server access logs to the access logs bucket under `uploads/`. Kept in prod; emptied and destroyed in dev and staging. |
| `{bucketPrefix}-access-logs-{account}` | S3 access logs of the uploads bucket | `uploads/` logs expire after 365 days | Kept in prod |
| Crop photo incoming bucket (CDK-named) | Original photos straight from devices | Expire after 1 day | The photo processor turns each original into a 320 px thumbnail and a 1024 px WebP and deletes it |
| Crop photos bucket (CDK-named) | The two renditions | Expire after 365 days | Kept in prod |
| Website, web app, admin buckets | The three static sites behind CloudFront | none | Kept in every environment |

`{bucketPrefix}` is `{prefix}-{region}` in dev and `{prefix}` in staging and prod.

### 6.4 Backups and restore

- Point-in-time recovery is on for every table created through the shared construct (all tables in 6.1). There is no AWS Backup plan in the stacks.
- Restore always goes to a new table: `aws dynamodb restore-table-to-point-in-time --source-table-name <table> --target-table-name <table>-restored --restore-date-time <ISO8601>`.
- After restoring the users table, run the account deletion sweep's `reapply` action so deletions made since the restore point are applied again.
- The uploads bucket is versioned. The money tables (`escrow-audit`, `escrow-ledger`, `transaction-audit`) have no TTL and are never deleted.

Sources: `infra/lib/stacks/database-stack.ts`, `infra/lib/constructs/dynamodb-construct.ts`, `infra/lib/constructs/fayda-mock-construct.ts`, `infra/lib/stacks/api-stack.ts` (notifyDlq, reputation queues, crop photo buckets, stream event sources), `.ai/deployment.md` (DynamoDB Rollback), `infra/lib/stacks/api-stack.ts` (account deletion sweep comment on reapply)

## 7. Lambda functions

All .NET functions run one AOT binary on `provided.al2023`, ARM64. Which handler runs is chosen by the `FUNCTION_HANDLER` variable. Defaults are 512 MB and 10 s. Reserved concurrency is applied in staging and prod only; dev skips it because the dev account's total limit is 10. Log groups are `/aws/lambda/{function}` with 3 months retention unless noted.

| Function (`{prefix}-...`) | Purpose | Memory | Timeout | Reserved concurrency | Logs kept |
|---------------------------|---------|--------|---------|----------------------|-----------|
| `health` | `GET /health` | 512 | 10 s | 5 | 3 months |
| `auth-register` | `POST /auth/register` | 512 | 10 s | 20 | 3 months |
| `auth-verify-otp` | `POST /auth/verify-otp`, `/auth/resend-otp` | 512 | 10 s | 20 | 3 months |
| `auth-login` | `POST /auth/login` | 512 | 10 s | 20 | 3 months |
| `auth-refresh` | `POST /auth/refresh` | 512 | 10 s | 20 | 3 months |
| `auth-logout` | `POST /auth/logout` | 512 | 10 s | 20 | 3 months |
| `auth-password-reset` | `POST /auth/forgot-password`, `/auth/reset-password` | 512 | 10 s | 10 | 3 months |
| `auth-fayda-verify` | Fayda start, verify and link routes | 512 | 10 s | 20 | 3 months |
| `sync` | `POST /sync`, the offline sync engine | 512 | 30 s | 10 | 3 months |
| `crops` | `GET /crops`, crop photo upload links | 256 | 10 s | 10 | 3 months |
| `crop-photo-processor` | Makes crop photo renditions (S3 trigger) | 1024 | 30 s | 5 | 3 months |
| `trips` | `GET /trips` | 256 | 10 s | 10 | 3 months |
| `match` | `GET /match`, `GET /intents` | 256 | 10 s | 10 | 3 months |
| `device-tokens` | `POST /device-tokens` | 256 | 10 s | 10 | 3 months |
| `crop-match-stream` | New listing to matching buyers' phone alerts | 256 | 30 s | 5 | 3 months |
| `message-stream` | New chat message to recipient's phone alert | 256 | 30 s | 5 | 3 months |
| `order-notify-stream` | Order, delivery, escrow and reputation changes to the inbox and phone alerts | 256 | 30 s | 5 | 3 months |
| `reputation-stream` | Orders stream to reputation events | 256 | 30 s | 10 | 3 months |
| `deliveries` | `GET /deliveries`, track, photos | 512 | 15 s | 10 | 3 months |
| `escrow` | `POST /escrow/*`, escrow reads | 512 | 30 s | 15 | 1 year |
| `escrow-cron` | Scheduled escrow jobs | 512 | 5 min | 2 | 1 year |
| `telebirr-webhook` (live only) | `POST /webhooks/telebirr`, inbox replay | 512 | 15 s | 10 | 1 year |
| `orders` | `GET /orders` | 256 | 10 s | 10 | 3 months |
| `ratings` | `GET /ratings` | 256 | 10 s | 10 | 3 months |
| `reputation` | Reputation reads and appeals | 256 | 10 s | 5 | 3 months |
| `messages` | `GET /messages` | 256 | 10 s | 10 | 3 months |
| `notifications` | `GET /notifications` | 256 | 10 s | 10 | 3 months |
| `order-cron` | Scheduled order and reputation jobs | 256 | 5 min | 7 | 3 months |
| `fraud-ai-reviewer` (Node.js 24) | The only caller of the Claude API | 256 | 30 s | 2 | 1 month |
| `fraud-advisory` | Hourly AI advisory run | 256 | 3 min | 1 | 1 month |
| `account-deletion` | `DELETE /user/account` | 512 | 30 s | 5 | 3 months |
| `account-deletion-sweep` | Finishes or aborts deletions | 512 | 5 min | 1 | 3 months |
| `admin` | All `/admin/*` routes | 512 | 30 s | 10 | 3 months |
| `fayda-mock` (dev mock only, Node.js 24) | Mock Fayda provider behind a public function URL | 256 | 10 s | 5 outside dev | 1 week |

Stream consumers' settings: crop-match-stream and message-stream read batches of 10 with 3 retries. order-notify-stream reads batches of 10 with 3 retries, splits failing batches, drops records older than one day to `notify-dlq`. reputation-stream reads batches of 25 with 10 retries, one batch per shard at a time, splits failing batches, drops records older than 24 hours to `reputation-dlq`. All of them start at the latest record: nothing before a deploy is replayed.

Sources: `infra/lib/constructs/lambda-construct.ts` (defaults, dev skip, log retention), `infra/lib/stacks/api-stack.ts` (every WeredaLambda, aiReviewerFn, DynamoEventSource settings), `infra/lib/constructs/fayda-mock-construct.ts`, `server/src/Program.cs` (FUNCTION_HANDLER)

## 8. API protection

### 8.1 API Gateway throttling

The HTTP API's default stage applies to every route: a steady rate of 25 requests per second with bursts up to 50. The Telebirr webhook route repeats these limits and also has detailed metrics on, for its own alarms.

### 8.2 Server rate limits

Counters live in the `rate-limits` table.

| Limit | Key | Value | Window | Answer when exceeded |
|-------|-----|-------|--------|----------------------|
| Failed logins per phone | `LOGIN#{phone}` | 3 failures | Account locked 15 minutes | `403 AUTH_015` with the seconds left |
| Registrations per phone | `REGISTER#{phone}#{date}` | 5 | per UTC day | `429 AUTH_006` |
| OTP verify attempts per phone | `OTP#{phone}` | 3 | 5 minutes (the OTP life) | `400 AUTH_012` (ask for a new code) |
| OTP sends per phone | `OTPSEND#{phone}#{date}` | 10 | per UTC day | `429 AUTH_006` |
| Sync batches per user | `SYNC#{userId}` | 60 | 1 minute | `429 SYNC_RATE_LIMITED` |
| Login per source IP | `IP#login#{ip}` | 20 | 5 minutes | `429 AUTH_006` with retry time |
| Registration per source IP | `IP#register#{ip}` | 10 | 1 hour | `429 AUTH_006` |
| OTP verify or resend per source IP | `IP#otp#{ip}` | 30 | 5 minutes | `429 AUTH_006` |
| Fayda verify per source IP | `IP#fayda#{ip}` | 30 | 5 minutes | `429 AUTH_006` |
| Token refresh per source IP | `IP#refresh#{ip}` | 60 | 5 minutes | `429 AUTH_006` |
| Forgot password per source IP | `IP#forgot#{ip}` | 10 | 15 minutes | `429 AUTH_006` |
| Reset password per source IP | `IP#reset#{ip}` | 10 | 15 minutes | `429 AUTH_006` |

Other per-feature caps (listings and payments per hour in fraud detection, location pings per hour) are covered in chapters 9 and 5.

### 8.3 WAF

A WAF web ACL is written (`infra/lib/constructs/waf-construct.ts`) but not attached to anything. AWS WAF cannot attach to an HTTP API, and the apps call the API directly, not through CloudFront. The draft holds: a rate rule of 100 requests per 5 minutes per IP on paths starting `/auth/` and `/escrow/`, a global rate rule of 100 per 5 minutes per IP, and the AWS managed IP reputation, known bad inputs and common rule sets, all set to block. Today the protection is the API Gateway throttling and the server rate limits above.

### 8.4 CORS

| Environment | Allowed browser origins |
|-------------|-------------------------|
| prod | `https://app.weredaconnect.com`, `https://admin.weredaconnect.com` |
| dev and staging | `http://localhost:3000`, `http://localhost:4321`, `http://localhost:5173`, `http://localhost:8080`, the environment's web app and admin domains, plus `extraCorsOrigins` |

The same list is used by the API and by the photo and uploads buckets. Allowed headers on the API: `Content-Type`, `Authorization`, `X-Request-Id`, `X-Device-Id`, `X-Device-Name`, `X-App-Build`. Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS. Preflight answers are cached 1 hour. A new header the apps send must be added here and deployed before the web app that sends it.

### 8.5 Content Security Policy and headers (web sites)

The three CloudFront distributions send a security headers policy: `default-src 'self'`; scripts from self, inline, `wasm-unsafe-eval` and `https://www.gstatic.com`; styles from self, inline and Google Fonts; images from self, `data:`, `blob:` and the region's S3 hosts; fonts from self and `https://fonts.gstatic.com`; connections to self, `blob:`, `https://*.weredaconnect.com`, the region's API Gateway and Cognito hosts, Google font and gstatic hosts and the region's S3 hosts; workers from self and `blob:`; `frame-ancestors 'none'`. Also HSTS for 365 days with subdomains and preload, frame options DENY and content type nosniff. The region is part of the policy, so a host in another region is blocked.

Sources: `infra/lib/stacks/api-stack.ts` (stageThrottling, RouteSettings, corsPreflight), `server/src/RateLimiting/RateLimitService.cs` (constants and checks), `server/src/Functions/LoginFunction.cs`, `RegisterFunction.cs`, `VerifyOtpFunction.cs`, `FaydaVerifyFunction.cs`, `RefreshFunction.cs`, `PasswordResetFunction.cs` (IP limits), `server/src/Functions/SyncFunction.cs` (CheckSyncAllowedAsync), `infra/lib/constructs/waf-construct.ts`, `infra/lib/config/cors-origins.ts`, `infra/lib/stacks/web-stack.ts` (SecurityHeaders)

## 9. Monitoring

### 9.1 What exists

- **Only in staging and prod** (and dev deployed with `-c monitoringEnabled=true`).
- **Dashboard** `wereda-connect-{env}`: API 4xx and 5xx, Lambda errors by function, latency (p50, p90, p99) per function, DynamoDB read and write throttles, escrow activity and login activity from log filters, fraud signal volume with its anomaly band, fraud signals by type, risk score and credit problems, attributed signals skipped, and an alarm status panel. The stack output `DashboardUrl` links to it.
- **Custom metrics** in the namespace `WeredaConnect/{env}`, counted by log metric filters on the Lambda log groups.
- **Alarm topic** `wereda-connect-{env}-alarms` (output `AlarmTopicArn`). Every alarm sends both ALARM and OK to it. Without a confirmed subscriber, alarms fire into nothing. Check after each deploy:

```bash
TOPIC=$(aws cloudformation describe-stacks --region <region> --stack-name wereda-connect-<env>-monitoring \
  --query "Stacks[0].Outputs[?OutputKey=='AlarmTopicArn'].OutputValue" --output text)
aws sns list-subscriptions-by-topic --region <region> --topic-arn "$TOPIC" \
  --query 'Subscriptions[].[Protocol,Endpoint,SubscriptionArn]' --output table
```

### 9.2 Alarms

Alarm names are `{prefix}-{name}`. "Line" means the log line the server writes; find it in the named log group to get the ids. For the money alarms, `.ai/deployment.md` (Monitoring) has the long runbook. Never edit escrow, order or ledger rows by hand.

Platform alarms:

| Alarm | Fires when | What to do |
|-------|-----------|------------|
| `high-api-5xx-rate` | API 5xx above 5% of requests in 5 minutes (the Telebirr webhook route is left out) | Check Lambda errors and logs for the cause |
| `lambda-errors` | More than 3 errors in 5 minutes across auth-login, auth-register, auth-password-reset, sync, escrow, escrow-cron, crops, trips, orders, deliveries | Read the failing function's log group |
| `dynamodb-throttles` | Any read or write throttle in 5 minutes on users, crops, trips, orders or escrows. The dashboard graphs throttles for five more tables (escrow-audit, deliveries, payments, sync-metadata, fraud-signals), but those do not alarm | Look for a traffic spike or a hot key |
| `cold-start-duration` | p99 duration above 5 s in 5 minutes | Check memory and package size |
| `auth-brute-force` | More than 10 failed logins in 5 minutes | Check source IPs in the access log and the rate limiter |
| `escrow-dispute-rate` | More than 5 escrow-freezing disputes in 1 hour | Look for one account or trip behind most disputes |
| `order-cron-errors` | Any order-cron error in 5 minutes | Unpaid orders may not be expiring; read the order-cron logs |
| `escrow-cron-errors` | escrow-cron killed or crashed (1 error within 4 periods of 5 minutes) | Find the RequestId and last escrowId; a lock older than 15 minutes is parked in Manual Payouts as an unknown outcome by the next hourly run; check the merchant portal before any manual payment |
| `account-deletion-stuck` | `ACCOUNT_DELETION_STUCK` in the sweep log (a deletion failed two runs in a row) | Read `ACCOUNT_DELETION_INCOMPLETE` for the failing step, fix it, invoke the sweep |
| `notify-dlq-messages` | 1 or more messages in `notify-dlq` | Notifications were dropped; find the error in order-notify-stream logs, fix, purge the queue |
| `notify-stream-iterator-age` | order-notify-stream more than 15 minutes behind | Look for a retrying record or throttling |
| `notify-stream-errors` | Any order-notify-stream invocation error | Read its log group |
| `reputation-dlq-messages` | 1 or more messages in `reputation-dlq` | Reputation events may be lost; find `REPUTATION_PARK_FAILED`, fix, purge |
| `reputation-parked-dlq-messages` | 1 or more messages in the parked DLQ | Fix the replay error in order-cron logs, then redrive the messages to `reputation-parked` |
| `reputation-stream-iterator-age` | reputation-stream more than 1 hour behind | More shards than its concurrency (10), or a retrying record |
| `reputation-stream-errors` | Any reputation-stream invocation error | Read its log group |
| `delivery-photo-keep-failed` | More than 2 `DELIVERY_PHOTO keep failed` lines in 15 minutes (sync) | Check the sync Lambda's S3 grants on the uploads bucket |
| `fraud-signal-volume-spike` (composite) | Fraud signals in 15 minutes above the anomaly band (3 standard deviations) and at least 10 | Find the type in the dashboard; one type from many users after a release suggests a client bug |
| `fraud-advisory-errors` | Any fraud-advisory or fraud-ai-reviewer error in 1 hour | `api_key_unconfigured` or a 401 `authentication_error` in the reviewer's log means `/{prefix}/anthropic/api-key` holds no valid Claude API key; a 429 or 529 is the API's rate limit or overload (the next hourly run retries); to stop at once set the reviewer's reserved concurrency to 0 or turn `aiReviewEnabled` off |

The two children of the composite, `fraud-signal-volume-anomaly` and `fraud-signal-volume-floor`, have no actions.

Money alarms (15 minute periods, ALARM on 1 of the last 5 periods unless noted):

| Alarm | Line and log group | What to do |
|-------|-------------------|------------|
| `escrow-settlement-failures` | `ESCROW_SETTLEMENT_FAILED` (escrow, escrow-cron) | `outcome=failed`: the next sweep retries. `outcome=unknown`: see the next row. |
| `escrow-settlement-unknown-outcomes` | `ESCROW_SETTLEMENT_FAILED ... outcome=unknown` | Money may have moved. Do not pay by hand. Open Manual Payouts and search the portal for the gateway reference first. |
| `order-escrow-problems` (one period) | `ORDER_ESCROW_CREATE_FAILED`, `_LINK_FAILED`, `_REFUND_SCHEDULE_FAILED`, `DISPUTE_NO_ESCROW`, `ORDER_TRANSPORT_CANCEL_LATE_DELIVERY`, `ORDER_TRANSPORT_CANCEL_PICKUP_REFUSED`, `QR_GATE_UNDECIDED` (sync, order-cron, webhook) | Per token, in `.ai/deployment.md` |
| `manual-payouts-overdue` | `MANUAL_PAYOUT_OVERDUE` (escrow-cron): a manual payout leg waited over 24 hours | Open Manual Payouts, check the reason, pay in the portal, record the transaction id |
| `manual-payouts-newly-overdue` (5 minute periods, 1 of 2) | `MANUAL_PAYOUT_NEWLY_OVERDUE`: a leg just passed 24 hours | Same; it clears by itself 5 to 15 minutes later |
| `trucker-payouts-overdue` | `TRUCKER_PAYOUT_OVERDUE`: a trucker leg owed over 24 hours after the farmer was paid | `phone_unverified` or `fayda_required`: ask the trucker to verify. Do not pay by hand. |
| `trucker-payouts-newly-overdue` (5 min, 1 of 2) | `TRUCKER_PAYOUT_NEWLY_OVERDUE` | Same |
| `releases-blocked-overdue` | `RELEASE_BLOCKED_OVERDUE`: the payout identity gate blocked a release over 24 hours | Ask the party to verify phone or Fayda; the next hourly run pays |
| `releases-blocked-newly-overdue` (5 min, 1 of 2) | `RELEASE_BLOCKED_NEWLY_OVERDUE` | Same |
| `ledger-rows-overdue` | `LEDGER_ROW_OVERDUE`: a ledger row open over 24 hours | `pending`: payee blocked; `sent`: unknown outcome, search the portal first; `failed`: moves to Manual Payouts after 3 refusals |
| `ledger-rows-newly-overdue` (5 min, 1 of 2) | `LEDGER_ROW_NEWLY_OVERDUE` | Same |
| `escrow-ledger-invariant` | `ESCROW_LEDGER_INVARIANT` (escrow, escrow-cron, admin) | A money check failed; a decision that fails it is not written (`503 ESCROW_012`) |
| `dispute-verdict-order-mismatch` | `DISPUTE_VERDICT_ORDER_MISMATCH` | The order cannot follow the verdict; reconcile the order |
| `dispute-verdict-wait-overdue` | `DISPUTE_VERDICT_WAIT_OVERDUE`: a `wait_for_delivery` verdict waited 7 days or more | Choose again in Disputes |
| `dispute-verdict-wait-newly-overdue` (5 min, 1 of 2) | `DISPUTE_VERDICT_WAIT_NEWLY_OVERDUE`: a wait just passed 7 days (once per wait, from the hourly sweep only) | Same |
| `dispute-propagation-failed` | `DISPUTE_PROPAGATION_FAILED` | The delivery or order did not follow a frozen dispute |
| `dispute-verdict-settlement-blocked` (hourly, 3 of 4) | `DISPUTE_VERDICT_SETTLEMENT_BLOCKED` | Fix the cause (IAM, order or listing row); the next sweep settles |
| `escrow-delivery-stamp-failures` | `ESCROW_DELIVERY_STAMP_FAILED` (sync, escrow-cron) | Until the stamp lands, auto-release never pays; the hourly sweep retries |
| `order-money-mismatch` | `ORDER_MONEY_MISMATCH` (escrow-cron) | The order does not show what its escrow says |
| `admin-queue-overdue` | `ADMIN_QUEUE_OVERDUE`: an order escrow held 21 days after funding, due in the stuck-order queue for 24 hours | Open `/transactions/{orderId}` |
| `admin-queue-newly-overdue` (5 min, 1 of 2) | `ADMIN_QUEUE_NEWLY_OVERDUE`: an entry just became due for 24 hours (once per entry and due time, so again after a pickup reopen moved its deadline; once per capped escrow whose order is missing or that has none) | Same |
| `risk-settlement-skipped` | `RISK_SETTLEMENT_SKIPPED` (escrow-cron) | The fraud gate left money unmoved; see Fraud Review |
| `risk-score-unavailable` | `RISK_SCORE_UNAVAILABLE` | A risk score read failed |
| `risk-score-truncated` | `RISK_SCORE_TRUNCATED` | A user had too many signal rows and was scored CRITICAL on purpose |
| `risk-score-unknown-record` | `RISK_SCORE_UNKNOWN_RECORD` | Usually Lambdas on different builds; deploy one build everywhere |
| `risk-hold-order-mismatch` | `RISK_HOLD_ORDER_MISMATCH` (escrow) | An admin refund of a held escrow was refused (422) |
| `risk-table-unconfigured` | `RISK_TABLE_UNCONFIGURED` (escrow-cron) | escrow-cron lacks `FRAUD_SIGNALS_TABLE`; deploy the API stack |
| `outcome-label-failed` | `OUTCOME_LABEL_FAILED` (admin, escrow) | The decision stands; only its label row is missing |
| `label-snapshot-failed` | `LABEL_SNAPSHOT_FAILED` (admin) | The label lacks its feature snapshot |

Order deadline and delivery alarms (hourly):

| Alarm | Fires when | What to do |
|-------|-----------|------------|
| `order-deadline-refund-stalled` (3 of 4) | `ORDER_DEADLINE_ROW_FAILED`, `ORDER_DEADLINE_REFUND_WAITING` (order-cron) or `ORDER_STOCK_RESTORE_FAILED` (escrow-cron) | Read the order and fix what holds it |
| `order-deadline-unstamped` (1 period) | `ORDER_DEADLINE_STAMP_FAILED` or `ORDER_DEADLINE_REPAIR_FAILED` | Fix the cause, then invoke order-cron `deadline_repair` |
| `order-deadline-stuck` (3 of 4) | `ORDER_DEADLINE_STUCK` | Read the order, fix what holds it |
| `delivery-overdue` (1 period) | `ORDER_DELIVERY_OVERDUE` or `DROPOFF_QUEUE_NOT_WRITTEN` (order-cron; only with `dropoffClassification`) | Decide the dispute and the trucker's review |

Reputation alarms (5 minute periods unless noted; 1 line fires):

| Alarm | Line | What to do |
|-------|------|------------|
| `reputation-policy-invalid` | `REPUTATION_POLICY_INVALID` | Fix `/{prefix}/reputation/policy`; it applies as containers recycle |
| `reputation-events-truncated` | `REPUTATION_EVENTS_TRUNCATED` | A user has more event rows than `eventsReadCap` |
| `reputation-review-overdue` | `REPUTATION_REVIEW_OVERDUE` | A `DELIVERY_OVERDUE` review waited over 7 days; decide it |
| `reputation-appeal-overdue` | `REPUTATION_APPEAL_OVERDUE` | An appeal waited over 7 days; decide it |
| `reputation-copy-failed` (5 or more in 1 hour) | `REPUTATION_COPY_FAILED` | Copies on listings are stale; the daily job retries |
| `reputation-park-failed` | `REPUTATION_PARK_FAILED` | Check the SQS send permission and queue URL |
| `reputation-fraud-hook-failed` | `REPUTATION_FRAUD_HOOK_FAILED` | A fraud signal from a reputation event was lost |
| `conduct-read-failed` (5 or more in 1 hour) | `CONDUCT_READ_FAILED` | The verified handoffs figure was missing from answers |

Telebirr alarms (only with `enableTelebirrLive`):

| Alarm | Fires when | What to do |
|-------|-----------|------------|
| `order-payment-problems` | `ORDER_PAYMENT_UNMATCHED`, `_DUPLICATE`, `_UNPROCESSED`, `ORDER_STOCK_DECREMENT_FAILED`, `ORDER_ESCROW_CREATE_FAILED` (webhook), `ORDER_PAYMENT_QUERY_UNRESOLVED`, `ORDER_PAYMENT_QUERY_OVERDUE` in 15 minutes | Before refunding, read the order: if its `telebirrPaymentOrderId` is this payment, it funded the order; never refund it |
| `telebirr-inbox-replay-stalled` | No `TELEBIRR_INBOX_REPLAY_RUN` line for 30 minutes (missing data counts as breaching) | The replay rule is disabled, the Lambda fails or its index query fails |
| `telebirr-webhook-5xx` | 5 or more 5xx on the webhook route in 15 minutes | One 500 is normal (a deliberate retry request); several mean payments failing |
| `telebirr-webhook-errors` | A webhook Lambda error (1 within 3 periods of 5 minutes) | A notification that failed before its inbox write comes back only through Telebirr's retries |
| `telebirr-webhook-throttles` | A webhook throttle (1 within 3 periods of 5 minutes) | Check concurrent executions; raise reserved concurrency only for real volume |

### 9.3 Logs

| Log | Retention |
|-----|-----------|
| Lambda log groups `/aws/lambda/{function}` | 3 months by default; 1 year for escrow, escrow-cron and telebirr-webhook; 1 month for fraud-advisory and fraud-ai-reviewer; 1 week for the dev Fayda mock |
| API access log `/aws/apigateway/{prefix}-http-api/access` | 1 year; kept on stack deletion in prod. One JSON line per request: requestId, source IP, time, method, route, path, status, protocol, response length, integration latency, user agent. |
| S3 access logs of the uploads bucket | 365 days |

Sources: `infra/lib/stacks/monitoring-stack.ts` (every Alarm, AnomalyDetectionAlarm, CompositeAlarm, MetricFilter, dashboard widgets, outputs), `infra/lib/stacks/api-stack.ts` (ApiAccessLogs, log retention per function), `.ai/deployment.md` (Monitoring)

## 10. Health check and the System Health page

- `GET /health` is public (no login). It answers `200` with `{"status": "healthy", "timestamp": ...}` and does not touch the database. It only proves the API and that one Lambda start.
- The admin console's System Health page calls `GET /admin/health/overview`. The admin function asks DynamoDB for the status of five tables (users, escrows, orders, crops, trips). Status is `healthy` when all five are `ACTIVE`, otherwise `degraded`. It also shows the region (`AWS_REGION`) and the number of active tables. Uptime is always shown as `N/A`: the server does not measure it. The page does not read CloudWatch alarms.

Sources: `server/src/Functions/HealthCheckFunction.cs`, `server/src/Functions/AdminFunction.cs` (HandleHealthOverviewAsync), `admin/src/pages/SystemHealthPage.tsx`, `admin/src/hooks/useQuery.ts` (useSystemHealth), `infra/lib/stacks/api-stack.ts` (`/health` route)

## 11. Deployment

### 11.1 Stacks

| Stack (CloudFormation name) | Contents | Region |
|-----------------------------|----------|--------|
| `wereda-connect-{env}-database` | DynamoDB tables, uploads and access log buckets | env region |
| `wereda-connect-{env}-api` | Cognito pools, HTTP API, all Lambdas, rules, queues, SSM parameters, secrets, crop photo buckets, Telebirr VPC (live) | env region |
| `wereda-connect-{env}-monitoring` | Dashboard, metric filters, alarms, alarm topic (if monitoring is on) | env region |
| `wereda-connect-{env}-certificate` | ACM certificate for CloudFront | `us-east-1` |
| `wereda-connect-{env}-web` | Website, web app and admin buckets and CloudFront distributions | env region |
| `wereda-connect-{env}-github-actions` | GitHub OIDC deploy role `wereda-connect-{env}-github-deploy` | env region |

The environment is chosen with `--context environment={env}`. An unknown or missing value deploys dev.

### 11.2 How each environment is deployed

| What | Workflow | Trigger | Notes |
|------|----------|---------|-------|
| Server and infrastructure | `deploy-server.yml` | Merge to `main` touching `server/`, `infra/` or the workflow: dev. Workflow dispatch with an environment: dev, staging or prod. | Steps: server unit tests; cross-compile the AOT binary against an old glibc; refuse it if it needs glibc above 2.34; (non-prod) deploy the GitHub Actions stack, then seed the SSM secrets; `cdk deploy --all`; (dev) seed the dashboard admin and run the admin API e2e (non-blocking); run escrow-cron `park_legacy_trucker_legs`. |
| Web app | `deploy-webapp.yml` | Merge to `main` touching `mobile/lib/`, `mobile/web/`, `mobile/assets/`, `mobile/pubspec.yaml` or `mobile/pubspec.lock`, or dispatch | Flutter web build with the API and Cognito values from GitHub secrets; `TELEBIRR_LIVE` from the GitHub environment variable |
| Admin console | `deploy-admin.yml` | Merge to `main` touching `admin/`, or dispatch | Vite build |
| Website | `deploy-website.yml` | Merge to `main` touching `website/`, or dispatch | Astro build |
| Android app | By hand | | `flutter build appbundle --release`, upload to Google Play, staged rollout |

The deploy role trusts only a job that runs on `main` and names the environment (`environment: {env}`). A dispatch from another branch fails at "Configure AWS credentials" with `Not authorized to perform sts:AssumeRoleWithWebIdentity`. `.ai/deployment.md` notes the repo-wide `AWS_DEPLOY_ROLE_ARN` secret holds the dev role.

Web assets: hashed files are cached for a year; `index.html`, `flutter_service_worker.js`, `flutter_bootstrap.js` and the Fayda callback files are revalidated every time. The web app deploy invalidates `/*`.

### 11.3 Order of steps that matters

1. **Secrets before the API stack (dev, staging).** Run `scripts/seed-ssm-secrets.sh {env}` before `cdk deploy`. Without it, Lambdas fail at start with `ParameterNotFound`. CI does this.
2. **Server before web app when a new request header is added.** Deploy the API first so CORS allows the header. A web app that sends a header the API does not allow fails every call.
3. **Telebirr live: Elastic IP first.** Allocate the Elastic IP, give it to Telebirr, then deploy with `telebirrNatEipAllocationId`. Fill the credentials secret after the deploy creates it.
4. **Photo expiry after the backfill.** Deploy the release, run order-cron `backfill_delivery_photo_copies` until `outcome: ok`, then set `deliveryPhotoUploadExpiry: true` for that environment in a reviewed PR.
5. **Flags in the order in section 2.**
6. **Staging before prod**, with smoke tests, and human approval before prod.

### 11.4 Rollback

- **Code and infrastructure:** check out the previous good commit and deploy it (`npx cdk deploy --all --context environment={env}`). CDK replaces the Lambda code and config with that version.
- **One flag:** set it back in `environments.ts` and deploy. `escrowLedgerEnabled` off leaves existing ledger escrows on the ledger. `deliveryPhotoUploadExpiry` off stops new expirations; objects already expired are gone.
- **Data:** point-in-time restore to a new table (section 6.4).
- **Stack in `UPDATE_ROLLBACK_COMPLETE`:** `.ai/deployment.md` says to destroy that stack and redeploy. Do not do this to the database stack in prod without a restore plan.

Sources: `infra/bin/wereda-connect.ts`, `infra/lib/stacks/github-actions-stack.ts`, `infra/lib/stacks/certificate-stack.ts`, `.github/workflows/deploy-server.yml`, `deploy-webapp.yml`, `deploy-admin.yml`, `deploy-website.yml`, `.ai/deployment.md` (sections 1 to 6, CI deploy role trust, S3 Cache Strategy, Rollback, Troubleshooting), `.ai/deployment-checklist.md`, `.ai/telebirr-testing.md` (Go-live sequence)

## 12. Cost guardrails as built

- On-demand DynamoDB billing on every table; no provisioned capacity or auto-scaling.
- ARM64 Lambdas, 256 to 512 MB for most functions; 1024 MB only for the photo processor.
- Reserved concurrency on every function outside dev caps how much each can run at once.
- No NAT Gateway. Only with the live Telebirr gateway: one t4g.nano NAT instance shared by two zones, plus free DynamoDB and S3 gateway endpoints so table and bucket traffic does not go through it.
- Monitoring off in dev (about 15 USD a month saved). Rare log metrics are published without a default value, so they are billed only in hours a line is written. Detailed API metrics only on the webhook route.
- Non-prod secrets in SSM standard tier (free) instead of Secrets Manager.
- Stream filters run before invocation, so unrelated table changes cost no Lambda time.
- Crop photo renditions stay in S3 Standard (the smallest objects cost more in archive classes); originals expire in a day.
- The AI reviewer has a kill switch (off outside dev), a per-run cap (default 5, at most 20), one review per user per UTC day, no automatic retry, and its rule is disabled while off.
- Log retention of 3 months by default.

Sources: `infra/lib/constructs/dynamodb-construct.ts`, `infra/lib/constructs/lambda-construct.ts`, `infra/lib/stacks/api-stack.ts` (natProvider, gateway endpoints, aiReviewEnabled), `infra/lib/stacks/monitoring-stack.ts` (header cost note), `infra/lib/config/environments.ts`

## 13. Operator FAQ

**All Lambdas fail right after a deploy (`Runtime.ExitError`, API answers 500).**
Check the bootstrap's glibc. Lambda `provided.al2023` has glibc 2.34; a binary linked against a newer glibc fails at start (this happened on 2026-10-31). CI refuses such a binary; a manual build is not checked. Check by hand with `readelf -W --version-info bootstrap | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tail -1`. In dev or staging, also check for `ParameterNotFound`: the SSM secrets were not seeded before the deploy.

**Every web app call fails after a release.**
The web app probably sends a header the API's CORS list does not allow. Deploy the server first, then the web app.

**The web app says "App setup incomplete" or "No internet".**
The web build had empty `API_BASE_URL` or `COGNITO_*` values. Set the GitHub secrets for that environment and rebuild.

**The admin console loads without a login page.**
The `VITE_COGNITO_*` build values are missing.

**SMS codes are not arriving.**
In dev this is by design: `SMS_ENABLED=false`, and the code `123456` is accepted. The infra notes say staging also has no deliverable SMS (SNS sandbox). In prod, check the auth Lambda logs for the SNS publish. Sign-in notices on a new device are off unless `NEW_DEVICE_SMS_ENABLED=true`, which no stack sets.

**Phone alerts are not arriving.**
From `.ai/push-notifications-setup.md`: every send fails when the SNS platform application `{prefix}-fcm` is missing or misnamed; no device row means the phone denied notifications or `POST /device-tokens` failed; a stream Lambda never invoked means the stream or its mapping is missing (redeploy the API stack); pushes fail after running when the SNS endpoint is disabled or the FCM credentials are wrong (re-upload the service account key); on Android 13 the user must allow notifications. For order notifications, also check the `notify-dlq-messages` and `notify-stream-iterator-age` alarms.

**Telebirr notifications are rejected.**
The webhook checks in this order and answers 200 to a rejected notification (so Telebirr does not retry it), logging a warning in the telebirr-webhook log group:

1. Source IP, only if `telebirrAllowedIps` is set: "source IP not allow-listed".
2. Body shape: "body refused" or "missing merch_order_id or sign".
3. RSA signature with Telebirr's public key from the credentials secret: "signature verification failed". Check `telebirrPublicKeyPem`. The webhook accepts PSS or PKCS#1 signatures.
4. `notify_time`: missing or unparseable is refused. Order notifications older than 300 seconds are still processed up to 48 hours.
5. `merch_code` must match the secret's merchant: "merch_code does not match this merchant".
6. Replay and amount checks.

A deliberate `500` means a verified payment was not yet recorded or applied; Telebirr retries and the 5 minute inbox replay applies it.

**Our calls to Telebirr time out.**
Telebirr's gateway is reachable only from Ethiopian IPs (`.ai/telebirr-testing.md`). Set `httpProxy` in the credentials secret (or `TELEBIRR_HTTP_PROXY`) to an Ethiopian egress proxy, or confirm with Telebirr that the NAT IP is allow-listed. `scripts/telebirr_reachability.sh` tests a path.

**Prod payments fail with "No Telebirr config source".**
`enableTelebirrLive` is not set in prod (section 2).

**Alarms fire but nobody gets an email.**
No confirmed subscriber on `{prefix}-alarms`. Add the shared address to `alarmEmails` and deploy, then confirm the AWS mail.

**There are no alarms in dev.**
By design: `monitoringEnabled: false` in dev. Deploy with `-c monitoringEnabled=true` for one deploy if needed.

**I changed an SSM parameter and nothing happened.**
Order timings and the reputation policy are read once per Lambda container, and the commission rate is cached for 15 minutes, so changes apply as containers recycle. `dispute-window-hours` and `timeout-days` are not read at all (section 3.1). The next CDK deploy writes the value in the code back. A lowered `silent-buyer-hours` or a raised `reminder-lead-hours` also needs `deadline_repair` (chapter 04, section 12.1, "Changing a timing").

**A CI deploy fails with `Not authorized to perform sts:AssumeRoleWithWebIdentity`.**
Run it from `main`, with a job that sets `environment:`, and check the OIDC subject template (`.ai/deployment.md`, "CI deploy role trust").

**The site shows old content after a deploy.**
Invalidate CloudFront: `aws cloudfront create-invalidation --distribution-id <ID> --paths "/*"`, then hard reload.

**The Android app cannot reach the API (TLS error) on every phone.**
The app pins the Amazon Trust Services root certificates. Run `./scripts/check_cert_pins.sh`; a FAIL means AWS moved a host to a CA outside the bundle (`docs/runbooks/f05-cert-pinning-activation.md`).

**A hand invoke of order-cron is throttled.**
Its reserved concurrency (7) is in use by scheduled runs. Wait a minute and try again.

Sources: `.ai/deployment.md` (section 2, Troubleshooting, Monitoring), `.ai/deployment-checklist.md` (Deployment Steps note), `.ai/push-notifications-setup.md` (section 8), `.ai/telebirr-testing.md`, `server/src/Functions/TelebirrWebhookFunction.cs` (security layers, MaxTimestampSkewSeconds, LateWindow), `server/src/Services/SnsSmsSender.cs`, `server/src/Functions/LoginFunction.cs`, `docs/runbooks/f05-cert-pinning-activation.md`, `infra/lib/stacks/api-stack.ts` (devAuthEnv, AdminUserPool comment)
