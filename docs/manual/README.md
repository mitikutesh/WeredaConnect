# WeredaConnect manual

Source of the administrator manual, the user manual and the API reference. Everything is Markdown, written from the code. Each administrator section ends with the source files it came from.

| Folder | Reader | Shown where |
|---|---|---|
| `admin/` | Platform administrators and operators | Admin console, Manual page (served by the admin API behind admin sign-in, never bundled into the public console JavaScript) |
| `user/` | Farmers, truckers, buyers | Mobile app, Profile > Help (bundled in the app, works offline) |
| `api/` | Developers, integrators, administrators | `openapi.yaml` (Swagger UI on the local site); endpoint tables also appear in the admin console |
| `lite/` | Users, administrators and developers of the Lite release (`release/lite`, WC-281) | Repository and local site only. The Lite app hides Help and the Lite console hides Manual, so neither shows these guides yet |

## Lite release

`admin/`, `user/` and `api/` describe the full app and are left as they are while the Lite release runs (`specs/contracts/lite-mode.md`, "Overrides"). One exception: the admin routes and pages the 2027-01-01 audit changed (listing takedown, the users list, the money routes' `404`, `verify`) carry a Lite note in `admin/`, `api/parts/admin.yaml` and `api/openapi.yaml`; after editing those, run the build commands below. What is true in a Lite build is in [`lite/`](./lite/index.md): the [user guide](./lite/01-user-guide.md), the [admin guide](./lite/02-admin-guide.md) and the [API differences](./lite/03-api-differences.md). A change to Lite behaviour updates the matching Lite guide in the same pull request. The Lite guides are not copied into the app or compiled into the admin API, so no build command is needed after editing them.

## Commands

Run in `docs/manual` after `npm install`.

| Command | What it does |
|---|---|
| `npm run build:api` | Merges `api/parts/*.yaml` into `api/openapi.yaml`, checks for duplicate paths, schema names and operation ids and for broken `$ref`s, and regenerates `api/endpoints.md`. |
| `npm run lint:api` | Lints `api/openapi.yaml` with Redocly. |
| `npm run docs:dev` | Local HTML site with search and Swagger UI at http://localhost:5173. |
| `npm run docs:build` | Static HTML site in `.vitepress/dist`. |
| `npm run build:admin-manual` | Regenerates the copy of the administrator manual compiled into the admin API (`server/src/Generated/AdminManualContent.g.cs`). |
| `npm run build:user-manual` | Copies the user chapters into the mobile app (`mobile/assets/help/en/`). |

The full HTML site contains the administrator manual, which describes fraud rules, risk thresholds and security limits. Do not publish it on a public host.

## Keeping it correct

1. A code change that alters behaviour updates the matching chapter in the same pull request.
2. After editing `admin/` or the API tables, run `npm run build:admin-manual`. A server test fails if the compiled copy is out of date.
3. After editing `user/`, run `npm run build:user-manual`. A mobile test fails if the app copy differs from `user/`.
4. After editing `api/parts/`, run `npm run build:api` and `npm run lint:api`.

## Writing rules

- The code is the source of truth. Do not write a rule, number or status you have not found in the code.
- The user manual describes only what is switched on in production. Features behind a flag that is off in production go to `user/coming-later.md` (not shown in the app) until the flag is turned on.
- Plain English, short sentences. No em dashes or en dashes.
- Anything with angle brackets or double curly braces goes inside backticks, or the site build fails.
- User chapters use simple Markdown only (headings, lists, bold, small tables, links to other user chapters), because the app renders them with its own small renderer.
