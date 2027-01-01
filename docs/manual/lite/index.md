# Lite manual

WeredaConnect Lite is a reduced release, built from the `release/lite` branch and live on the dev environment since 27 December 2026. It has no Fayda check, no escrow and no payments. Farmers list crops, truckers list trips, and buyers see all of both. A buyer calls, chats or sends a request. The deal and the money happen between the people, outside the app.

The [user manual](../user/index.md), the [administrator manual](../admin/index.md) and the [API reference](../api/index.md) describe the full app. They are left as they are while Lite runs, because the full app comes back later. One exception: the admin routes and pages the 2027-01-01 audit changed (listing takedown, the users list, the money routes' `404`, `verify`) carry a Lite note in the administrator manual and the API reference. This folder says what is true in a Lite build.

| Guide | Reader | What it covers |
|---|---|---|
| [01 Lite user guide](./01-user-guide.md) | Farmers, truckers, buyers | Creating an account, listing crops and trips, browsing, wanted crops, calling and chatting, requests and how they end, rating, blocking, reporting, deleting an account, and what the platform does not do. |
| [02 Lite admin guide](./02-admin-guide.md) | Platform administrators | Which console pages a Lite build has, users, listing and user reports, fraud review and account holds, the audit log, and what is hidden. |
| [03 Lite API differences](./03-api-differences.md) | Developers | The one new route, the new sync entity, the routes that are gone, and the new error codes. |

## Where these guides are shown

Nowhere in the product yet. The Lite app hides Profile > Help and the Lite admin console hides the Manual page, because both would show the full-app manual. These guides are read in the repository or on the local manual site until a later change puts them into the app and the console.

The guides are in English only.

## The rule for this folder

The contract `specs/contracts/lite-mode.md` and the code are the source of truth. Every statement here was checked against them. When a guide and the code disagree, the code wins and the guide needs fixing.

Plain English, short sentences, no em dashes or en dashes, as in the rest of the manual.
