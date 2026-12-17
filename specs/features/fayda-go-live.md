# Feature: Fayda on the sandbox, then live

**Status**: Findings of 2026-12-17. FAY-01 is done. D3 is decided; D1, D2 and D4 (section 8) are open.
**Tasks**: EPIC FAY in `TASK.md` (FAY-01 to FAY-14, plus FUP-119)
**Related**: `specs/features/fayda-mock-server.md` (mock, sandbox and live runbook), `specs/contracts/auth-api.md`, `specs/features/verifayda-ekyc-integration-guide.md` (March 2026 guide; this file replaces its hosting and pricing parts)

How sure each finding is: **Tested** (we ran it), **Official** (Fayda's own material), **Press** (news report), **Unconfirmed** (no source found).

---

## 1. Short answers

| Question | Answer |
|---|---|
| Can our AWS servers reach Fayda? | Very likely. The sandbox host answers from Finland with no geo block (Tested). Not tried from AWS itself. The production host is not published |
| May we host on AWS outside Ethiopia? | Not as written. Fayda's production guide says "your service need to be hosted within Ethiopia" (Official, last edited 2025-05-07) |
| Can dev use the sandbox instead of the mock? | Yes. The mode is built and our server code passes against it (Tested). It has never run on the deployed dev stack. Limits in section 3 |
| What does one check cost? | About 10 to 20 birr for eKYC in a reported bank contract (Press). No published price for a company like ours |
| Does the price depend on how much data we ask for? | Reported to depend on the type of service and the volume. Nothing says per field |
| Is yes/no cheaper? | Fayda supports it (Official, Tested). The 0.50 to 1.50 birr figure comes from a developer chat (Unconfirmed) |

## 2. How Fayda works in the app today

1. The app calls `fayda-start`. The server creates the state, nonce and PKCE values and returns Fayda's sign-in URL.
2. The user signs in on Fayda's page with a one-time code and consents.
3. Fayda sends the browser back to the app with a code. The server swaps it for a signed ID token, then reads name and phone from userinfo.
4. We store the name, `faydaId`, the verified flag and two timestamps. `faydaId` is Fayda's opaque `sub`, not the FIN.

| When Fayda is called | Rule | Code |
|---|---|---|
| Registration, all 3 roles | Mandatory since auth-api 2.2.0 (#65) | `server/src/Validation/RequestValidator.cs`, `AUTH_021` |
| Each payment above 10,000 ETB | A Fayda login in the last 5 minutes | `server/src/Helpers/StepUpPolicy.cs`, `AUTH_041` |
| Payment by a HIGH risk buyer | Same, at any amount | `StepUpPolicy.PaymentNeedsFayda` |

No new Fayda call, only the stored flag: the farmer on an order above 10,000 ETB (`KycPolicy`), and payouts above 10,000 ETB. Disputes ask for the password, not Fayda: the app can show a Fayda prompt there, but no server path returns `AUTH_041` for a dispute.

Every call asks for the same data (name and phone), so every call is probably billed as eKYC.

## 3. Dev on the sandbox

### Tested on 2026-12-17, from Finland

| Check | Result |
|---|---|
| Full sign-in, token and userinfo for 6 test identities | All 6 pass |
| Our own `FaydaOidcService` (`FaydaSandboxLiveTests`) | Pass |
| Yes/no request (scope `openid`, empty claims) | Pass. Returns only `sub`, the same value as the full check for that person |
| Same person through test clients 1 and 2 | Same `sub`. Do not assume this holds between the sandbox and our live client |
| Request the app sent until FAY-01 (`openid profile phone`) | Fayda also offers birthdate, address, gender, nationality, email and a photo of about 160 to 180 KB, as optional data |
| Same request with scope `openid` (sent since FAY-01) | Only name and phone, nothing optional |
| OTP only (`mosip:idp:acr:generated-code`) | Accepted; the biometric option disappears |
| Speed | Token 0.6 to 2.0 s, userinfo 0.2 to 0.7 s. One discovery call took 5.8 s |

Test identities (published at [partner.fayda.et/docs](https://partner.fayda.et/docs) and in the integration guide), OTP `111111`:
`3126894653473958`, `6230247319356120`, `3078213602903794`, `6250724964867341`, `8514258298164720`, `5362816947854680`.

### What stops us simply replacing the mock

| Limit | Effect | Ticket |
|---|---|---|
| All 6 shared clients return to `localhost` only (five on port 3000, one on 3001) | The tester's computer must run `tools/fayda-sandbox-relay`; a phone needs a USB cable and `adb reverse` | FAY-04 |
| 6 identities, one account each (`FAYDA_004`) | At most 6 accounts can register on dev | FAY-03 |
| Dev accounts hold mock identities | A sandbox login on them answers `FAYDA_005`, so no payment above 10,000 ETB | FAY-02 |
| Fayda's host is sometimes slow | Automated runs and simulations would become flaky | FAY-03 |

**Recommendation:** sandbox as the default on dev for people, mock kept beside it for automated runs and bulk accounts. CI tests start their own local mock and are not affected.

## 4. Hosting

- **Fayda** (Official): the production guide, step 1, requires hosting in Ethiopia, an Ethiopian trade licence and a TIN. The newer FaydaPartners tutorial (11 slides) does not repeat the hosting line. It asks for registration, business licence, **INSA security clearance** and an OV SSL certificate, which it says INSA can issue within one working day.
- **Data protection law**: Proclamation 1321/2024 art. 22 requires personal data collected locally to be stored on a server in Ethiopia. This covers all user data, not only Fayda data. Needs legal advice.
- **AWS** has no region in Ethiopia. Dev is in Stockholm, staging and prod are planned in Bahrain.

Possible design, to confirm with FaydaVerse before building: a small gateway hosted in Ethiopia holds the Fayda key and the identity data, and sends AWS only "verified", a timestamp and an opaque ID.

## 5. Price

| Item | Reported | Source |
|---|---|---|
| eKYC data retrieval | 10 birr at 1 million or more customers, 20 birr at 100,000 or fewer | Press: Addis Fortune, on a contract sent to banks |
| Biometric check | 20 birr above 1 million a month, 40 birr below 100,000 | Same |
| Failed attempts | Billed | Same |
| Passing the cost to customers | Not allowed for banks | Same |
| "Five to 10 cents" per check, since August 2026 | Currency not stated. If US cents, about 8 to 16 birr at 156 birr per dollar | Press: Capital Ethiopia, quoting a FaydaVerse director |
| Yes/no at 0.50 to 1.50 birr | No source found | Unconfirmed |

Example at the 20 birr tier. The yes/no column only holds if the chat figure is right.

| | eKYC | Yes/no |
|---|---|---|
| 10,000 registrations | 200,000 birr | not possible, we need the name and phone once |
| 1,000 payments above 10,000 ETB in a month | 20,000 birr | 500 to 1,500 birr |

## 6. Gaps to close before live

| Gap | Detail | Ticket |
|---|---|---|
| We asked for too much | Scope `profile` brought photo, birthdate and address. The mock hid this because it returns only the requested claims | FAY-01, done |
| Biometric login was offered | Reported at twice the eKYC price. One-time code only now | FAY-01, done |
| Every payment is a full eKYC | We already hold `sub`, so a yes/no answer is enough | FAY-07 |
| Encrypted replies are refused | The tutorial says identity data is encrypted (JWE). `FaydaOidcService.FetchUserinfoAsync` rejects it | FAY-11 |
| Return address | Fayda's checklist: "Register only HTTPS redirect URIs that you control". We use `weredaconnect://`. The web app cannot use live Fayda at all | FAY-12 |
| Timeouts | Fayda advises 10 s to connect and 30 s to read. Our Lambda stops at 10 s, and a code works once, so a timeout means a new, possibly billed, login | FAY-13 |
| Legal name is shown to others | With no display name, the Fayda name goes on listings, orders, deliveries and chat (`SyncFunction.cs`, 4 places). Digital ID Proclamation 1284/2023 restricts passing this data on without consent | FAY-09 |
| Privacy text | The website says Fayda is used "for higher-value payments". It is required at registration | FAY-14 |
| The 10,000 ETB rule | Our docs call it an NBE mandate. We found no NBE source for it | FAY-10 |

## 7. Moving Fayda out of registration: what to know first

For: no cost for people who never trade; about 52 million people had Fayda in October 2026 (Press), so many farmers cannot register today; Proclamation 1284/2023 art. 14 appears to require the sector regulator's approval to make Fayda mandatory.

Against: easier to open duplicate accounts; every registration then needs an SMS code.

Two traps in the current code:

1. **Different phone number.** At registration, a Fayda phone that differs from the account phone is fine, because an SMS code proves the account phone. Linking later refuses it (`FAYDA_006`). Those users could never verify.
2. **The farmer blocks the buyer.** An order above 10,000 ETB needs a verified farmer (`farmer_fayda`). The farmer must be asked when listing or accepting, not when the buyer is already paying.

History: the March 2026 guide chose verification after registration. #65 (2026-09-28) made it mandatory at registration.

## 8. Decisions

| ID | Decision | Recommended |
|---|---|---|
| D1 | Fayda at registration, or when first needed? | When first needed |
| D2 | Yes/no instead of full eKYC for repeat checks? | Yes |
| D3 | Dev default: sandbox with the mock beside it, sandbox only, or mock? | **Decided 2026-12-17: sandbox with the mock beside it** |
| D4 | Hosting: gateway in Ethiopia, everything in Ethiopia, or stay on AWS? | Decide after FaydaVerse answers (FAY-05) |

## 9. Questions for FaydaVerse

Portal chat at [partner.fayda.et](https://partner.fayda.et), or api_support@id.et.

1. Must the whole service be hosted in Ethiopia, or is a gateway in Ethiopia that keeps the identity data enough?
2. What does a non-bank company pay for eKYC, yes/no and OTP? Are failed, cancelled or expired attempts billed? Is there a startup price?
3. Is INSA clearance required for a startup, and which systems must it cover?
4. Is there an IP allow-list in production? What is the production host?
5. Are app return addresses (`weredaconnect://`) accepted, or HTTPS only?
6. Is encryption of the reply required for every client?
7. Can we get our own sandbox client with our own return address?
8. How long may we keep the name, phone and `sub`?

## 10. Sources

- FaydaPartners tutorial, "Fayda Integration Request Tutorial" (PDF, 11 slides, received 2026-12-17)
- [VeriFayda 2.0 relying party documentation](https://nidp.atlassian.net/wiki/spaces/~712020e898f1e6ab3543aabe17e0865c3305f5/pages/845905921/VeriFayda+2.0+eSignet+Relying+Party+Integration+Documentation) (version 23, October 2026)
- [Fayda production onboarding guide](https://nidp.atlassian.net/wiki/spaces/~712020e898f1e6ab3543aabe17e0865c3305f5/pages/1036025857/Fayda+Production+Partners+Integration+Onboarding+Guide) (version 2, 2025-05-07)
- [Fayda partner portal docs](https://partner.fayda.et/docs) (read 2026-12-17)
- [Addis Fortune on the bank contract](https://addisfortune.news/banks-baulk-at-a-bill-from-public-id-that-turns-commercial) (date not shown)
- [Capital Ethiopia, 18 October 2026](https://capitalethiopia.com/2026/10/18/faydaverse-begins-charging-banks-for-digital-id-verification/)
- [Proclamation 1321/2024, English text](https://www.metaappz.com/References/ethiopian_laws/federal/pr_1321_2024/en/txt)
- [Digital ID Proclamation 1284/2023, English text](http://citizenshiprightsafrica.org/wp-content/uploads/Ethiopia_Digital-ID-Proclamation-EN_2023.pdf) (pre-gazette copy; article numbers may differ by one)
