# Live Trip API Contract

## Version
1.1.3

## Parties
- **Mobile / Web** (client): the trucker's phone writes check-ins through `POST /sync`; the buyer's, farmer's and trucker's apps read the track; the admin app reads the trail.
- **Backend** (server): validates and stores check-ins, serves the track and the trail, runs the side effects.
- **Infra**: the `{prefix}-trip-locations` table and the API routes.

Design: `specs/features/live-trip.md`. Related: `sync-protocol.md` (the entity type), `delivery-verification-api.md` (statuses, `gpsPickup`), `notifications-api.md` (`truck_nearby`), `order-lifecycle.md` (contact per party, `dropoffNote`).

---

## 1. Check-ins: `location_ping` via `POST /sync`

A create-only entity. One operation per check-in or sharing event.

```json
{
  "operationId": "uuid-v4",
  "idempotencyKey": "trucker-789:location_ping:trip-101#1793090520000:create:1793090520000",
  "entityType": "location_ping",
  "entityId": "trip-101#1793090520000",
  "action": "create",
  "clientVersion": 1,
  "data": {
    "tripId": "trip-101",
    "kind": "fix",
    "source": "hourly",
    "capturedAt": "2026-10-27T08:42:00.000Z",
    "latitude": 8.7523,
    "longitude": 38.9785,
    "accuracyM": 35,
    "mocked": false
  },
  "timestamp": "2026-10-27T08:42:00.000Z"
}
```

| Field | Type | Required | Rule |
|---|---|---|---|
| `tripId` | string | yes | the trip the truck is driving; `entityId` is `{tripId}#{capturedAt in epoch ms}` |
| `kind` | enum | yes | `fix`, `paused`, `resumed`, `declined` |
| `source` | enum | `fix` only | `hourly`, `scan`, `near_stop`, `manual`, `arrived`, `start` |
| `capturedAt` | ISO 8601 UTC | yes | when the phone took the fix or the driver acted; at most 2 minutes in the future, at most 7 days old |
| `latitude`, `longitude` | number | `fix` only | latitude 3 to 15, longitude 32.5 to 48.5 |
| `accuracyM` | number | `fix` only | 0 to 5,000 |
| `mocked` | boolean | no | the platform flagged a mock location |
| `pausedUntil` | ISO 8601 UTC | `paused` only | after `capturedAt`, at most 18 hours later (an overnight pause from mid afternoon fits) |

Accepted when the caller is the trip's trucker and the trip has a delivery that is `pickedUp` or `inTransit`, or that left those statuses after `capturedAt`: a `delivered` or `disputed` delivery left at its `confirmedAt`, a `cancelled` delivery that was picked up (it has a `pickedUpAt`) at its `cancelledAt`. A delivery cancelled before pickup counts for nothing. The deliveries are read from the deliveries' `TripIdIndex`. At most 20 `fix` operations per trip per clock hour (UTC) of `capturedAt`; events do not count.

**Results** (the `sync-protocol.md` statuses): `success` (stored, or an idempotent repeat of the same `entityId` and `kind`; a repeated idempotency key answers `duplicate`, as for every entity), or `error` with a `message` that starts with one of the codes below (`CODE: text`). All of them are permanent (the client drops the operation and does not retry) except `LOCATION_NOT_ACTIVE`, which answers `deferred` with a `message` starting `LOCATION_NOT_ACTIVE:`: the trip's first pickup may still be waiting in a queue (for example a pickup held back until its QR handoff secret syncs), so the client re-queues the ping without spending a retry. The window is checked before the trip and its deliveries are read, so once the ping is older than 7 days it answers `LOCATION_STALE` like any other, whatever the deliveries say.

| Code | When |
|---|---|
| `LOCATION_VALIDATION` | a missing or out-of-range field, an unknown `kind` or `source`, an `entityId` that does not match `tripId` and `capturedAt` |
| `LOCATION_NOT_TRUCKER` | the caller is not the trip's trucker (or the trip does not exist) |
| `LOCATION_NOT_ACTIVE` | status `deferred`, not `error`. No delivery is `pickedUp` or `inTransit` or left those statuses after `capturedAt`, and either a delivery on the trip is still `pending` (another leg may still be picked up, so sharing is not ended) or no delivery has been picked up (none, or only ones cancelled before pickup). Also sent instead of `LOCATION_SHARING_ENDED` when an earlier delivery operation of the same sync batch succeeded, because the deliveries' `TripIdIndex` may not show that write yet; the next sync decides |
| `LOCATION_SHARING_ENDED` | every delivery on the trip that was picked up left `pickedUp` and `inTransit` before `capturedAt`, none is still `pending`, and no earlier delivery operation of the same sync batch succeeded; the client stops sharing |
| `LOCATION_RATE_LIMITED` | more than 20 fixes for the trip in that clock hour |
| `LOCATION_STALE` | `capturedAt` is older than 7 days or more than 2 minutes in the future |

`update` and `delete` are refused with `LOCATION_VALIDATION`.

### Storage

`{prefix}-trip-locations`: PK `tripId` (S), SK `{capturedAt}#{kind}` (S). Attributes: `truckerId`, `latitude`, `longitude` (rounded to 4 decimals), `accuracyM`, `source`, `mocked`, `pausedUntil`, `receivedAt`, `expiresAt` (epoch seconds, `capturedAt` + 60 days, the table's TTL attribute). No GSI.

---

## 2. Track: `GET /deliveries/{deliveryId}/track`

**Auth**: Cognito ID token. Only the delivery's `buyerId`, `farmerId` or `truckerId`. Anyone else, an unknown delivery and a soft-deleted one: `404` with the standard error body `{"error":{"code":"DELIVERY_NOT_FOUND","message":"Delivery not found."}}`. The route is `GET /deliveries/{id}/track` on the mobile JWT authorizer, served by the deliveries Lambda.

**Response** `200`:

```json
{
  "deliveryId": "del-101",
  "sharing": "live",
  "pausedUntil": null,
  "asOf": "2026-10-27T09:10:00.000Z",
  "lastFix": { "latitude": 8.752, "longitude": 38.979, "capturedAt": "2026-10-27T08:42:00.000Z", "receivedAt": "2026-10-27T08:42:03.000Z", "accuracyM": 35 },
  "trail": [
    { "latitude": 8.150, "longitude": 38.820, "capturedAt": "2026-10-27T05:05:00.000Z", "receivedAt": "2026-10-27T05:05:02.000Z", "source": "scan" }
  ],
  "pauses": [ { "from": "2026-10-27T07:55:00.000Z", "until": "2026-10-27T08:25:00.000Z" } ],
  "pickup": { "latitude": 8.150, "longitude": 38.820, "at": "2026-10-27T05:05:00.000Z" },
  "dropoff": { "latitude": 9.03, "longitude": 38.74, "note": "Merkato, near Anwar Mosque" },
  "otherStops": [ { "kind": "dropoff", "latitude": 8.80, "longitude": 38.90, "done": false } ],
  "eta": { "from": "2026-10-27T10:20:00.000Z", "to": "2026-10-27T11:00:00.000Z" },
  "remainingKm": 52.7,
  "summary": null
}
```

| Field | Rule |
|---|---|
| `sharing` | `not_started` (before the delivery's `pickedUpAt`, or `pickedUp` without one), `live` (fixes flowing), `paused` (latest event is `paused` and `pausedUntil` is in the future), `declined` (latest event is `declined`), `ended` (the delivery is `delivered`, `cancelled` or `disputed`). "Latest event" is the trip's latest `paused`, `resumed` or `declined`, also from before this delivery's pickup (the driver answers the consent once per trip); fixes do not change it (scans still send fixes while paused or declined) |
| `pausedUntil` | the running pause's end, only when `paused` |
| `lastFix`, `trail` | only fixes from the delivery's `pickedUpAt` to `confirmedAt` (or now plus 2 minutes, the phone clock skew the ingest accepts), both ends included, in capture order; `trail` holds every fix of the window, `lastFix` is the latest; coordinates at 3 decimals; `null` and `[]` when `not_started` or `ended` |
| `pauses` | each `paused` event runs to its `pausedUntil` or to the next event, whichever comes first; only pauses that reach past pickup, cut to start no earlier than `pickedUpAt`; `[]` when `not_started` or `ended` |
| `receivedAt` | lets the client tag "sent late" (received more than 15 minutes after capture) |
| `pickup` | the delivery's `gpsPickup` (else the listing location) at 3 decimals, and `pickedUpAt` |
| `dropoff` | the order's own drop-off point (`deliveryLatitude`, `deliveryLongitude`, `order-lifecycle.md` 2.9.0, LT-14) when the caller may read it (the buyer, the farmer, the order's trucker while the money is held and the trucker is still on the order (not asked yet, asked or committed)), else the trip's `destinationLatitude` and `destinationLongitude`, at 3 decimals. `note` is the order's `dropoffNote` (`order-lifecycle.md` 2.5.0, LT-12) when the caller may read it (the buyer, the farmer, the trucker once committed to a held order), else `null`, in every phase (it is the buyer's own words, not a position). The deliveries Lambda reads the delivery's order once for both (a Query on the orders table); an order that cannot be read gives no note and the trip's point, and never fails the track. Without either point `latitude` and `longitude` are `null`, and so are `eta` and `remainingKm`: an order placed by an older client has no point of its own, and a trip created before `trip-listing-api.md` 2.1.0 none either, so clients must expect a `null` point |
| `otherStops` | the other orders on the trip, never named, at their planned points only (never their `gpsPickup` or `gpsDropoff`, which tell where the truck stood): the pickup at its listing location, the drop-off at its own order's drop-off point (LT-14; that order read once per track, whoever the viewer is: the stop is unnamed and at 2 decimals), else the trip's destination point, also when that order cannot be read; never another order's `dropoffNote`, at 2 decimals, with whether each is done (pickup: picked up; drop-off: `delivered` or `disputed`); exactly `kind`, `latitude`, `longitude`, `done`. A stop done before this delivery's `pickedUpAt` (or done at an unknown time) is outside the viewer's window and left out; a cancelled delivery has no stops; a stop without coordinates is left out; `[]` when `not_started` or `ended` |
| `eta`, `remainingKm` | §6.2 of the design; `null` when `not_started`, `declined` with no fix, `ended`, or without a drop-off point. As built: leg speeds are great circle distance over time; while `paused` the travel time counts from `pausedUntil` (the truck stands still until then); after rounding to 5 minutes `from` is moved up to the first 5 minute mark at or after now, and `to` is kept at least 10 minutes after `from`; `remainingKm` (the great circle × 1.3) at 1 decimal |
| `summary` | only when `ended`: `{ "distanceKm", "durationMin", "fixes" }` over the window from `pickedUpAt` to `confirmedAt` (`cancelledAt` for `cancelled`): the sum of the great circle legs between its fixes at 1 decimal, whole minutes, the fix count; all `0` for a delivery never picked up. When `ended` no field carries coordinates: `pickup` keeps only `at`, `dropoff` has `null` coordinates (its `note` stays) |

**Errors**: `401` without a valid token; `404` as above; `500` with code `TRACK_UNAVAILABLE` in the same body on a read failure (the client keeps its last snapshot).

Clients poll at most every 5 minutes while a track screen is visible and keep the last response per delivery for offline display.

---

## 3. Trail for admins: `GET /admin/deliveries/{deliveryId}/trail`

**Auth**: admin pool ID token, member of the `admin` group (`cognito:groups`). Anyone else, an admin role claim without the group included, gets the admin refusal `403` `{"error":{"code":"ADMIN_001","message":"Admin access required."}}`. An unknown or soft-deleted delivery: `404` with code `ADMIN_018` ("Delivery not found."). The route is `GET /admin/deliveries/{id}/trail` on the admin JWT authorizer, served by the admin Lambda, which reads the delivery by its key and the trip's rows (`Query` on trip-locations) and writes nothing. Used by the Trip trail tab of the admin dispute page (LT-13).

**Response** `200` (two of the points and one of the legs shown):

```json
{
  "deliveryId": "del-101",
  "tripId": "trip-101",
  "status": "disputed",
  "open": false,
  "from": "2026-10-27T05:05:00.000Z",
  "until": "2026-10-27T09:00:00.000Z",
  "asOf": "2026-10-27T09:10:00.000Z",
  "pickup": { "latitude": 8.1504, "longitude": 38.8196, "at": "2026-10-27T05:05:00.000Z" },
  "dropoff": { "latitude": 9.0301, "longitude": 38.7402, "at": "2026-10-27T09:00:00.000Z" },
  "points": [
    { "capturedAt": "2026-10-27T06:00:00.000Z", "receivedAt": "2026-10-27T06:00:03.000Z", "kind": "fix", "source": "hourly", "latitude": 8.1, "longitude": 38.74, "accuracyM": 35, "mocked": false, "pausedUntil": null, "coarse": false, "late": false },
    { "capturedAt": "2026-10-27T06:40:00.000Z", "receivedAt": "2026-10-27T06:40:02.000Z", "kind": "paused", "source": null, "latitude": null, "longitude": null, "accuracyM": null, "mocked": null, "pausedUntil": "2026-10-27T07:10:00.000Z", "coarse": false, "late": false }
  ],
  "legs": [
    { "fromCapturedAt": "2026-10-27T06:00:00.000Z", "toCapturedAt": "2026-10-27T07:00:00.000Z", "distanceKm": 27.8, "minutes": 60.0, "kmh": 27.8, "jump": false }
  ],
  "pauses": [ { "from": "2026-10-27T06:40:00.000Z", "until": "2026-10-27T07:10:00.000Z" } ],
  "gaps": [ { "from": "2026-10-27T07:20:00.000Z", "until": "2026-10-27T09:00:00.000Z", "minutes": 100 } ],
  "awayStops": [],
  "summary": { "sharedWholeWay": false, "declined": false, "fixes": 4, "coarseFixes": 1, "mockedFixes": 0, "lateFixes": 1, "jumps": 1, "gaps": 1, "awayStops": 0, "distanceKm": 139.0, "durationMin": 235, "maxKmh": 333.6 }
}
```

| Field | Rule |
|---|---|
| window | from the delivery's `pickedUpAt` to the time it left the road (`confirmedAt` for `delivered` and `disputed`, `cancelledAt` for a `cancelled` delivery that was picked up, as section 1 and the track's `summary`), both ends included; while `pickedUp` or `inTransit` to now plus 2 minutes (the phone clock skew the ingest accepts). Before pickup there is no window: `from` is `null` and every list is empty. A pickup scan fix the phone took before the server stamped `pickedUpAt` falls outside the window, as on the track; `pickup` still gives the scan point |
| `tripId` | the trip of the check-ins; `null` for a self-pickup (no truck: its stored `tripId` is the delivery's own id), whose trail is always empty |
| `open`, `from`, `until` | `open` while `pickedUp` or `inTransit`; `until` is `null` while open |
| `pickup`, `dropoff` | the QR scan points `gpsPickup` and `gpsDropoff` at 4 decimals with `pickedUpAt` and `confirmedAt`; `null` coordinates (and time) when missing |
| `points` | every row of the trip in the window, fixes and events (`paused`, `resumed`, `declined`), in capture order; coordinates at 4 decimals; `source`, the coordinates, `accuracyM` and `mocked` only on a fix, `pausedUntil` only on `paused` (`null` otherwise); `coarse`: a fix with `accuracyM` over 1,000 (section 5, invariant 6), drawn but no end of a leg; `late`: received more than 15 minutes after capture |
| `legs` | one per pair of consecutive fixes with `accuracyM` at most 1,000 (a coarse fix is skipped, so the leg runs from the precise fix before it to the one after, as `GPS_JUMP` pairs them): great circle `distanceKm` at 2 decimals, `minutes` at 1, `kmh` at 1 (`null` when both fixes carry the same time); `jump` is the `GPS_JUMP` rule itself (more than 1 km apart at more than 130 km/h) |
| `pauses` | the track's pauses (section 2): each `paused` event runs to its `pausedUntil` or the next event; those reaching past pickup, cut to start at it |
| `gaps` | stretches longer than 90 minutes (the hourly cadence plus half an hour) without a fix, the paused time inside them left out: from pickup to the first fix, between fixes (coarse ones count: the phone was sharing), and from the last fix to the end (now while open); `minutes` whole. None for a self-pickup |
| `awayStops` | the design's "stops off the stop list": each pause placed more than 5 km from every QR scan point of the trip (every `scan` fix of the trip, any order, any time, and this delivery's `gpsPickup` and `gpsDropoff`) and from every planned stop of the trip (each non-cancelled order's listing location and its own drop-off point, else the trip's destination point, as the track's `otherStops`; LT-14): `from`, `until` (the pause), `latitude`, `longitude` (the last precise fix at or before the pause, 4 decimals), `nearestScanKm` and `nearestPlannedStopKm` (great circle, 1 decimal; `null` when there is no scan point, or the stop list could not be read). The stop list is read from the trips, deliveries (`TripIdIndex`), crops and orders tables; when they are unavailable the scans alone judge. Empty without any point to judge by, for a pause with no precise fix before it, and for a self-pickup |
| `summary` | `sharedWholeWay`: at least one fix, no gap and no decline; `declined`: the trip's latest event before pickup is `declined`, or a `declined` event falls in the window; the counts of fixes, coarse, mocked and late fixes, jump legs, gaps and away stops; `distanceKm` the sum of the legs at 1 decimal; `durationMin` the window in whole minutes (to now while open); `maxKmh` the fastest leg with a speed, `null` without one |

**Errors**: `403 ADMIN_001` as above (API Gateway answers `401` without a valid admin token); `404 ADMIN_018`; `503 ADMIN_004` when the deliveries or trip-locations table is not configured; `500 ADMIN_500` on a read failure.

The admin app's dispute page (`/disputes/{escrowId}`, linked from the Disputes list) shows it in a Trip trail tab: an SVG map drawn with a plain equirectangular projection (no tiles), the check-ins with the leg since the last one and their flags, the pauses and gaps, what the trail says, and the reminder that the trail shows where the truck was, not what it carried. Times in the admin's date and time style; en, am and om.

---

## 4. Push: `truck_nearby`

Sent once per delivery to its buyer, when an accepted fix is within 5 km of the drop-off point while the delivery is `pickedUp` or `inTransit`. The server stamps `nearbyNotifiedAt` on the delivery first (conditional write), so a retry never sends twice.

| Param | Value |
|---|---|
| `truckerName` | the trucker's display name |
| `distanceKm` | rounded to one decimal |
| `minutes` | the lower end of the arrival window, in minutes from now, rounded to 5; left out when it rounds to 0 or is unknown |

Push and inbox text in en, am and om; no clock times in the text. `data.type` `order`, `data.event` `truck_nearby`, `tag` `order-<orderId>`.

---

## 5. Invariants

1. Live location is never written to trip rows, crop rows, match results, messages or any browse response.
2. A party never receives coordinates from before their delivery's pickup or after its delivery.
3. Other orders on the same trip are never identified in a track response.
4. Check-ins never move money. Only the existing QR handoffs, admin verdicts and timers do.
5. Side effects never fail an ingest; each is idempotent (conditional writes).
6. Only a `fix` with `accuracyM` at most 1,000 has effects by its position (the move to `inTransit`, `truck_nearby`, `GPS_JUMP`, whose neighbours are the trip's fixes within that bound too, and the trucker's `GPS_ANOMALY` evidence of invariant 7); a coarser fix is stored and drawn but moves, stamps and flags nothing. `GPS_MOCKED` does not depend on accuracy.
7. The trucker's check-ins are the only live-trip evidence of the trucker's own `GPS_ANOMALY` row (FUP-203, `fraud-detection-architecture.md` Rule 4). FUP-245: with `dropoffClassification` on as well, the trucker's drop-off check-in (`delivery-verification-api.md` P.4) on the order is read first and, when there is one (or only an out-of-range attempt), decides instead; the window below is then not read. Only with `reputationPenalties` on, at a delivery's confirmation the sync Lambda reads the delivery's window (its `pickedUpAt` to the confirmation plus 2 minutes, one strongly consistent Query of the trip's partition). That read is server side: no response carries it, and the row's description holds distances and minutes, never coordinates. `scan`, `start` and `mocked: true` fixes are never that evidence. Since 1.1.3 (FUP-289, `delivery-verification-api.md` 2.22.0) a drop-off check-in sent `mocked: true` is stored unmeasured, so it decides as one with no point to measure against: it clears nothing and writes no row (it writes `GPS_MOCKED` on the trucker instead).

---

## Changelog

| Version | Date | Change |
|---|---|---|
| 1.1.3 | 2026-11-30 | Section 5, invariant 7 (FUP-289, docs only here): a drop-off check-in sent `mocked: true` (`handoff_check_in`, `delivery-verification-api.md` 2.22.0) is stored unmeasured, so for the trucker's `GPS_ANOMALY` row it decides as a check-in with no point: no row, nothing cleared. The `location_ping` rules are unchanged. |
| 1.1.2 | 2026-11-13 | Section 5, invariant 7 (FUP-245): with `dropoffClassification` on, the trucker's drop-off check-in of ESC-36 is read first for the trucker's `GPS_ANOMALY` row and, when the order holds one (or only an out-of-range attempt), the delivery's window of check-ins is not read. No wire change. |
| 1.1.1 | 2026-11-12 | Section 5, invariant 7 (FUP-203): the trucker's check-ins of a delivery's window are read server side at its confirmation, only with `reputationPenalties` on, as the only evidence of the trucker's own `GPS_ANOMALY` row; invariant 6 lists that effect. No wire change. |
| 1.1.0 | 2026-11-07 | The order's own drop-off point (LT-14, `order-lifecycle.md` 2.9.0): section 2 `dropoff` is the order's `deliveryLatitude` and `deliveryLongitude` for a caller who may read them (the buyer, the farmer, the order's trucker while the money is held and the trucker is still on the order; not one who declined, expired, dropped out or failed on capacity), else the trip's destination point; one order read serves the note and the point, and a failed read falls back to the trip's point. `otherStops` drop-offs are each at their own order's point, else the trip's. The arrival window, `truck_nearby` (section 4) and the admin trail's `awayStops` (section 3, an unreadable order gives that stop the trip's point) use the same points; `truck_nearby` skips a delivery whose order cannot be read for that check-in rather than judge it by the trip's point. No new field. |
| 1.0.8 | 2026-11-06 | Section 2 wording: trip create sends `destinationLatitude` and `destinationLongitude` since `trip-listing-api.md` 2.1.0 (the `dropoff` row said no client wrote them); a trip from before that still has no point. No behaviour change. |
| 1.0.7 | 2026-11-06 | Section 2 as built (LT-12): `dropoff.note` is the order's `dropoffNote` for a caller who may read it (the buyer, the farmer, the committed trucker; `null` for a trucker not committed), in every phase including `ended`; read from the orders table, best effort. Other stops never carry a note. The order's own drop-off point is LT-14. |
| 1.0.6 | 2026-10-29 | Section 3: `awayStops` and `summary.awayStops`, the pauses more than 5 km from every QR scan point and every planned stop of the trip (additive; the admin board's stops off the stop list). |
| 1.0.5 | 2026-10-28 | Section 3 as built (LT-13): the refusal is the admin `403 ADMIN_001` (an admin role claim without the admin group included), unknown or soft-deleted is `404 ADMIN_018`, `503 ADMIN_004` without the tables; the response in full: the window (to the time the delivery left the road, `cancelledAt` for a cancelled one; to now plus the clock skew while open), `tripId` (`null` for a self-pickup), the QR scan points, every point with `receivedAt`, `kind`, `source`, `accuracyM`, `mocked`, `pausedUntil`, `coarse` and `late`, legs between precise fixes only with the `jump` flag of the `GPS_JUMP` rule, the track's pauses, the gaps (over 90 minutes without a fix, pauses left out) and the summary. |
| 1.0.4 | 2026-10-28 | Section 4 as built (LT-07): the trucker param is `truckerName` (the wire name, `notifications-api.md` section 4), not `trucker`; `minutes` is left out when it rounds to 0 or is unknown. Section 5, invariant 6: only a fix with `accuracyM` at most 1,000 has effects by its position (a cell tower guess could cross the 2 km, 5 km and 1 km lines on its error alone); `GPS_MOCKED` does not depend on it. |
| 1.0.3 | 2026-10-28 | Section 2, `otherStops` (privacy, design §7 and D7): planned points only, the listing location for a pickup and the planned drop-off point for a drop-off, never another order's `gpsPickup` or `gpsDropoff`; a stop done before this delivery's `pickedUpAt`, or at an unknown time, is left out. |
| 1.0.2 | 2026-10-28 | Section 2 as built (LT-06): the route `GET /deliveries/{id}/track`; a soft-deleted delivery is `404`; the latest event is the trip's; the window end allows the 2 minute phone clock skew; how pauses are cut; the drop-off point is the trip's destination point (no coordinates exist for a registered place), `null` without it; which points the other stops use, `[]` before pickup and after delivery; while `paused` the arrival window counts from `pausedUntil`, the start moves to the first 5 minute mark at or after now and the window stays at least 10 minutes wide; the summary's window, rounding and zeros; no coordinates in any field when `ended`. |
| 1.0.1 | 2026-10-28 | Section 1 as built (LT-05): when a delivery left the road (`confirmedAt`, or `cancelledAt` after pickup); `LOCATION_NOT_ACTIVE` (deferred) also while another delivery on the trip is still `pending`, and in place of `LOCATION_SHARING_ENDED` after a delivery write earlier in the same batch; the window is checked first, so a ping older than 7 days answers `LOCATION_STALE`; the fix limit counts the clock hour (UTC) of `capturedAt`. |
| 1.0.0 | 2026-10-28 | First version (EPIC LT): `location_ping`, track, admin trail, `truck_nearby`. |
