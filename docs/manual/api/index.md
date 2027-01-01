# API reference

The WeredaConnect API is an AWS HTTP API in front of .NET Native AOT Lambda functions. Because AOT rules out reflection, the OpenAPI file is written by hand from the handlers in `server/src/Functions` and the routes in `infra/lib/stacks/api-stack.ts`.

| Page | What it holds |
|---|---|
| [Endpoint reference](./endpoints.md) | One table per area: method, path, sign-in, who may call it, what it does, and the handler file. Generated from the OpenAPI file. |
| [Sync operations](./sync-operations.md) | Every operation accepted inside `POST /sync`. Most writes in the app (listings, orders, check-ins, ratings) travel this way so the phone can queue them offline. |
| Swagger UI (`/swagger/index.html` on this site) | The full OpenAPI file, browsable. Request and response shapes, examples and error codes. |
| `openapi.yaml` | The merged OpenAPI 3.0.3 file. Opens in Postman, Redoc or any OpenAPI tool. |

## Lite release

This reference describes the full app. On a Lite deployment (`PAYMENTS_ENABLED=false`, the dev environment since 27 December 2026) the Fayda, escrow and Telebirr routes listed here answer `404`, and one route exists that is not listed: `POST /contact/reveal`. See [Lite API differences](../lite/03-api-differences.md).

## Signing in to the API

| Caller | Token | Header |
|---|---|---|
| Farmer, trucker, buyer | Cognito ID token of the app user pool (from `POST /auth/login`) | `Authorization: Bearer <token>` |
| Administrator | Cognito token of the separate admin user pool | `Authorization: Bearer <token>` |
| Telebirr | No token. The webhook checks the RSA signature of the call. | |

The role claim is only on the ID token, so the app sends the ID token, not the access token.

## Errors

Every error from a Lambda has the same shape: `{"error": {"code": "...", "message": "...", "field": "...", "retryAfterSeconds": 0}}`. `field` and `retryAfterSeconds` are left out when empty. A `401` with no such body comes from API Gateway itself (missing or expired token).

## Keeping this reference correct

1. Edit the fragment for the area in `docs/manual/api/parts/`.
2. In `docs/manual`, run `npm run build:api`. It merges the fragments into `openapi.yaml`, refuses duplicate paths, schema names and operation ids, checks every `$ref`, and rewrites `endpoints.md`.
3. Run `npm run lint:api` for an OpenAPI lint.

Sources: `docs/manual/api/build-openapi.mjs`, `infra/lib/stacks/api-stack.ts`, `server/src/Helpers` (`LambdaResponse.Error`).
