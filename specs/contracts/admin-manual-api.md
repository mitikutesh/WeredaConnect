# Admin Manual API Contract

## Version
1.0.0

## Parties
- **Admin** (client): the admin console's Manual page
- **Backend** (server): the admin Lambda, which holds the manual text
- **Infrastructure**: the route behind the admin JWT authorizer
- **Docs**: `docs/manual`, the source of the text

---

## Overview

The administrator manual (`docs/manual/admin/`, plus the endpoint tables of `docs/manual/api/`) is shown inside the admin console. The console is a public site, so the manual, which describes fraud rules, thresholds and security limits, is never bundled into its JavaScript. It is compiled into the server and served by one read-only route behind admin sign-in.

- **Source**: `docs/manual/admin/index.md`, `docs/manual/admin/NN-*.md`, `docs/manual/api/endpoints.md`, `docs/manual/api/sync-operations.md`.
- **Compiled copy**: `server/src/Generated/AdminManualContent.g.cs`, written by `npm run build:admin-manual` in `docs/manual`. A server test fails when it differs from the source.
- **Update path**: a manual change reaches the console with the next server deploy.
- No table is read, nothing is written and nothing is audited.

---

## Endpoint

### GET /admin/manual/{slug}

**Authentication**: the admin JWT authorizer. The caller must have the admin role and be in the admin group.

**Path parameter**:

| Parameter | Description |
|-----------|-------------|
| `slug` | `index` for the chapter list, else a slug from that list. Matched exactly (case matters). |

**Slugs**: `contents` (the manual's contents page), one per chapter named as its file without `.md` (for example `04-orders`), then `api-endpoints` and `api-sync-operations`.

**Response `200`, `slug = index`**: every chapter in reading order.

```json
{
  "chapters": [
    { "slug": "contents", "title": "Administrator manual" },
    { "slug": "01-system-overview", "title": "System overview" }
  ]
}
```

**Response `200`, any other known slug**: one chapter as Markdown. `title` is the chapter's first heading.

```json
{
  "slug": "04-orders",
  "title": "Orders, commitments and deadlines",
  "markdown": "# Orders, commitments and deadlines\n\n..."
}
```

Every answer carries `Cache-Control: no-store`.

**Errors**:

| Status | Code | When |
|--------|------|------|
| 401 | (none, API Gateway) | No admin JWT, or one the authorizer rejects |
| 403 | `ADMIN_001` | Not an admin, or not in the admin group |
| 404 | `ADMIN_022` | The slug is neither `index` nor a chapter |

Error body: `{"error": {"code": "ADMIN_022", "message": "Manual chapter not found."}}`.

---

## Client rules (admin console)

1. The page reads `index` for its chapter list and one chapter per view (`/manual`, `/manual/{slug}`; the default is `contents`).
2. Markdown is rendered without raw HTML.
3. A link to another chapter (`./NN-name.md`, with or without an anchor) opens that chapter in the page. A link into the API folder opens `api-endpoints` or `api-sync-operations`. A link to a file the console does not serve is shown as text. Any other link opens in a new tab.
4. The manual is English only. A console in Amharic or Afan Oromo shows a one-line note saying so.

---

## Invariants

1. The manual text is never part of the admin console's bundle.
2. Only a caller in the admin group reads the manual.
3. The compiled copy equals `docs/manual` at build time (the freshness test).
4. The route is read only.

---

## Changelog

| Version | Date | Change |
|---------|------|--------|
| 1.0.0 | 2026-11-30 | First version: `GET /admin/manual/{slug}` (chapter list and one chapter), `ADMIN_022`, the compiled copy and its freshness test, the admin console Manual page |
