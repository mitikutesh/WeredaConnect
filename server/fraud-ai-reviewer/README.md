# fraud-ai-reviewer (FRD-19)

The AI advisory reviewer of the fraud engine (`specs/architecture/fraud-detection-architecture.md` section 21,
decision record `specs/decisions/frd-19-ai-advisory-reviewer.md`). A Node.js 24 Lambda,
`wereda-connect-<env>-fraud-ai-reviewer`. Its one dependency is the official Claude API SDK (`@anthropic-ai/sdk`,
pinned by `package-lock.json` and bundled in the asset with its `node_modules`); the AWS SDK for JavaScript v3 that
reads the API key ships with the Lambda runtime.

It is the only code that talks to the Claude API (api.anthropic.com). The advisory cron (`FraudAdvisoryCronFunction`,
AOT .NET) invokes it synchronously with a redacted timeline of one HIGH or CRITICAL user; it answers a verdict, and
the cron writes the `AI_ADVISORY` signal row. Its IAM role may only read the API key (the SSM parameter in dev and
staging, the Secrets Manager secret in prod), plus the CloudWatch Logs writes every Lambda role has: no table, no
queue, no other Lambda. It runs outside any VPC, so it reaches the API over the internet without a NAT. The cron's
role is the one granted `lambda:InvokeFunction` on it; no resource policy restricts other principals of the account
that hold a broad invoke permission.

## What it does

1. Kill switch: answers `{ "ok": false, "error": "disabled" }` unless `AI_REVIEW_ENABLED` is `true`.
2. Rebuilds the request from an allow-list of fields, cutting every value to `[A-Za-z0-9_.:-]` (no free text reaches
   the model), and refuses (`invalid_input`, no call) a timeline holding a run of 9 or more digits.
3. Reads the API key once per container (`src/claude.js`). A missing key, the seeded `PLACEHOLDER` or any value that
   does not start with `sk-ant-` throws `api_key_unconfigured` before any request.
4. Sends one Messages API request (`client.messages.create`, no SDK retry, 25 second timeout): the fixed system
   prompt (`src/prompt.js`, cached), the timeline as data in the user turn, effort `low`, and a JSON schema for the
   answer (`concern`: `none`, `low`, `medium` or `high`; `explanation`).
5. Answers `{ ok, concern, explanation, model, inputTokens, outputTokens }`, or `{ ok: false, error }` for a refusal
   (`refused`), a cut answer (`truncated`) or anything outside the schema (`unparsable`). An API error (401, 429, 529,
   a timeout) is thrown, so the invocation reports a function error and the `fraud-advisory-errors` alarm counts it.
   A 401 also drops the cached key, so a rotated key is read on the next call.
6. Logs one JSON line per review (`FRAUD_AI_REVIEWER`: outcome, model, concern, token counts), never the timeline,
   the explanation or the key.

## Configuration

| Variable | Meaning |
|----------|---------|
| `AI_REVIEW_ENABLED` | Kill switch, `true` to call the Claude API (CDK `aiReviewEnabled`, default off) |
| `AI_REVIEW_MODEL_ID` | Claude API model id, e.g. `claude-haiku-5-5` (CDK `aiReviewModelId`; synth fails on a Bedrock id) |
| `ANTHROPIC_API_KEY_ARN` | Where the key is: the SSM parameter name `/wereda-connect-<env>/anthropic/api-key` (dev, staging) or the Secrets Manager secret ARN (prod). Never the key itself |
| `AI_REVIEW_EFFORT` | `output_config.effort`, default `low`; set it empty for a model without effort (Haiku 4.5 and older) |

## The API key

Create the key in the Claude Console (platform.claude.com), ideally in a workspace of its own with a spend limit:
the key can call any model, so the limit is the cap that the per-model IAM grant used to be. Then, in dev or
staging (the deploy seeds the parameter as `PLACEHOLDER`):

```bash
# Write the key to a file only you can read, so it stays out of the shell history.
aws ssm put-parameter --name /wereda-connect-dev/anthropic/api-key --type SecureString --overwrite \
  --value file://$HOME/claude-key.txt --region eu-north-1
rm $HOME/claude-key.txt
```

Use the default `aws/ssm` KMS key (no `--key-id`): the reviewer may read the parameter but has no `kms:Decrypt` on
a customer-managed key. In prod, put the key into the Secrets Manager secret `/wereda-connect-prod/anthropic/api-key`
instead. A running container keeps a key it already read until a 401; a new key reaches it on its next cold start
or after the old key is revoked.

## Tests

```bash
cd server/fraud-ai-reviewer
npm ci --ignore-scripts
npm run build   # node --check of every file
npm test        # node --test with a fake Claude API and fake AWS reads; no network call
```

CI runs them (`.github/workflows/fraud-ai-reviewer-tests.yml`) on every change in this folder, Dependabot bumps
included. The cron validates every answer again in C#, under CI (`.ai/testing.md`, section "AI Advisory Reviewer").

The deploy needs the dependencies installed first: `deploy-server.yml` runs `npm ci --omit=dev --ignore-scripts`
here before the AWS credentials exist, and the synth fails if `node_modules` is missing (outside the unit tests).

The request never carries the label map (`aiLabels`, FUP-145): the cron keeps it for the advisory row, and the
allow-list in `src/review.js` would drop such a field anyway.
