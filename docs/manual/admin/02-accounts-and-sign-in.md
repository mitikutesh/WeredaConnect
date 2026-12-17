# Accounts and Sign-in

What this chapter covers: how farmers, truckers and buyers create an account, prove their phone and national ID (Fayda), sign in online and offline, reset a password, confirm risky actions, edit their profile and delete their account. It also covers how administrators sign in to the admin console, every rate limit on these paths, and what an admin can do to a user's sign-in.
For the rest of the admin console (user lists, fraud review, reputation, escrows) see chapter "12 Admin console guide".

---

## 1. The moving parts

| Part | What it does | Where |
|------|--------------|-------|
| User pool `wereda-connect-{env}-users` | Holds farmer, trucker and buyer logins. Username is the phone number. Stores `custom:role`, `custom:woreda`, `custom:displayName`, `custom:preferredLanguage`. | Cognito, `infra/lib/stacks/api-stack.ts` |
| Mobile app client `wereda-connect-{env}-mobile` | The only client of the user pool. Password login is allowed only through the server (`ADMIN_USER_PASSWORD_AUTH`), never directly from the app. | same |
| Admin pool `wereda-connect-{env}-admins` | Holds administrator logins. Separate from the user pool. No self sign-up. | same |
| Users table | The profile row: role, woreda, names, Fayda fields, `isPhoneVerified`, `suspended`, `deletionState`, known devices. | DynamoDB |
| Rate-limits table | Login, OTP, registration and per-IP counters, plus short-lived "auth state" rows (OTP codes, Fayda login state, used Fayda proofs). | DynamoDB |
| Auth Lambdas | `auth-register`, `auth-verify-otp`, `auth-login`, `auth-refresh`, `auth-logout`, `auth-password-reset`, `auth-fayda-verify`. | `server/src/Functions` |

Every phone number is rewritten to the form `+251` followed by 9 digits before any check. The server accepts `+251XXXXXXXXX`, `00251XXXXXXXXX` and `0XXXXXXXXX` (spaces and hyphens are removed first). `0912345678` and `+251912345678` are the same account.

Sources: `infra/lib/stacks/api-stack.ts` (UserPool, MobileClient, AdminUserPool), `server/src/Validation/RequestValidator.cs` (NormalizePhoneNumber)

---

## 2. Registration

### 2.1 Who can register and what they must give

Anyone can register as one of three roles: **farmer**, **trucker** or **buyer**. The role is chosen once. A user cannot change it later; only an admin can (section 12). Admins are never created through registration.

Registration always needs a Fayda verification first (section 7). The app runs the Fayda login, receives a short-lived verification token, then sends `POST /auth/register`.

| Field | Rule | Error |
|-------|------|-------|
| `phoneNumber` | Required. Ethiopian format as above. | `AUTH_001` |
| `password` | Required. 8 to 128 characters, at least one lowercase letter and one digit. | `AUTH_002` |
| `role` | Required. `farmer`, `trucker` or `buyer` (any case). | `AUTH_003` |
| `woreda` | Required, at most 100 characters. | `AUTH_004` |
| `displayName` | Optional, at most 100 characters. May not be "Deleted user" (any case, trimmed). | `AUTH_007` |
| `preferredLanguage` | Optional, default `am`. One of `en`, `am`, `om`. | `AUTH_007` |
| `buyerType` | Buyers only, optional: `private` or `company`. Farmers and truckers may not send it. | `AUTH_007` |
| `companyName` | Required when `buyerType` is `company`, not allowed otherwise, at most 100 characters. | `AUTH_007` |
| `faydaVerificationToken` | Required. Checked last, so a form with other mistakes reports those first. | `AUTH_021` |
| Phone number inside `displayName`, `woreda` or `companyName` | Refused, because these texts are shown to other users before escrow opens contact. | `AUTH_027` |

Password policy note: the server checks the rule above. The Cognito pool has its own policy: in dev and staging it matches (8 characters, lowercase, digit). In **prod** the Cognito pool asks for **12 characters with lowercase, uppercase, digit and symbol**. A prod password that passes the server check but not Cognito's is refused by Cognito with `AUTH_002` ("Password must be at least 8 characters with a lowercase letter and a number"), so the message a prod user sees understates the real rule.

| Environment | Server rule | Cognito user pool rule |
|-------------|-------------|------------------------|
| dev | 8 to 128, lowercase, digit | min 8, lowercase, digit |
| staging | 8 to 128, lowercase, digit | min 8, lowercase, digit |
| prod | 8 to 128, lowercase, digit | min 12, lowercase, uppercase, digit, symbol |

Sources: `server/src/Validation/RequestValidator.cs` (ValidateRegisterRequest, ValidatePassword), `server/src/Services/CognitoAuthService.cs` (RegisterAsync), `infra/lib/stacks/api-stack.ts` (passwordPolicy)

### 2.2 Registration flow, step by step

1. The request is parsed and the phone normalised. A missing language becomes `am`.
2. Field validation (table above). Any failure answers `400` with every field error.
3. **Per-IP cap:** at most 10 registrations per source IP per hour (`429 AUTH_006`, with `Retry-After`). Every request that passed validation counts.
4. The Fayda verification token is checked: signature, issuer, audience, purpose, expiry (30 minutes, 30 seconds clock tolerance). Bad or expired: `400 FAYDA_001`.
5. **Fayda ID already used?** If another account holds this Fayda ID:
   - If that account never proved its phone (profile `isPhoneVerified` false and its Cognito user unconfirmed or missing), it is treated as this person's own abandoned sign-up and is removed.
   - Otherwise: `409 FAYDA_004` "This Fayda ID is already linked to another account."
6. **One token, one account:** the token's id is written once into the auth-state store for 45 minutes. A second use answers `400 FAYDA_001` "This verification token has already been used". Every later failure releases the id so the user can retry with the same token.
7. **Per-phone cap:** at most 5 successful registrations per phone per UTC day (`429 AUTH_006` "Too many registration attempts. Please try again tomorrow."). The day is the UTC date, so it rolls over at 03:00 Ethiopian time.
8. Cognito sign-up. If the phone already has an **unconfirmed** Cognito user (code never entered), that user is deleted and the sign-up repeated. A **confirmed** user answers `409 AUTH_005`.
9. If an older profile row holds the same phone under another user id: an unverified one is deleted; a verified one is someone's real account, so the new Cognito user is rolled back and the request answers `409 AUTH_005` "This phone number is already registered. Please sign in or contact support."
10. **Phone proof decision.** If Fayda released a phone number and it equals the registration phone, the SIM is proven: the Cognito user is confirmed, tokens are issued, the answer is `201` with tokens. Otherwise the answer is `202` with `otpRequired: true` and an SMS code is sent (section 3).
11. The profile row is written: `faydaVerified` true, `faydaVerifiedAt`, `fullName` from Fayda, `isPhoneVerified` true only in the proven case, the registering device id (from the `X-Device-Id` header) as the first known device.
12. If writing the profile fails, the Cognito user is deleted again so the phone is not stuck, and the answer is `500 AUTH_007` "Registration could not be completed. Please try again."

| Outcome | HTTP | Body |
|---------|------|------|
| Phone proven by Fayda | `201` | tokens, user, "Registration successful. Fayda identity verified." |
| SMS code needed | `202` | `otpRequired: true`, `otpExpiresAt`, no tokens, "Enter the code we sent by SMS to confirm your phone number." |
| Code could not be issued | `202` | `otpExpiresAt` null, "We could not send a code right now. Please request a new one." A code that was issued but whose SMS failed answers like the row above. |

Role differences: none in the flow. Only buyers may send `buyerType` and `companyName`.

Sources: `server/src/Functions/RegisterFunction.cs` (FunctionHandler, CompleteRegistrationAsync, IsPhoneProven, IsAbandonedSignUpAsync), `server/src/Services/FaydaOidcService.cs` (ValidateVerificationToken), `server/src/RateLimiting/RateLimitService.cs` (CheckRegistrationAllowedAsync)

---

## 3. Phone verification by SMS code (OTP)

### 3.1 When it is needed

Only when Fayda did not release the same phone number at registration. Until the code is entered the Cognito user is **unconfirmed** and the profile has `isPhoneVerified` false. Such a user cannot sign in: login answers `403 AUTH_016` "Phone number not verified. Please complete OTP verification."

### 3.2 The code

| Property | Value | Configured in |
|----------|-------|---------------|
| Length | 6 digits | `OtpService` (random, `D6`) |
| Validity | 5 minutes (300 s) | `OtpService.ValiditySeconds` |
| Resend cooldown | 60 seconds per phone | `OtpService.ResendCooldownSeconds` |
| Storage | HMAC-SHA256 hash only, bound to phone and to the registration's user id | `OtpService`, key `AUTHSTATE#OTP#{phone}` |
| Wrong-code attempts | 3 failures, then refused for the rest of a 5 minute window counted from the first failure | `RateLimitService.MaxOtpAttempts`, `OtpWindowSeconds` |
| Sends per phone | 10 per UTC day (the registration's first SMS counts) | `RateLimitService.MaxOtpSendsPerDay` |
| Per IP (verify and resend together) | 30 per 5 minutes | `VerifyOtpFunction.IpMaxPer5Min` |
| SMS channel | Amazon SNS, type `Transactional`, sent straight to the phone number | `SnsSmsSender` |
| SMS text | In the user's language. English: "WeredaConnect code: 123456. Valid for 5 minutes. Do not share it." Amharic and Afan Oromo versions say the same. | `OtpSms.Compose` |

No sender ID is set in code; the SNS account defaults apply.

The app shows a 60 second countdown before its Resend button works again.

### 3.3 Verify flow (`POST /auth/verify-otp`, body phone, code, password)

1. Validation: phone (`AUTH_001`), code required (`AUTH_009`), code must be exactly 6 digits (`AUTH_011`), password required (`AUTH_002`).
2. Per-IP cap (30 per 5 minutes, `429 AUTH_006`).
3. Attempt cap: if 3 wrong codes were already entered in the current window: `400 AUTH_012` "Maximum OTP verification attempts exceeded. Please request a new OTP."
4. **The password is checked first**, before the code is used up. A wrong password answers `401 AUTH_014`. This stops someone who re-registered a pending phone from getting it confirmed with the real owner's code.
5. The code is checked. Wrong or expired: `400 AUTH_012` "Invalid or expired code. Please request a new one." and one failed attempt is counted.
6. Success clears the attempt counter. If the account is suspended: `403 AUTH_025`. If the code belongs to a different registration of the same phone: `400 AUTH_012` "This code belongs to a different registration."
7. The Cognito user is confirmed, `phone_number_verified` is set in Cognito and `isPhoneVerified` true on the profile. A retry after success is harmless.
8. Tokens are returned (same shape as login).

Note: a wrong password in verify-otp does not count towards the login lockout of section 4.

### 3.4 Resend flow (`POST /auth/resend-otp`, body phone)

1. Per-IP cap (30 per 5 minutes, shared with verify).
2. Daily cap: 10 sends per phone per UTC day (`429 AUTH_006` "Too many verification codes requested today").
3. The answer is always `200` "If this number is awaiting verification, a new code has been sent." whether or not the phone exists or is pending. `otpExpiresAt` is filled only when a code was really issued.
4. Within 60 seconds of the last code: `429 AUTH_006` "Please wait before requesting another code." with the seconds left.

A new code does **not** reset the wrong-attempt counter. After 3 wrong codes the user must wait until 5 minutes after the first wrong code, even with a fresh code.

### 3.5 Dev behaviour

| Flag | dev | staging | prod | Effect |
|------|-----|---------|------|--------|
| `DEV_OTP_BYPASS` (register and verify-otp Lambdas) | `true` | unset | unset (refused by the production guard) | Code `123456` is accepted for any pending phone. |
| `SMS_ENABLED` (register and verify-otp Lambdas) | `false` | unset (SMS on) | unset (SMS on) | In dev no SMS is sent at all; the server logs "OTP SMS not sent". |

The bypass is also refused at runtime when the Lambda's name contains `-prod-` or ends with `-prod`, or `ENVIRONMENT` is `prod`/`production`.

Sources: `server/src/Functions/VerifyOtpFunction.cs`, `server/src/Services/OtpService.cs`, `server/src/Services/SnsSmsSender.cs`, `server/src/Helpers/DevBypass.cs`, `server/src/RateLimiting/RateLimitService.cs`, `infra/lib/stacks/api-stack.ts` (devAuthEnv, ProductionBypassGuard), `mobile/lib/features/auth/screens/otp_verification_screen.dart` (resendCooldown)

---

## 4. Sign-in (online)

### 4.1 Login flow (`POST /auth/login`, body phone and password)

1. Validation: phone (`AUTH_001`), password required (`AUTH_002`).
2. **Per-IP cap:** 20 attempts per source IP per 5 minutes (`429 AUTH_006` "Too many requests from this network"). Every attempt counts, successful or not.
3. **Lockout check:** if this phone is locked, answer `403 AUTH_015` "Account locked due to too many failed attempts." with the seconds remaining. This happens **before** the password is checked, so even the right password is refused while locked.
4. The password is checked by Cognito through the server (`ADMIN_USER_PASSWORD_AUTH`).
   - Wrong password or unknown phone: `401 AUTH_014` "Invalid phone number or password." (same answer for both, so nobody can test which phones exist). One failure is counted (4.2).
   - Unconfirmed phone: `403 AUTH_016`. Not counted as a failure.
   - Cognito asks for any challenge (MFA, new password): treated as `401 AUTH_014`, and counted.
   - Cognito busy: `429 AUTH_006`. Cognito down: `503 AUTH_008`. Neither is counted.
5. Success clears the failure counter.
6. The profile row is read by the Cognito user id (`sub`), then by phone as a fallback. Missing: `404 AUTH_013` "User profile not found. Please contact support."
7. **Deleted account** (`deletionState` `cognito_pending` or `completed`): `401 AUTH_014`, same as a wrong password. An account whose deletion is `in_progress` may still sign in so the app can finish the deletion.
8. **Suspended account** (`suspended` true on the profile): `403 AUTH_025` "This account has been suspended. Please contact support."
9. **Device tracking:** the `X-Device-Id` header is compared with the account's known devices (up to 10 kept). A device not seen before (and not the very first) is logged as `LOGIN_NEW_DEVICE` and the answer carries `newDevice: true`. An SMS warning is sent only when `NEW_DEVICE_SMS_ENABLED=true`; infra sets this flag nowhere, so **no new-device SMS is sent in any environment**.
10. `200` with tokens and the user profile.

Note on device tracking: the login Lambda has only read access to the users table (`grantReadData` in `api-stack.ts`). The write that remembers a new device therefore fails and is only logged as a warning. In practice the known-device list holds the registering device, and every sign-in from another install is reported as new.

Sources: `server/src/Functions/LoginFunction.cs` (FunctionHandler, TrackDeviceAsync), `server/src/Services/CognitoAuthService.cs` (LoginAsync), `server/src/Helpers/DeviceIdentity.cs`, `infra/lib/stacks/api-stack.ts` (loginFn grants)

### 4.2 Failed attempts and account lockout

The lockout is the server's own logic in the rate-limits table, not a Cognito feature.

| Rule | Value | Constant |
|------|-------|----------|
| Failures that lock | 3 | `RateLimitService.MaxLoginFailures` |
| Window for counting | 15 minutes from the first failure | `LoginLockoutSeconds` (counter lifetime) |
| Lock length | 15 minutes from the failure that locked | `LoginLockoutSeconds = 900` |
| What counts | Only `AUTH_014` (wrong password, unknown phone, any Cognito challenge, a Cognito-disabled user) | `LoginFunction` |
| What clears it | A successful login, or the first login attempt after the lock has expired | `ResetLoginAttemptsAsync`, `CheckLoginAllowedAsync` |
| Key | `LOGIN#{phone}`, so per phone, across all devices and IPs | |

How it unlocks: there is no admin unlock button and no timer job. The lock simply expires. The next attempt after the 15 minutes deletes the old counter and the user starts with 3 fresh tries. A password reset does **not** clear the lock.

The 3rd wrong password itself already answers `AUTH_015` with `Retry-After: 900`.

Worked example: a buyer types a wrong password at 10:00, 10:04 and 10:06. The 10:06 attempt answers `AUTH_015`, locked until 10:21. At 10:15 they type the right password and still get `AUTH_015` (about 360 seconds left). At 10:22 the right password works. If instead their wrong tries were at 10:00, 10:10 and 10:20, the counter from 10:00 expired at 10:15, so the 10:20 try is the first of a new window and nothing is locked.

Unknown phones are counted too, so a stranger typing a wrong number can lock that number's owner for 15 minutes.

Sources: `server/src/RateLimiting/RateLimitService.cs` (CheckLoginAllowedAsync, RecordFailedLoginAsync, IsWindowExpired), `server/src/Functions/LoginFunction.cs`

### 4.3 Tokens

All three tokens come from Cognito.

| Token | Lifetime | Used for |
|-------|----------|----------|
| ID token | 15 minutes | **The bearer token the API expects.** It carries `custom:role`, `sub`, `auth_time` and the audience the API checks. |
| Access token | 15 minutes | Returned but not usable on the API: the gateway's JWT authorizer checks the audience, which access tokens do not carry. |
| Refresh token | 7 days from login | Getting new ID and access tokens. Cognito does not rotate it: the same refresh token is reused until it expires 7 days after the login. |

The same lifetimes apply to the admin pool's client. `expiresIn` in the response is 900 seconds. `auth_time` in the ID token is the moment of the last password entry and keeps that value across refreshes; step-up (section 6) relies on it.

Routes behind the user authorizer accept only ID tokens of the mobile client. Admin routes accept only ID tokens of the admin client.

Sources: `infra/lib/stacks/api-stack.ts` (accessTokenValidity, idTokenValidity, refreshTokenValidity, jwtAuthorizer, adminJwtAuthorizer), `mobile/lib/core/network/auth_interceptor.dart` (onRequest), `admin/src/lib/api.ts`, `server/src/Helpers/AuthHelper.cs` (GetAuthTime)

### 4.4 Refresh (`POST /auth/refresh`)

1. Body must carry `refreshToken` (`400 AUTH_017`).
2. Per-IP cap: 60 per 5 minutes (`429 AUTH_006`).
3. Cognito refresh. Invalid, expired, revoked (logout, suspension, role change, deletion): `401 AUTH_018` "Refresh token is invalid or expired." Cognito does not say which.
4. The profile is read. A deleted account: the refresh token is revoked and the answer is `401 AUTH_014`. A suspended account: the refresh token is revoked, a weight-0 fraud signal `SUSPENDED_TOKEN_USE` ("AUTH_025: a refresh token of a suspended profile was refused.") is recorded for the admin, and the answer is `403 AUTH_025`.
5. `200` with a new ID and access token; `refreshToken` is null.

The app refreshes on its own when a request gets `401`. If refresh fails it signs the user out.

Sources: `server/src/Functions/RefreshFunction.cs`, `server/src/Services/CognitoAuthService.cs` (RefreshAsync), `mobile/lib/core/auth/token_refresh.dart`

### 4.5 Logout (`POST /auth/logout`)

Logout is per device, not global. It revokes the one refresh token sent.

1. Needs a valid ID token (route is behind the authorizer). No caller: `401 AUTH_020`.
2. The server first finds out who owns the refresh token in the body. An unknown, expired or already revoked token answers `200` (nothing to revoke).
3. A refresh token of a different user: `403 AUTH_026` "The refresh token does not belong to the signed-in user."
4. The token is revoked in Cognito. `200` "Successfully logged out."

Already issued ID tokens stay valid until their 15 minutes run out.

What the app does on logout, in order: unregisters the push token (`DELETE /device-tokens`), starts the server revocation, forgets the refresh token, cancels this user's pending payment intents and clears this user's local business data, clears the offline credential cache (default), clears the session and shows the login screen. The app never waits on the network to finish logging out.

**Global sign-out** (all devices) happens only when an admin suspends a user or changes their role (section 12), and at the start of an account deletion.

Sources: `server/src/Functions/LogoutFunction.cs`, `mobile/lib/features/auth/bloc/auth_bloc.dart` (_onAuthLogoutRequested), `server/src/Functions/AdminFunction.cs` (ApplyAccountControlAsync), `server/src/Services/AccountDeletionService.cs` (step 6)

### 4.6 Suspended and disabled users

There is one admin control, **suspend**. It does three things: sets `suspended` true on the profile, disables the Cognito user, and signs the user out of every device (revokes all refresh tokens). There is no separate "disable" action.

What the suspended user experiences:

| Moment | Answer |
|--------|--------|
| Signing in with the right password | Usually `401 AUTH_014` "Invalid phone number or password": Cognito refuses a disabled user, and that refusal counts as a failed attempt, so after 3 tries `AUTH_015`. Only if the Cognito disable failed does the user see `403 AUTH_025`. |
| App refreshing its token | `401 AUTH_018` (token revoked) or `403 AUTH_025`. Either way the app signs out. |
| A write (`/sync`, device token, Fayda link) with a still-valid ID token | `403 AUTH_025`. The app signs out and says the account is suspended. |
| Reads with a still-valid ID token | Keep working for at most the 15 minutes the token has left. |
| Verify-otp | `403 AUTH_025`. |
| Account deletion | `403 ACCOUNT_003` "This account is suspended. Contact support to delete it." |

Sources: `server/src/Functions/AdminFunction.cs` (ApplyUserActionAsync, ApplyAccountControlAsync), `server/src/Functions/LoginFunction.cs`, `server/src/Functions/RefreshFunction.cs`, `server/src/Helpers/AccountDeletionGuard.cs` (RefusalFor), `mobile/lib/core/auth/session_signals.dart` (accountSuspended)

---

## 5. Offline sign-in and session restore

### 5.1 Mobile app (Android)

The app is offline-first. After every successful online sign-in it keeps, per phone number on that device:

- a PBKDF2-HMAC-SHA256 hash of the password (100,000 iterations, 32-byte key, a device salt) in secure storage,
- the tokens in secure storage,
- the user profile in the encrypted local database.

Choosing online or offline: when the phone has any network, the app signs in online. If that fails with a network error it falls back to the offline cache. With no network it goes straight to the offline cache. When the device has a network, the request timed out and there is no offline cache, the app says the network is too slow instead of "log in online first".

| Rule | Value |
|------|-------|
| Offline session lifetime | 48 hours since the last online sign-in or token refresh. After that the cache is deleted and an online sign-in is needed. Each successful refresh restarts the 48 hours. |
| Wrong offline password, 1st | locked 1 minute |
| 2nd | locked 5 minutes |
| 3rd | locked 15 minutes |
| 4th | locked 1 hour |
| 5th within 24 hours | cached credentials deleted, online sign-in required |
| Scope | Per phone number, per device. Each user of a shared phone has a separate counter. |
| Cache cleared on | Explicit logout (default), 48 hour expiry, 5 failures, account deletion |

The offline lockout is separate from the server lockout of section 4.2. An offline failure never reaches the server, and a server lockout does not block offline sign-in on a phone that already has a cache.

Session restore: when the app starts with a stored session it signs the user in without a password, even if the tokens have expired, and refreshes lazily when the first request needs it.

Role on the device: the app follows the role in the ID token (`custom:role`), which is the role the server's checks read. An online sign-in, a session restore and an offline sign-in use the token's role when it differs from the profile, and a token refresh or a password step-up that brings a token with another role switches the signed-in session to it (section 12). A token the app cannot read keeps the profile's role.

App lock: when the user has turned on the app lock, the app covers itself with a device prompt (fingerprint or phone PIN) after a session restore and after more than 5 minutes in the background. The Fayda browser trip never triggers it.

Sources: `mobile/lib/core/auth/offline_auth_cache.dart`, `mobile/lib/core/auth/auth_service.dart` (login, loginOffline), `mobile/lib/features/auth/bloc/auth_bloc.dart`, `mobile/lib/features/auth/widgets/app_lock_gate.dart`, `mobile/lib/core/security/app_lock_service.dart` (backgroundTimeout)

### 5.2 Web app

- There is **no offline password sign-in on web**: the web cache's password check always answers "no".
- The session (tokens and profile) is kept in browser storage so it survives a page reload. A cached session older than 48 hours is treated as missing and the user must sign in online.
- A cache written before the 48 hour stamp existed counts as not expired.
- The app lock does nothing on web.
- Browser storage is shared by every tab: a tab whose stored session now belongs to another account is refused and told so.

Sources: `mobile/lib/core/auth/offline_auth_cache_web.dart` (verifyPassword, _isExpired), `mobile/lib/core/network/auth_interceptor.dart`, `mobile/lib/core/auth/session_signals.dart`

---

## 6. Step-up: "Confirm it's you"

Some actions need proof that the person holding the phone is the account owner right now, not just a long-lived session. There are two proofs:

- **Fresh password:** the ID token's `auth_time` is at most 300 seconds old (`AUTH_040` "Please sign in again to confirm this action.").
- **Fresh Fayda login:** the profile's `faydaAuthenticatedAt`, written by every successful `/user/fayda-link`, is at most 300 seconds old (`AUTH_041` "Confirm it's you with Fayda to continue with this payment.").

| Setting | Default | Environment variable | Set in infra |
|---------|---------|----------------------|--------------|
| Step-up window | 300 s | `STEP_UP_MAX_AGE_SECONDS` | not set anywhere, default applies in dev, staging, prod |
| Password step-up threshold (disputes) | 10,000 ETB | `STEP_UP_THRESHOLD_ETB` | not set anywhere |
| Fayda threshold (payments, KYC) | 10,000 ETB | constant `KycPolicy.FaydaThresholdEtb` | fixed in code |

### 6.1 Which actions ask for it

| Action | Who | Proof needed |
|--------|-----|--------------|
| Paying for an order (`/sync` payment, `/escrow/initiate`) | Buyer | See 6.2 |
| Opening a dispute | Buyer or the party disputing | Fresh password when the amount is 10,000 ETB or more (an unreadable amount counts as 10,000) |
| Cancelling an order already accepted | Farmer | Fresh password, any amount. Only where `COMMITMENTS_ENABLED` is on (dev today). |
| Dropping out of an accepted delivery | Trucker | Fresh password, any amount. Only where `COMMITMENTS_ENABLED` is on (dev today). |
| Deleting the account | Any role | Fresh password |

### 6.2 Payments in detail

The buyer's risk tier (from fraud scoring, chapter on fraud) adds proofs.

| Risk tier | Amount up to 10,000 ETB | Amount above 10,000 ETB |
|-----------|-------------------------|-------------------------|
| LOW | Fresh password | Fresh Fayda login (no password) |
| MEDIUM | Fresh password | Fresh Fayda login, then fresh password |
| HIGH | Fresh Fayda login, then fresh password | Fresh Fayda login, then fresh password |
| CRITICAL | Refused, account held | Refused, account held |

Before the step-up, the KYC gate runs (section 7.5).

Worked example: a LOW-risk buyer signed in at 09:00 and pays 8,000 ETB at 09:03. `auth_time` is 180 s old, the payment goes through. Paying another 8,000 ETB at 09:20 answers `AUTH_040`; the app asks for the password, signs in again, and resends. Paying 12,000 ETB at any time needs a Fayda login in the last 5 minutes; the app opens the Fayda prompt and resends once the link succeeds.

What the user sees: the app shows a "Confirm it's you" dialog with the phone filled in and asks for the password. It calls `POST /auth/login` again, so **a wrong password here counts towards the 3-strike lockout of section 4.2**. For `AUTH_041` it opens the Fayda flow. Queued payments wait and are retried after the user confirms. Cancelling the prompt quiets it for a cooldown.

Sources: `server/src/Helpers/StepUpPolicy.cs` (IsFresh, Check, CheckPayment, PaymentNeedsFayda), `server/src/Functions/SyncFunction.cs` (payment step-up, dispute step-up), `server/src/Functions/SyncFunction.Commitments.cs` (IsFreshSignIn), `server/src/Services/OrderCommitment.cs`, `server/src/Functions/EscrowFunction.cs`, `server/src/Functions/AccountDeletionFunction.cs`, `mobile/lib/features/auth/widgets/step_up_dialog.dart`, `mobile/lib/features/auth/widgets/security_prompt_listener.dart`

### 6.3 SMS MFA

| Pool | dev | staging | prod |
|------|-----|---------|------|
| User pool (farmers, truckers, buyers) | MFA off | MFA off | MFA optional, SMS and authenticator app allowed |
| Admin pool | MFA optional | MFA optional | MFA required |

For marketplace users MFA plays no part in practice. The app has no MFA enrolment screen, and the server's password login does not answer MFA challenges: if Cognito ever asked a prod user for an MFA code, the login would answer `401 AUTH_014` and count as a failure. Step-up (above) is the second factor that is actually used. Admin MFA is in section 11.

Sources: `infra/lib/stacks/api-stack.ts` (mfa, mfaSecondFactor), `server/src/Services/CognitoAuthService.cs` (LoginAsync, challenge case)

---

## 7. Fayda national ID verification

### 7.1 Routes

| Route | Auth | Purpose |
|-------|------|---------|
| `POST /auth/fayda-start` | public | Start a Fayda login for **registration**. Returns `state`, `authorizeUrl`, `expiresAt`. |
| `POST /auth/fayda-verify` | public | Finish it: code and state in, a 30 minute verification token out (used once by `/auth/register`). |
| `POST /user/fayda-start` | signed in | Start a Fayda login bound to the caller's account (link, re-verify, payment step-up). |
| `POST /user/fayda-link` | signed in | Finish it: the caller's profile becomes Fayda-verified and `faydaAuthenticatedAt` is stamped. |

All four share one per-IP cap: 30 requests per 5 minutes (`429 AUTH_006`).

### 7.2 How the login works

1. Start: the server makes a random `state`, `nonce` and PKCE verifier and keeps them for 10 minutes. The app opens the returned Fayda page. Only these return addresses are allowed: `weredaconnect://fayda-callback`, `weredaconnect://fayda-link-callback`, and in mock or sandbox mode the web app's `fayda-callback.html` pages (`400 AUTH_007` otherwise).
2. The user logs in at Fayda (VeriFayda eSignet) with a one-time code. We ask Fayda for the name and phone number only.
3. Verify or link: the state is used up exactly once. Unknown, expired, reused, started for another purpose or user, or a different return address: `400 FAYDA_002`. The server swaps the code for tokens (PKCE, signed client assertion), checks the ID token (issuer, audience, lifetime, signature, nonce), reads name and phone from Fayda's signed user info.
4. Fayda unreachable: `503 FAYDA_003`. Code rejected: `400 FAYDA_001`.

### 7.3 Registration verify

After the exchange: if the Fayda ID belongs to an account that already proved its phone, `409 FAYDA_004`. Otherwise a verification token is returned, valid 30 minutes. It contains the Fayda ID, the name and, when Fayda released one, the phone number. That phone is what lets registration skip the SMS code (section 2.2 step 10).

### 7.4 Link (after registration)

1. Deleting or deleted account: `410 ACCOUNT_004`. Suspended: `403 AUTH_025`. Checked before the code is used, so the attempt is not wasted.
2. The Fayda ID is held by another account: `409 FAYDA_004`.
3. **Identity must be the account owner's:**
   - The account already has a Fayda ID: only the same ID is accepted (`403 FAYDA_005` "This Fayda ID does not match the one on your account.").
   - The account has none: Fayda must release a phone number (`403 FAYDA_007` "We could not confirm this Fayda ID belongs to your account." when it does not), and that phone must equal the account's phone (`403 FAYDA_006`).
4. Saved: `faydaId`, `faydaVerified` true, `faydaVerifiedAt` (kept from the first time), `faydaAuthenticatedAt` now, `fullName` if empty, and `isPhoneVerified` true when Fayda's phone matches.

### 7.5 What Fayda verification unlocks (the KYC gate on payments)

Every buyer payment for an order goes through this gate before any money moves:

| Check | Refusal `ORDER_KYC_REQUIRED` reason | Message |
|-------|------------------------------|---------|
| Buyer's phone verified | `buyer_phone` | "Verify your phone number before paying." |
| Farmer's phone verified | `farmer_phone` | "The farmer's phone number is not verified yet." |
| Above 10,000 ETB: buyer Fayda-verified | `buyer_fayda` | "Verify your Fayda ID to pay more than 10,000 ETB." |
| Above 10,000 ETB: farmer Fayda-verified | `farmer_fayda` | "The farmer must verify their Fayda ID for orders above 10,000 ETB." |
| Profiles cannot be read | `unavailable` | "Identity verification is unavailable right now." |

The app offers the buyer a Fayda button only for a `buyer_*` reason; a farmer-side reason cannot be fixed by the buyer. After the buyer verifies, the app resends the same payment.

Since registration always requires Fayda, every account registered under the current rules is Fayda-verified from the start. Accounts without Fayda are older ones; they use the link route.

### 7.6 Modes: mock, sandbox, live

The server code is the same in every mode; only the issuer, client id and private key differ.

| Mode | Where allowed | dev | staging | prod |
|------|---------------|-----|---------|------|
| `mock` (own fake provider, `tools/fayda-mock`) | non-prod | **configured** (`faydaMode: 'mock'`) | not set | refused at synth |
| `sandbox` (real VeriFayda sandbox with the shared test client) | dev only | via `-c faydaMode=sandbox` | refused | refused |
| `live` (real VeriFayda with our own client id) | any | via `-c faydaMode=live` plus `faydaClientId` | needs config | needs config |

staging and prod have no `faydaMode` in `environments.ts`; their client id parameter stays the seeded placeholder until an operator configures live Fayda. The `-c faydaMode=` override is refused outside dev.

| Flag | dev | staging | prod | Effect |
|------|-----|---------|------|--------|
| `DEV_FAYDA_BYPASS` | `true` | unset | refused | The code `test-code-123` is accepted on verify and link, identity `FAYDA-DEV-001`, name "Test User", no phone. Link only accepts it for an account already holding that ID. |
| `FAYDA_MOCK` | `true` (mock mode) | unset | refused | The mock is offered the account's own identity as a hint on `/user/fayda-start`; web callback pages allowed. |
| `FAYDA_SANDBOX` | only in sandbox mode | unset | refused | The provider is given the sandbox client's registered redirect (default `http://localhost:3000/callback`), which a local relay forwards. |

Sources: `server/src/Functions/FaydaVerifyFunction.cs` (HandleStartAsync, HandleVerifyAsync, HandleLinkAsync, CheckIdentityMatch, ExchangeAsync), `server/src/Services/FaydaOidcService.cs`, `server/src/Models/FaydaDtos.cs`, `server/src/Helpers/KycPolicy.cs`, `server/src/Functions/SyncFunction.cs` (CheckPaymentKycAsync), `infra/lib/config/environments.ts` (faydaMode), `infra/lib/stacks/api-stack.ts` (Fayda section), `mobile/lib/features/auth/widgets/kyc_required_dialog.dart`

---

## 8. Forgot password and reset

Only marketplace users have this flow. Admins do not (section 11).

### 8.1 Request a code (`POST /auth/forgot-password`, body phone)

1. Phone validation (`AUTH_001`).
2. Per-IP cap: 10 per 15 minutes (`429 AUTH_006`).
3. Code-attempt cap: refused when 3 failures were already recorded for this phone in the current 5 minute window (`400 AUTH_012`). This is the **same counter** as wrong OTP codes (`OTP#{phone}`).
4. Cognito sends the reset code by SMS itself (not through the app's SMS sender). The delivery channel is SMS: the pool's recovery setting is phone only.
5. The answer is always `200` "If this number is registered, a verification code has been sent." For an **unknown phone** the answer is the same, but a failure is recorded on that phone's counter.
6. Cognito busy: `429 AUTH_006`. Cognito down: `503 AUTH_008`. These also record a failure.

The dev OTP bypass does not apply here: the reset code always comes from Cognito.

### 8.2 Set the new password (`POST /auth/reset-password`, body phone, code, new password)

1. Phone validation, code required (`400 AUTH_022`), new password required (`400 AUTH_024`).
2. Per-IP cap: 10 per 15 minutes (separate from the forgot-password count).
3. Same code-attempt cap as above.
4. Cognito checks the code and sets the password.

| Result | Answer | Counted as failure |
|--------|--------|--------------------|
| Wrong code | `400 AUTH_022` "Invalid or expired verification code." | yes |
| Expired code | `400 AUTH_023` "Verification code expired." | yes |
| Unknown phone | `400 AUTH_022` (same as wrong code, no enumeration) | yes |
| Password refused by Cognito | `400 AUTH_024` "Password does not meet requirements." | no |
| Success | `200` "Password reset successful. You can now log in with your new password." | counter not cleared |

### 8.3 What a reset does and does not do

- It does **not** sign out other devices: no global sign-out is called. Existing refresh tokens keep working until they expire (7 days after their login) unless the user logs out on that device.
- It does **not** clear the login lockout. A user locked with `AUTH_015` must still wait out the 15 minutes before signing in with the new password.
- It does **not** update the offline cache on other phones. On a phone with a cache, the old password keeps working offline until the cache expires (48 hours) or the user signs in online with the new one.
- Who can request: anyone who knows a phone number. Only the SIM holder receives the code.
- A suspended user can reset the password, but still cannot sign in.

How a locked user gets back in: wait 15 minutes from the locking attempt, then sign in. If they forgot the password, reset it, then sign in after the lock has expired.

The Cognito code's lifetime is not set in our code (Cognito decides it).

Sources: `server/src/Functions/PasswordResetFunction.cs` (HandleForgotPassword, HandleResetPassword, EnforceOtpRateLimitAsync), `server/src/Services/CognitoAuthService.cs` (ForgotPasswordAsync, ConfirmForgotPasswordAsync), `infra/lib/stacks/api-stack.ts` (accountRecovery, passwordResetFn env)

---

## 9. User profile and language

### 9.1 Reading the profile (`GET /user/profile`)

Served by the sync Lambda. Returns the caller's own profile, read strongly consistent: user id, display name, full name, role, woreda, preferred language, buyer type, company name, version. It does not return the Fayda ID, phone, known devices or flags.

| Answer | When |
|--------|------|
| `401 UNAUTHORIZED` | no caller |
| `404 AUTH_013` | no profile row |
| `410 ACCOUNT_004` | deletion started or finished |
| `403 AUTH_025` | suspended |
| `503 USER_PROFILE_UNAVAILABLE` | row could not be read |

### 9.2 Editing the profile (the `/sync` `user` entity)

Edits travel in the offline sync queue like any other change, so a user can edit offline.

- Only `update`, and only of the caller's own profile (`USER_PROFILE_UNAUTHORIZED` otherwise).
- Editable: `displayName`, `woreda`, `companyName` (company buyers only), `preferredLanguage`. Role, phone, Fayda fields, verification flags and suspension can never change here.
- Text is trimmed. A value equal to the stored one is ignored. Changed values may not be empty, longer than 100 characters, or "Deleted user" (display name). A phone number in any of them: `AUTH_027`.
- Language must be `en`, `am` or `om`, stored lower case.
- A change of name, woreda or company is saved together with a `profile_edited` audit row (old and new values). A language-only change writes no audit row.
- Errors come back as operation errors: `USER_PROFILE_VALIDATION`, `USER_PROFILE_NOT_FOUND`, `USER_PROFILE_CONFLICT` (concurrent write, the app retries), `USER_PROFILE_UNAVAILABLE`.

### 9.3 Where the language is used

The profile's `preferredLanguage` chooses the language of the OTP SMS and the new-device SMS text. Cognito's `custom:preferredLanguage` is written only at registration and is not updated by later edits. An offline sign-in carries no language, so the device keeps its current one.

Sources: `server/src/Functions/SyncFunction.UserProfile.cs` (HandleProfileReadAsync), `server/src/Functions/SyncFunction.cs` (ProcessUserAsync), `server/src/Helpers/UserProfileEdit.cs`, `server/src/Models/AuthDtos.cs` (UserProfileDto), `server/src/Functions/VerifyOtpFunction.cs` (OtpSms)

---

## 10. Device tokens (push notifications)

`POST /device-tokens` registers the phone's FCM token for push alerts; `DELETE /device-tokens` removes it (the app calls it on logout).

| Rule | Value |
|------|-------|
| Platforms accepted | `android` only (default when omitted). Anything else: `400 DEVICE_TOKEN_VALIDATION` "platform must be 'android'." |
| Token | required (`400 DEVICE_TOKEN_VALIDATION`) |
| No caller | `401 DEVICE_TOKEN_UNAUTHORIZED` |
| Deleting or deleted account | `410 ACCOUNT_004` |
| Suspended account | `403 AUTH_025` |
| Server error | `500 DEVICE_TOKEN_SERVER_ERROR` |
| DELETE of an unknown token | `204`, nothing happens; a user can only remove their own registration |

Shared phones: one phone has one FCM token. When a second user signs in on a phone whose token is still registered to the first user (their logout never reached the server), registration removes the first user's row and moves the push endpoint to the new user. If that removal fails, the endpoint is disabled so the first user's notifications stop, and the call fails so the app tries again.

Sources: `server/src/Functions/DeviceTokenFunction.cs`, `infra/lib/stacks/api-stack.ts` (DeviceTokenFunction)

---

## 11. Admin sign-in (admin console)

### 11.1 The admin pool

| Setting | dev | staging | prod |
|---------|-----|---------|------|
| Self sign-up | no | no | no |
| Sign in with | phone number | phone number | phone number |
| MFA | optional | optional | **required** |
| MFA factors | SMS, authenticator app | SMS, authenticator app | SMS, authenticator app |
| Password policy | min 8, lowercase, digit | min 8, lowercase, digit | min 12, lowercase, uppercase, digit, symbol |
| Temporary password valid | 7 days | 7 days | 7 days |
| Account recovery | none (no forgot password) | none | none |
| ID and access token | 15 minutes | 15 minutes | 15 minutes |
| Refresh token | 7 days | 7 days | 7 days |

Why MFA is only optional outside prod: dev and staging cannot deliver SMS, and with MFA required every admin without an authenticator would get an undeliverable SMS challenge and be locked out.

The admin console signs in from the browser with `USER_PASSWORD_AUTH` against the admin pool. There is **no server-side lockout counter for admins**; the section 4.2 rules apply only to marketplace users.

### 11.2 The admin sign-in screens

1. Phone and password. The phone is checked and normalised in the browser first.
2. Depending on what Cognito asks:
   - **New password** (an admin created with a temporary password): choose a new one, typed twice.
   - **Authenticator code**: 6 digits. When both SMS and authenticator are enrolled, the console always picks the authenticator.
   - **SMS code**: 6 digits (only deliverable in prod).
   - **Set up authenticator** (MFA required and none enrolled): the console shows the secret key and an `otpauth://` link (issuer "WeredaConnect Admin", 6 digits, 30 seconds), asks for the first code and an optional device name.
3. **Admin group gate:** after any successful sign-in, the console reads `cognito:groups` from the ID token. Without the group `admin` it signs out at once and shows "Access denied. Admin privileges required."
4. The console sends the **ID token** as the bearer on every admin call. A `401`, or a `403` without an error code, sends the admin back to the login screen.

| Message key | Shown when |
|-------------|------------|
| "Invalid phone number or password" | wrong password or unknown admin |
| "Please verify your phone number first." | admin user not confirmed |
| "Password reset required. Please contact support." | Cognito demands a reset |
| "Too many attempts. Please try again later." | Cognito throttling |
| "Your sign-in session expired. Please sign in again." | the challenge step took too long or was used up |
| "The new password does not meet the security requirements." | new password refused |
| "Service temporarily unavailable." | anything else, or missing admin pool config in the build |

### 11.3 The server-side admin check

Every `/admin/*` route sits behind the admin pool's authorizer and then `AdminAuthHelper`:

- **Admin access** (`IsAdmin`): member of the `admin` group, or a role claim `admin` (`role` or `custom:role`). Otherwise `403 ADMIN_001` "Admin access required."
- **Money-moving admin actions** use the stricter `IsInAdminGroup`: only membership of the `admin` group counts, never the role claim.

The group membership is read from `cognito:groups` in the authorizer context, and from the raw ID token as a fallback because the gateway drops array claims.

### 11.4 Creating an admin

- **dev (and any non-prod deploy using the script):** `scripts/seed-admin-user.sh` runs after every dev deploy (`deploy-server.yml`). It creates the user (default phone `+251900100009`), sets a permanent password, clears MFA preferences, adds the user to the `admin` group and checks that the login works.
- **prod:** admins are created by hand. Steps, in the AWS console or CLI against the admin pool: create the user with the phone number as username (a temporary password, or set a permanent one), add the user to the group `admin`. On first sign-in the admin chooses a new password if the password was temporary, then enrols the authenticator.
- Adding to the group is what grants access. A user in the admin pool but not in the group cannot use the console.
- An admin who forgets the password cannot reset it from the console. Another operator resets it in Cognito.

Sources: `infra/lib/stacks/api-stack.ts` (AdminUserPool, AdminClient, AdminGroup), `admin/src/lib/auth.ts`, `admin/src/pages/LoginPage.tsx`, `admin/src/lib/api.ts`, `admin/src/i18n/en.json`, `server/src/Helpers/AdminAuthHelper.cs`, `scripts/seed-admin-user.sh`, `infra/lib/stacks/github-actions-stack.ts` (SeedAdminUser)

---

## 12. What an admin can do to a user's sign-in

All through `POST /admin/users/{id}/action` with an `action`. The console's user detail page shows **Suspend / Activate** and **Verify** buttons. `change_role` exists in the API but has no button. Everything else about users is in chapter "12 Admin console guide".

| Action | Profile change | Cognito change | Effect on sign-in |
|--------|----------------|----------------|-------------------|
| `suspend` (optional `reason`) | `suspended` true, `suspendReason` | user disabled, all refresh tokens revoked (global sign-out) | Section 4.6. Live ID tokens die within 15 minutes. |
| `unsuspend` | `suspended` false, reason removed | user enabled | User can sign in again. The login lockout counter is not cleared. |
| `verify` | `faydaVerified` true | none | Passes the KYC gate above 10,000 ETB. Does **not** set a Fayda ID or `faydaAuthenticatedAt`, so the Fayda step-up on large payments still needs a real Fayda login. |
| `change_role` (`newRole` farmer, trucker or buyer) | `role`, and the stored rating rebuilt for the new role (chapter "08 Ratings and reputation", section 2.11) | `custom:role` rewritten, global sign-out | User must sign in again; the new token carries the new role. `admin` is refused (`ADMIN_011`). |

If the Cognito part fails, the profile change is kept and the answer says so: "User action 'suspend' recorded, but the sign-in service update failed for: disable, sign-out." In that case the profile flag still blocks login (`AUTH_025`), refresh and writes, but Cognito itself still accepts the password.

For `change_role` a signed-in app can meet the new role before the user signs in again:

- when only the sign-out failed, the user stays signed in and the next token refresh (within 15 minutes) brings the new role;
- when the user confirms a payment, a dispute or a deletion with their password (the "Confirm it's you" step-up) while their old token still lives (up to 15 minutes after the change). This needs no failure: the sign-out ends the refresh token, and the step-up is a fresh sign-in.

The phone and web apps then switch to the new role by themselves: screens opened over the tabs and any dialog (the step-up's included) close, the new role's tabs load fresh, and the step-up counts as not confirmed, so the old role's payment or dispute is not sent. My Crops and My Trips show only the user's own listings or trips from the first moment. Changes the old role queued offline are still sent and refused by the role checks (`ROLE_FORBIDDEN` fraud signals).

When the profile was written but `custom:role` could not be (the note names "role"), the app keeps the role in the user's token, which is the old one, until the action is sent again: the server's checks read the token, so the user is never shown a role every request refuses.

`change_role` answers `500 ADMIN_500` when ratings arrived for the user during three tries in a row (each try reads again after a short wait); nothing of the last try was written, so send it again. With more than 99 ratings to re-flag, the ones past the first 99 are written after the role; if they keep losing races the role change still stands and the server logs `RATING_ROLE_FLAGS_LEFT` (chapter "08 Ratings and reputation", section 2.11).

The reason `fraud_confirmed` is reserved for the Fraud Review "reject" action (`400 ADMIN_017` if typed here). That action suspends and signs out through the same code.

There is no admin action to reset a user's password, unlock a login lockout, or sign out without suspending.

| Error | Meaning |
|-------|---------|
| `ADMIN_005` | invalid or missing body |
| `ADMIN_007` | user not found |
| `ADMIN_008` | `newRole` missing |
| `ADMIN_009` | action missing or unknown |
| `ADMIN_011` | `newRole` not farmer, trucker or buyer |
| `ADMIN_017` | reserved suspend reason |

Sources: `server/src/Functions/AdminFunction.cs` (HandleUserActionAsync, ApplyUserActionAsync, ApplyAccountControlAsync), `server/src/Services/RatingRoleRebuild.cs`, `server/src/Services/CognitoAuthService.cs` (AdminDisableUserAsync, AdminEnableUserAsync, AdminGlobalSignOutAsync, AdminSetRoleAsync), `admin/src/pages/UserDetailPage.tsx`, `mobile/lib/features/auth/bloc/auth_bloc.dart` (_onTokensRefreshed), `mobile/lib/screens/main_navigation.dart`, `mobile/lib/core/routing/app_router.dart` (RoleScopedPage, closeOverPages), `mobile/lib/features/auth/widgets/step_up_dialog.dart`, `mobile/lib/core/auth/auth_service.dart` (jwtRole)

---

## 13. Account deletion

### 13.1 Policy

Any farmer, trucker or buyer can delete their own account from Profile, "Delete account", on mobile and web. The app needs a network for it. Deletion is **immediate and final**: no grace period. Admins have no delete button.

`DELETE /user/account` with body exactly `{ "confirm": true }`.

### 13.2 Order of checks

1. No profile: `404 AUTH_013`.
2. A deletion already started or finished: resume it (no new password needed) or replay the success.
3. Suspended: `403 ACCOUNT_003`.
4. Body not exactly `{ "confirm": true }`: `400 ACCOUNT_001`.
5. **Blockers** (below): `409 ACCOUNT_002` "Finish or cancel your active orders, deliveries and disputes before deleting your account." with up to 20 listed items and the full count.
6. Fresh password (section 6): `403 AUTH_040`.
7. The deletion runs.

### 13.3 What blocks deletion

| Blocker type | When |
|--------------|------|
| `order` | An order in `payment_submitted`, `funded`, `awaiting_transport`, `accepted`, `pickup_confirmed`, `in_transit`, `delivered` or `disbursing`, or any status not known to the rules. For a buyer also `payment_failed` when there is payment evidence (a checkout slot or a payment reference). |
| `dispute` | A disputed order, escrow or delivery. |
| `escrow` | An escrow not `completed`, `cancelled` or `refunded`. For a trucker, any escrow whose trucker payout is still pending. |
| `delivery` | A delivery not `delivered`, `cancelled` or soft-deleted. |
| `payment_review` | A buyer's captured payment that was never applied and has no recorded manual refund. |

Unpaid orders (`created`, `pending_payment`, and `payment_failed` without buyer payment evidence) do not block. The deletion cancels them with reason `account_deleted`.

The app lists blockers by type and each order or delivery opens on tap.

### 13.4 What happens, in order

1. Marked `in_progress`, audit row `account_deletion_started`.
2. **Signed out of every device** (all refresh tokens revoked).
3. Listings withdrawn: crops `available`/`reserved` become `deleted`; trips `open`/`matched` become `cancelled`. Other listings keep their status. All are scrubbed of the name.
4. Unpaid orders cancelled (audit `order_cancelled`).
5. Blockers checked again. If a payment arrived meanwhile, the deletion is **aborted**: account live again (withdrawn listings and cancelled orders stay so), audit `account_deletion_aborted`, answer `409`.
6. Per-table erasure (13.5).
7. The users row becomes a tombstone (`cognito_pending`).
8. The Cognito user is deleted, audit `account_deleted`, state `completed`. `200 { deleted: true, deletionState: "completed", deletedAt }`.

If a run is cut short (the request stops starting writes after 24 seconds) the answer is `503 ACCOUNT_005` with `Retry-After: 2`, and the next request resumes.

### 13.5 Erased vs kept

| Data | Treatment |
|------|-----------|
| Users row | Tombstone keeping only `userId`, `role`, `deletionState`, `deletionRequestedAt`, `deletedAt`, `createdAt`, `updatedAt`, `version`. Phone, names, Fayda ID and everything else go. |
| Cognito user | deleted |
| Orders, escrows | kept as money records; the user's copied name becomes "Deleted user" |
| Deliveries | kept as evidence; name becomes "Deleted user", the user's phone removed |
| Ratings | comments removed, stars kept |
| Messages, buyer intents and their match events | deleted |
| Device tokens and push endpoints | deleted |
| Own notification inbox | deleted; in the other parties' inboxes the user's name becomes "Deleted user" |
| Reputation events | deleted |
| Reputation appeal photos | deleted only while `reputationPenalties` is on (off in dev, staging and prod today, so the step is skipped) |
| Transaction audit, escrow audit | kept untouched |
| Rate-limit counters, fraud signals, listing reports, trip locations | kept until their own expiry |

After deletion, login and refresh answer `401 AUTH_014` (the same as a wrong password); other routes answer `410 ACCOUNT_004`. The app wipes everything it kept for that account. Since phone and Fayda ID are gone from the tombstone and the Cognito user is deleted, the same phone and Fayda ID can register again.

### 13.6 Completion sweep

| Item | Value |
|------|-------|
| Schedule | every 6 hours (EventBridge rule `wereda-connect-{env}-account-deletion-sweep`) |
| Picks up | deletions in `in_progress` or `cognito_pending` started more than 1 hour ago |
| Guarantee | every started deletion completes or aborts within 24 hours |
| Logs | `ACCOUNT_DELETION_INCOMPLETE` per row it finishes, aborts or fails on; `ACCOUNT_DELETION_STUCK` when a row fails in two runs |
| Manual action | `{"action":"reapply","userIds":[...]}` reruns the erasure for finished deletions after a backup restore |

| Error | Meaning |
|-------|---------|
| `400 ACCOUNT_001` | body is not `{ "confirm": true }` |
| `409 ACCOUNT_002` | blockers |
| `403 ACCOUNT_003` | suspended |
| `410 ACCOUNT_004` | account being or already deleted (other routes) |
| `503 ACCOUNT_005` | started, not finished, retry |
| `403 AUTH_040` | password needed |
| `500 AUTH_007` | failed before anything was written |

Sources: `server/src/Functions/AccountDeletionFunction.cs`, `server/src/Services/AccountDeletionService.cs` (RequestAsync, ContinueAsync, ScanAsync, ApplyPolicyAsync, SweepAsync), `server/src/Services/AccountDeletionPolicy.cs`, `server/src/Data/AccountDeletionRepository.cs`, `infra/lib/stacks/api-stack.ts` (AccountDeletionSweepSchedule), `mobile/lib/features/account/presentation/screens/delete_account_screen.dart`

---

## 14. Rate limits on all auth paths

### 14.1 Server counters (rate-limits table)

| Limit | Value | Key | Error |
|-------|-------|-----|-------|
| Login, per phone | 3 failures, 15 minute lock | `LOGIN#{phone}` | `403 AUTH_015` |
| Login, per IP | 20 per 5 minutes | `IP#login#{ip}` | `429 AUTH_006` |
| Register, per phone | 5 per UTC day | `REGISTER#{phone}#{date}` | `429 AUTH_006` |
| Register, per IP | 10 per hour | `IP#register#{ip}` | `429 AUTH_006` |
| OTP / reset code wrong attempts, per phone | 3 per 5 minute window | `OTP#{phone}` (shared by verify-otp, forgot-password, reset-password) | `400 AUTH_012` |
| OTP sends, per phone | 10 per UTC day | `OTPSEND#{phone}#{date}` | `429 AUTH_006` |
| OTP resend cooldown | 60 seconds | `AUTHSTATE#OTP#{phone}` | `429 AUTH_006` |
| Verify-otp and resend-otp, per IP | 30 per 5 minutes | `IP#otp#{ip}` | `429 AUTH_006` |
| Refresh, per IP | 60 per 5 minutes | `IP#refresh#{ip}` | `429 AUTH_006` |
| Forgot-password, per IP | 10 per 15 minutes | `IP#forgot#{ip}` | `429 AUTH_006` |
| Reset-password, per IP | 10 per 15 minutes | `IP#reset#{ip}` | `429 AUTH_006` |
| Fayda routes, per IP | 30 per 5 minutes | `IP#fayda#{ip}` | `429 AUTH_006` |

Windows are fixed: they start at the first counted request and end a fixed time later. Expired counters are reset in code, not left to the table's automatic expiry.

### 14.2 Gateway and Lambda limits

| Limit | Value |
|-------|-------|
| API Gateway stage default (all routes) | 25 requests per second, burst 50 |
| Reserved concurrency | register 20, verify-otp 20, login 20, refresh 20, logout 20, password reset 10, Fayda 20, device tokens 10, account deletion 5, deletion sweep 1 |

### 14.3 WAF

A WAF rule set exists in code (`infra/lib/constructs/waf-construct.ts`) but is **not attached to anything**. The public API is an HTTP API, which WAF cannot protect directly. Today there is no WAF in front of the auth endpoints; the counters above are the protection.

Sources: `server/src/RateLimiting/RateLimitService.cs`, the per-function `Ip*` constants in `LoginFunction.cs`, `RegisterFunction.cs`, `VerifyOtpFunction.cs`, `RefreshFunction.cs`, `PasswordResetFunction.cs`, `FaydaVerifyFunction.cs`, `server/src/Services/OtpService.cs`, `infra/lib/stacks/api-stack.ts` (stageThrottling, reservedConcurrentExecutions), `infra/lib/constructs/waf-construct.ts`

---

## 15. Error codes in this chapter

| Code | HTTP | Meaning |
|------|------|---------|
| `AUTH_001` | 400 | phone missing or wrong format |
| `AUTH_002` | 400 | password missing or does not meet the rule |
| `AUTH_003` | 400 | role missing or invalid |
| `AUTH_004` | 400 | woreda missing or too long |
| `AUTH_005` | 409 | phone already registered |
| `AUTH_006` | 429 | a rate limit, cooldown or Cognito throttling |
| `AUTH_007` | 400 / 500 | bad body or other field; registration could not be completed |
| `AUTH_008` | 503 | Cognito or a required service unavailable |
| `AUTH_009` | 400 | OTP code missing |
| `AUTH_011` | 400 | OTP code not 6 digits |
| `AUTH_012` | 400 | OTP code invalid, expired, other registration, or attempts used up |
| `AUTH_013` | 404 | profile not found |
| `AUTH_014` | 401 | wrong phone or password; also a deleted account, a Cognito-disabled user, an unanswered challenge |
| `AUTH_015` | 403 | login locked |
| `AUTH_016` | 403 | phone not verified yet |
| `AUTH_017` | 400 | refresh token missing |
| `AUTH_018` | 401 | refresh token invalid, expired or revoked |
| `AUTH_020` | 401 | no caller identity |
| `AUTH_021` | 400 | Fayda verification token missing at registration |
| `AUTH_022` | 400 | reset code wrong (or unknown phone) |
| `AUTH_023` | 400 | reset code expired |
| `AUTH_024` | 400 | new password missing or refused |
| `AUTH_025` | 403 | account suspended |
| `AUTH_026` | 403 | logout with another user's refresh token |
| `AUTH_027` | 400 | phone number inside name, woreda or company name |
| `AUTH_031` | 401 | Fayda link routes without a caller |
| `AUTH_040` | 403 | fresh password needed |
| `AUTH_041` | 403 | fresh Fayda login needed |
| `FAYDA_001` | 400 | Fayda code or verification token invalid, expired or already used |
| `FAYDA_002` | 400 | Fayda state unknown, expired, reused, foreign, or redirect mismatch |
| `FAYDA_003` | 503 | Fayda unavailable |
| `FAYDA_004` | 409 | Fayda ID already linked to another account |
| `FAYDA_005` | 403 | link: Fayda ID differs from the account's |
| `FAYDA_006` | 403 | link: Fayda phone differs from the account's |
| `FAYDA_007` | 403 | link: Fayda released no phone, ownership cannot be confirmed |
| `ORDER_KYC_REQUIRED` | sync error | payment refused by the KYC gate (reason token says whose verification) |
| `ACCOUNT_001` to `ACCOUNT_005` | see 13.6 | account deletion |
| `DEVICE_TOKEN_*` | see 10 | device tokens |
| `USER_PROFILE_*` | see 9 | profile read and edit |
| `ADMIN_001` | 403 | not an admin |

Sources: `server/src/Validation/RequestValidator.cs`, `server/src/Services/CognitoAuthService.cs`, the function files cited above

---

## 16. Admin FAQ and troubleshooting

**Why is this user locked out (`AUTH_015`)?**
Three wrong passwords (or a wrong phone typed three times) within 15 minutes of the first. It also happens through the "Confirm it's you" password prompt, which uses the normal login. The lock lifts by itself 15 minutes after the third failure. You cannot unlock it, and a password reset does not unlock it.

**The user swears the password is right but gets "Invalid phone number or password".**
In order of likelihood: the account is suspended (Cognito disabled answers this way); the account was deleted; they registered a different phone; in prod the password does not meet the 12-character Cognito rule they were never told about (that shows at registration or reset, not login). Check the user detail in the console for `suspended` and `deletionState`.

**The user was suspended but still sees their orders for a while.**
Reads keep working until the current ID token expires, at most 15 minutes. Any write is refused at once with `AUTH_025` and the app signs them out.

**I unsuspended a user and they still cannot sign in.**
Check the action's message: if it said the sign-in service update failed for "enable", the Cognito user is still disabled; run unsuspend again. Otherwise they may be locked from trying while suspended; wait 15 minutes.

**The user never received the SMS code.**
In dev, SMS is turned off on purpose; use `123456`. Elsewhere: the user may have hit the 60 second cooldown, 10 sends per day, or 30 per IP per 5 minutes; SNS may have failed (the server logs "OTP SMS not sent"). The resend answer looks the same in every case, by design.

**The user gets `AUTH_012` even with a brand new code.**
Three wrong codes were entered in the last 5 minutes (counted from the first wrong one). A new code does not reset that. Wait 5 minutes. The same counter is used by forgot-password and reset-password, so failed resets also count.

**Login says "Phone number not verified" (`AUTH_016`).**
Registration ended with `otpRequired` and the code was never entered. The app resends a code and opens the code screen. If they re-register instead, the old unconfirmed sign-up is replaced.

**Registration says "already registered" (`AUTH_005`) but the user says they never finished.**
A verified profile holds the phone. Either they did finish, or someone else verified it. Unconfirmed attempts never block.

**Registration says the Fayda ID is already linked (`FAYDA_004`).**
Another account with a proven phone holds that Fayda ID. If it is the same person's old account, they should sign in to it or reset its password.

**Fayda link refused with `FAYDA_005`, `FAYDA_006` or `FAYDA_007`.**
005: the account already has a different Fayda ID. 006: Fayda's phone for this ID is not the account's phone. 007: Fayda did not share a phone, so ownership cannot be proven. None of these can be overridden by an admin.

**A buyer cannot pay above 10,000 ETB (`ORDER_KYC_REQUIRED`).**
Look at the reason. `buyer_fayda`: the buyer must verify with Fayda. `farmer_fayda`: the farmer must; the buyer cannot fix it. `buyer_phone` / `farmer_phone`: a phone was never verified. The admin "Verify" button sets Fayda-verified and clears the `*_fayda` reasons, but the buyer will still be asked for a Fayda login (`AUTH_041`) on each payment above 10,000 ETB.

**The app keeps asking for the password before paying.**
The password proof lasts 300 seconds. A payment queued offline and sent later, or several payments spread out, will each ask again. MEDIUM and HIGH risk buyers are asked at every amount.

**A shared phone received another user's notification.**
The first user's logout did not reach the server. The next registration on that phone moves the push endpoint to the new user and removes the old row. One that still arrives (held while the phone was offline) may show in the tray, but the app ignores an order or reputation notification meant for another account: it fetches nothing and a tap opens nothing. A chat notification opens only for its recipient too.

**The user is locked out of offline sign-in on their phone.**
That is the phone's own counter (1, 5, 15, 60 minutes, then cache wiped after 5 failures). Connecting to the internet and signing in online always works if the server account is fine.

**A web user is asked to sign in again after two days.**
Web sessions are kept for 48 hours, and web has no offline password sign-in.

**Account deletion says active orders block it.**
The 409 lists them. The user must finish, cancel or settle them. A dispute must be resolved. A buyer with a captured but unapplied payment must wait for its manual refund to be recorded.

**A deletion seems stuck.**
The sweep finishes or aborts it within 24 hours. Search logs for `ACCOUNT_DELETION_STUCK` with the user's log id; it means two sweep runs failed on it.

**An admin cannot get into the console.**
"Access denied. Admin privileges required.": the user is not in the `admin` group of the admin pool. In prod, MFA is required; a lost authenticator must be reset by another operator in Cognito. There is no forgot-password for admins. "Service temporarily unavailable" right away: the console build lacks the admin pool id or client id.

**Can I reset a user's password or sign them out without suspending?**
No. The user resets the password themselves. Suspend and change-role are the only admin actions that sign a user out.
