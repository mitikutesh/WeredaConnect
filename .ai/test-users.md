# Test Users (Dev Environment)

Persistent test users seeded in Cognito + DynamoDB for the `dev` environment.
Created by `scripts/seed-test-users.sh`. These users can be used for E2E testing,
Playwright web tests, Maestro mobile tests, and manual QA.

## Credentials

| Role | Phone | Password | Display Name | Woreda | Language |
|------|-------|----------|--------------|--------|----------|
| **farmer** | `+251900100001` | `TestPass1dev` | Abebe Kebede | Debre Birhan | am |
| **trucker** | `+251900100002` | `TestPass1dev` | Tadesse Worku | Addis Ababa | am |
| **buyer** | `+251900100003` | `TestPass1dev` | Meron Alemu | Dire Dawa | en |

**All users share the same password:** `TestPass1dev`

## Admin User (admin dashboard)

The admin dashboard (`admin/`) does **not** use the pool above. It authenticates
against a dedicated **AdminUserPool** (`infra/lib/stacks/api-stack.ts`), and
authorization is by membership in the Cognito **`admin` group** — the three
marketplace users above are not admins and cannot log in to the dashboard.

**Dev: CI seeds it.** Every `deploy-server.yml` run for dev ends with
"Seed the dashboard admin user" (`scripts/seed-admin-user.sh` with the pool and
client ids read from that deploy's CDK outputs) followed by a non-blocking
"Admin dashboard API e2e" (`scripts/e2e_admin.py`: Cognito login + every
dashboard endpoint). Check the run log (`gh run view <id> --log`) for both. The
seed step also warns when the `COGNITO_ADMIN_USER_POOL_ID` secret has drifted
from the deployed pool. Staging/prod are never auto-seeded.

The script is idempotent (safe to re-run; also resets a forgotten password) and
verifies at the end that login works and the token carries the `admin` group.
Run it by hand only when you need a different admin or a non-dev environment:

**First-time setup (dev) — the command that works today:**

```bash
ADMIN_USER_POOL_ID=eu-north-1_hSYkEt6nd ADMIN_CLIENT_ID=4dntti20l1if7jfutdskjdkrmm bash seed-admin-user.sh
```

Passing the IDs explicitly skips CFN-output auto-discovery, which fails when the
CloudShell/CLI identity lacks `cloudformation:DescribeStacks`. These are the
**dev** AdminUserPool values; if the pool is ever replaced, re-read them from the
ApiStack outputs `AdminUserPoolId` / `AdminClientId` (also printed in every
`deploy-server.yml` CI run log).

**No AWS CLI on your machine?** Run it in CloudShell:

1. AWS Console (account `471112574693`) → region `eu-north-1` → open **CloudShell**.
2. **Actions → Upload file** → pick `scripts/seed-admin-user.sh`.
3. Run the command above. Success ends with `Login OK, token carries 'admin' group.`

**Functional check without AWS CLI:** `python3 scripts/e2e_admin.py` (dev
defaults baked in; `--base-url`, `--client-id`, `--phone`, `ADMIN_PASSWORD` to
override). Exit 2 means the login failed, so the user is not seeded yet.

| Role | Phone | Password | Notes |
|------|-------|----------|-------|
| **admin** | `+251900100009` | `AdminPass1dev` | member of the `admin` group (override via `ADMIN_PHONE` / `ADMIN_PASSWORD` env vars) |

The deployed admin app (`dev-admin.weredaconnect.com`) gets its Cognito config
baked in by CI from the GitHub secrets `COGNITO_ADMIN_USER_POOL_ID` /
`COGNITO_ADMIN_CLIENT_ID` — keep those in sync with the pool too. For running
the admin app **locally**, create `admin/.env` (never committed) — see
`admin/README.md` for the dev values. Without this env, admin login fails with
a generic "service unavailable" before any credential check.

## API Details

- **API URL:** `https://vhhm8gh9c1.execute-api.eu-north-1.amazonaws.com`
- **Cognito Pool:** `eu-north-1_1LL9tzoxw`
- **Client ID:** `5s1bblbi8vl6cb58q02vk9paml`
- **Auth Flow:** `USER_PASSWORD_AUTH`

## Login Example (curl)

```bash
curl -X POST https://vhhm8gh9c1.execute-api.eu-north-1.amazonaws.com/auth/login \
  -H "Content-Type: application/json" \
  -d '{"phoneNumber": "+251900100001", "password": "TestPass1dev"}'
```

## Login Example (Python)

```python
import json
from urllib.request import Request, urlopen

BASE_URL = "https://vhhm8gh9c1.execute-api.eu-north-1.amazonaws.com"

def login(phone: str, password: str = "TestPass1dev") -> dict:
    req = Request(f"{BASE_URL}/auth/login", method="POST",
                  data=json.dumps({"phoneNumber": phone, "password": password}).encode(),
                  headers={"Content-Type": "application/json"})
    with urlopen(req, timeout=30) as resp:
        return json.loads(resp.read())

# Login as farmer
farmer = login("+251900100001")
farmer_token = farmer["tokens"]["idToken"]

# Login as trucker
trucker = login("+251900100002")
trucker_token = trucker["tokens"]["idToken"]

# Login as buyer
buyer = login("+251900100003")
buyer_token = buyer["tokens"]["idToken"]
```

## When to Use Which User

| Scenario | User | On Lite dev (since 2026-12-27) |
|----------|------|-------------------------------|
| Create crop listings | farmer (`+251900100001`) | Works |
| Browse/buy crops, create orders | buyer (`+251900100003`) | Works. An order is a request with no money |
| Create trip listings, accept deliveries | trucker (`+251900100002`) | Trips work. Deliveries do not exist (`DELIVERY_NOT_AVAILABLE`) |
| Full marketplace flow | All three | Listing, request, accept, mark completed, rate. No payment, no delivery |
| Escrow payment testing | buyer initiates, farmer receives | Not available: `/escrow/*` answers 404 |
| Delivery state machine | trucker updates status | Not available |

## Lite on dev (WC-281)

Dev is the Lite release (`specs/contracts/lite-mode.md`, runbook in `.ai/deployment.md`). What a tester needs to know:

- **New sign-ups need no SMS.** Dev runs with `DEV_OTP_BYPASS=true` and `SMS_ENABLED=false`
  (`infra/lib/stacks/api-stack.ts`), so no SMS is sent and the code is always `123456`
  (`server/src/Services/OtpService.cs`). Register with any unused `+2519...` number, a name and a
  password of 12 characters or more with a small letter, a capital letter, a number and a symbol,
  then type `123456` on the code screen. There is no Fayda step.
- **The three test users above still sign in** with the same password. Orders they made in the full
  app are shown read-only as "Older order".
- **Lite scenarios to test:** a buyer shows a farmer's or trucker's number (30 listings a day), opens a
  chat from a listing (20 new conversations a day), sends a request (20 a day); the farmer accepts or
  declines; either side marks an accepted request completed or cancels it; buyer and farmer rate each
  other; Block user and Report user from the chat menu; account deletion.
- **The fraud rules still run.** A test user who trips them can
  reach the CRITICAL tier and is then refused new listings, trips, requests and reveals with
  `FRAUD_ACCOUNT_HELD`. An admin clears it in the admin console, Fraud Review, by approving or
  whitelisting the user's signals. After the audit of 2027-01-01 the shared farmer user was left in
  that state (`TASK.md`, LITE-12).
- **No real SMS, push or Android run has been done for Lite.** See `TASK.md`, "Lite release (WC-281)".

## Re-seeding

If users are deleted or corrupted, re-run:

```bash
./scripts/seed-test-users.sh
```

The script is idempotent — it skips existing users and ensures passwords are correct.
