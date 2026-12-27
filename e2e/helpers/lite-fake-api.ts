/**
 * One stateful, in-memory fake of the WeredaConnect API for the Lite web app
 * (WC-281, specs/contracts/lite-mode.md 1.1.0).
 *
 * Why a fake: the Lite server is not deployed anywhere. The Lite web build is
 * compiled with API_BASE_URL = FAKE_API_ORIGIN, nothing listens there, and
 * every browser context of a test routes that origin to ONE LiteFakeApi
 * instance, so what the buyer does is what the farmer then sees.
 *
 * Nothing here talks to a real host. `attach` also installs a catch-all that
 * aborts and records every request that would leave localhost (`leaks`).
 *
 * Response shapes follow what the app's web repositories parse
 * (mobile/lib/features/**\/web_*repository*.dart, core/auth/auth_service.dart,
 * features/notifications/data/notification_api.dart) and the server DTOs
 * (server/src/Models). The rules follow lite-mode.md and the refusal texts of
 * server/src/Functions/SyncFunction.Lite.cs and Helpers/LiteRequests.cs.
 * What is an assumption about the server is marked ASSUMPTION.
 */
import type { BrowserContext, Request, Route } from "@playwright/test";
import { randomUUID } from "crypto";

export const FAKE_API_ORIGIN = "http://localhost:8787";

export type Role = "farmer" | "trucker" | "buyer";
export type FakeMode = "lite" | "full";

export interface FakeUser {
  userId: string;
  phoneNumber: string;
  password: string;
  displayName: string;
  role: Role;
  woreda: string;
  preferredLanguage: string;
  buyerType?: string;
  companyName?: string;
  blockedUserIds: string[];
  version: number;
}

export interface FakeCrop {
  cropId: string;
  farmerId: string;
  farmerName: string;
  cropType: string;
  woreda: string;
  locationName: string;
  quantityKg: number;
  pricePerKg: number;
  latitude: number;
  longitude: number;
  description: string;
  photoIds: string[];
  status: string; // available | sold | deleted
  createdAt: string;
  updatedAt: string;
  version: number;
}

export interface FakeTrip {
  tripId: string;
  truckerId: string;
  truckerName: string;
  vehiclePlate?: string;
  vehicleDescription?: string;
  fromWoreda: string;
  toWoreda: string;
  departureDate: string;
  capacity: number;
  pricePerQuintal: number;
  status: string; // open | cancelled | ...
  createdAt: string;
  updatedAt: string;
  version: number;
}

export interface FakeOrder {
  orderId: string;
  listingId: string;
  buyerId: string;
  farmerId: string;
  buyerName: string;
  farmerName: string;
  cropType: string;
  quantity: number;
  pricePerUnit: number;
  status: string; // created | accepted | rejected | cancelled | settled
  createdAt: string;
  updatedAt: string;
  version: number;
  respondedAt?: string;
  rejectionReason?: string;
  cancelledAt?: string;
  cancelReason?: string;
  cancelledBy?: string;
  settledAt?: string;
  farmerResponse?: string;
}

/** The statuses a Lite request can have; any other is an order of the full app. */
export const LITE_STATUSES = ["created", "accepted", "rejected", "cancelled", "settled"];

export interface FakeMessage {
  messageId: string;
  conversationId: string;
  contextType: string;
  contextId: string;
  senderId: string;
  recipientId: string;
  senderName: string;
  recipientName: string;
  body: string;
  createdAt: string;
  version: number;
}

export interface FakeNotification {
  notificationId: string;
  userId: string;
  type: string;
  entity: string;
  entityId: string;
  orderId?: string;
  params: Record<string, string>;
  createdAt: string;
}

export interface LoggedCall {
  at: string;
  who: string; // display name, or "anonymous"
  role: string;
  method: string;
  path: string;
  query: Record<string, string>;
  body: unknown;
  status: number;
  response: unknown;
}

/** The limits of lite-mode.md sections 2, 3 and 5. */
export const LIMITS = {
  revealsPerDay: 30,
  requestsPerDay: 20,
  messagesPerDay: 200,
  newConversationsPerDay: 20,
  blockedUsers: 200,
  reportsPerDay: 10, // ASSUMPTION: listing-report-api.md daily limit, not read by any journey.
};

/** The SMS code the fake accepts on /auth/verify-otp. */
export const OTP_CODE = "123456";

const iso = (d = new Date()) => d.toISOString();

/** An unsigned JWT with the claims the app reads: sub, exp, custom:role. */
function fakeJwt(user: FakeUser, use: "id" | "access"): string {
  const enc = (o: unknown) =>
    Buffer.from(JSON.stringify(o)).toString("base64url");
  const payload = {
    sub: user.userId,
    token_use: use,
    exp: Math.floor(Date.now() / 1000) + 3600,
    phone_number: user.phoneNumber,
    ...(use === "id" ? { "custom:role": user.role } : {}),
  };
  return `${enc({ alg: "none", typ: "JWT" })}.${enc(payload)}.fake`;
}

function subOf(token: string | undefined): string | undefined {
  if (!token) return undefined;
  const parts = token.replace(/^Bearer\s+/i, "").split(".");
  if (parts.length !== 3) return undefined;
  try {
    return JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8")).sub;
  } catch {
    return undefined;
  }
}

class Refusal extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}

type SyncOp = {
  operationId: string;
  entityType: string;
  action: string;
  entityId: string;
  timestamp?: string;
  idempotencyKey?: string;
  data?: Record<string, unknown>;
};

type SyncResult = {
  operationId: string;
  entityId: string;
  status: "success" | "error" | "conflict" | "duplicate";
  message?: string;
  serverVersion?: number;
};

/**
 * The routes the Lite server does not have (lite-mode.md section 1, and the
 * infra test infra/test/unit/lite-mode.test.ts): escrow, the Telebirr
 * webhook, Fayda, and the admin money pages.
 */
const LITE_REMOVED_ROUTES: RegExp[] = [
  /^\/escrow(\/|$)/,
  /^\/webhooks\/telebirr(\/|$)/,
  /^\/auth\/fayda-/,
  /^\/user\/fayda-/,
  /^\/admin\/(escrows|disputes|payouts|payments)(\/|$)/,
  /^\/admin\/analytics\/revenue(\/|$)/,
];

/** True for a path the Lite server answers 404 because the route is not deployed. */
export function isLiteRemovedRoute(path: string): boolean {
  return LITE_REMOVED_ROUTES.some((route) => route.test(path));
}

export class LiteFakeApi {
  mode: FakeMode;
  /** When true every API call fails as a dead connection (journey 13). */
  offline = false;

  users = new Map<string, FakeUser>();
  crops = new Map<string, FakeCrop>();
  trips = new Map<string, FakeTrip>();
  orders = new Map<string, FakeOrder>();
  messages: FakeMessage[] = [];
  notifications: FakeNotification[] = [];
  intents = new Map<string, Record<string, unknown>>();
  ratings = new Map<string, Record<string, unknown>>();
  reports = new Map<string, Record<string, unknown>>();
  /** Registrations waiting for their SMS code, by phone. */
  pendingRegistrations = new Map<string, FakeUser>();
  /** Listings each buyer revealed today: buyerId -> set of "type:id". */
  reveals = new Map<string, Set<string>>();
  /** The transaction-audit rows of section 3 (no phone in them). */
  audit: Record<string, string>[] = [];
  /** Idempotency keys already applied (a resend is a duplicate). */
  private seenKeys = new Set<string>();

  /** Every API call the app made, in order. */
  log: LoggedCall[] = [];
  /** Requests that tried to leave localhost. Must stay empty. */
  leaks: string[] = [];
  /** Font CDN requests the engine tried and the guard blocked (not a leak of app data). */
  blockedFontRequests: string[] = [];
  /**
   * API calls answered 404 because there is no such route: a path the fake
   * has no handler for and, in Lite mode, every call to a route the Lite
   * server does not have (`isLiteRemovedRoute`). The Lite fixture fails a
   * test that leaves one here, unless the spec said it expects it
   * (`expectedUnhandled`).
   */
  unhandled: string[] = [];
  /**
   * The `unhandled` entries ("METHOD /path") a test may leave. A spec adds a
   * pattern here only for a call it then asserts on itself. One entry is
   * here from the start, and it is a gap of the fake, not a removed route:
   * the profile screen reads `GET /reputation/me`, which the Lite server
   * has and the fake does not implement (00-findings.md, the fake's
   * assumptions), so the app sees a 404 and shows the profile without it.
   */
  expectedUnhandled: RegExp[] = [/^GET \/reputation\/me$/];

  // Well-known users.
  farmer!: FakeUser;
  trucker!: FakeUser;
  buyer!: FakeUser;
  farmer2!: FakeUser;
  trucker2!: FakeUser;

  constructor(mode: FakeMode = "lite") {
    this.mode = mode;
    this.seed();
  }

  // ───────────────────────── seed data ─────────────────────────

  private seed() {
    const user = (
      userId: string,
      phoneNumber: string,
      displayName: string,
      role: Role,
      woreda: string,
    ): FakeUser => {
      const u: FakeUser = {
        userId,
        phoneNumber,
        password: "TestPass1dev",
        displayName,
        role,
        woreda,
        preferredLanguage: "en",
        blockedUserIds: [],
        version: 1,
      };
      this.users.set(userId, u);
      return u;
    };
    // The three dev test users of e2e/helpers/auth.ts, plus two outsiders.
    this.farmer = user(
      "11111111-1111-4111-8111-111111111111",
      "+251900100001",
      "Abebe Kebede",
      "farmer",
      "Bishoftu",
    );
    this.trucker = user(
      "22222222-2222-4222-8222-222222222222",
      "+251900100002",
      "Tadesse Worku",
      "trucker",
      "Adama",
    );
    this.buyer = user(
      "33333333-3333-4333-8333-333333333333",
      "+251900100003",
      "Meron Alemu",
      "buyer",
      "Addis Ababa",
    );
    this.farmer2 = user(
      "44444444-4444-4444-8444-444444444444",
      "+251900100004",
      "Chaltu Bekele",
      "farmer",
      "Adama",
    );
    this.trucker2 = user(
      "55555555-5555-4555-8555-555555555555",
      "+251900100005",
      "Girma Tesfaye",
      "trucker",
      "Hawassa",
    );

    this.addCrop(this.farmer, {
      cropId: "c0000001-0000-4000-8000-000000000001",
      cropType: "teff",
      quantityKg: 20,
      pricePerKg: 120,
      description: "White teff, this season",
    });
    this.addCrop(this.farmer2, {
      cropId: "c0000002-0000-4000-8000-000000000002",
      cropType: "maize",
      quantityKg: 35,
      pricePerKg: 45,
      description: "Dry maize in sacks",
    });
    this.addTrip(this.trucker, {
      tripId: "70000001-0000-4000-8000-000000000001",
      fromWoreda: "Bishoftu",
      toWoreda: "Addis Ababa",
      capacity: 40,
      pricePerQuintal: 150,
    });
    this.addTrip(this.trucker2, {
      tripId: "70000002-0000-4000-8000-000000000002",
      fromWoreda: "Adama",
      toWoreda: "Addis Ababa",
      capacity: 60,
      pricePerQuintal: 130,
    });
  }

  addCrop(owner: FakeUser, c: Partial<FakeCrop>): FakeCrop {
    const now = iso();
    const crop: FakeCrop = {
      cropId: c.cropId ?? randomUUID(),
      farmerId: owner.userId,
      farmerName: owner.displayName,
      cropType: c.cropType ?? "teff",
      woreda: c.woreda ?? owner.woreda,
      locationName: c.locationName ?? owner.woreda,
      quantityKg: c.quantityKg ?? 100,
      pricePerKg: c.pricePerKg ?? 100,
      latitude: c.latitude ?? 8.75,
      longitude: c.longitude ?? 38.98,
      description: c.description ?? "",
      photoIds: c.photoIds ?? [],
      status: c.status ?? "available",
      createdAt: c.createdAt ?? now,
      updatedAt: now,
      version: 1,
    };
    this.crops.set(crop.cropId, crop);
    return crop;
  }

  addTrip(owner: FakeUser, t: Partial<FakeTrip>): FakeTrip {
    const now = iso();
    const trip: FakeTrip = {
      tripId: t.tripId ?? randomUUID(),
      truckerId: owner.userId,
      truckerName: owner.displayName,
      vehiclePlate: t.vehiclePlate ?? "AA-3-12345",
      vehicleDescription: t.vehicleDescription ?? "Isuzu NPR",
      fromWoreda: t.fromWoreda ?? owner.woreda,
      toWoreda: t.toWoreda ?? "Addis Ababa",
      // Three days ahead, so the trip has not left.
      departureDate:
        t.departureDate ?? iso(new Date(Date.now() + 3 * 24 * 3600 * 1000)),
      capacity: t.capacity ?? 40,
      pricePerQuintal: t.pricePerQuintal ?? 150,
      status: t.status ?? "open",
      createdAt: t.createdAt ?? now,
      updatedAt: now,
      version: 1,
    };
    this.trips.set(trip.tripId, trip);
    return trip;
  }

  /** A request already in the fake's data (for journeys that start mid-flow). */
  addOrder(o: {
    crop: FakeCrop;
    buyer?: FakeUser;
    quantity?: number;
    status?: string;
  }): FakeOrder {
    const buyer = o.buyer ?? this.buyer;
    const farmer = this.users.get(o.crop.farmerId)!;
    const now = iso();
    const order: FakeOrder = {
      orderId: randomUUID(),
      listingId: o.crop.cropId,
      buyerId: buyer.userId,
      farmerId: farmer.userId,
      buyerName: buyer.displayName,
      farmerName: farmer.displayName,
      cropType: o.crop.cropType,
      quantity: o.quantity ?? 100,
      pricePerUnit: o.crop.pricePerKg,
      status: o.status ?? "created",
      createdAt: now,
      updatedAt: now,
      version: 1,
    };
    if (order.status === "accepted" || order.status === "settled") {
      order.respondedAt = now;
      order.farmerResponse = "accepted";
    }
    if (order.status === "settled") order.settledAt = now;
    this.orders.set(order.orderId, order);
    return order;
  }

  /** Marks `count` other listings as already revealed today by `buyer` (drives CONTACT_RATE_LIMITED honestly). */
  useRevealQuota(buyer: FakeUser, count: number) {
    const set = this.revealSet(buyer.userId);
    for (let i = 0; i < count; i++) set.add(`crop:quota-filler-${i}`);
  }

  /** What `window.__seedAuth` takes: a session for `user` as /auth/login would answer. */
  session(user: FakeUser) {
    return {
      phone: user.phoneNumber,
      tokens: this.tokens(user),
      user: this.userDto(user),
    };
  }

  // ───────────────────────── routing ─────────────────────────

  /**
   * Routes `context` to this fake. Call it for every browser context of the
   * test. Anything that is not the app's own origin or this API is aborted.
   */
  async attach(context: BrowserContext, appOrigins: string[]): Promise<void> {
    // Registered first, so it runs last: the guard.
    await context.route("**/*", async (route) => {
      const url = route.request().url();
      if (
        appOrigins.some((o) => url.startsWith(o)) ||
        url.startsWith("data:") ||
        url.startsWith("blob:") ||
        url.startsWith("about:")
      ) {
        return route.continue();
      }
      if (/^https:\/\/fonts\.(gstatic|googleapis)\.com\//.test(url)) {
        // The Flutter engine asks Google Fonts for glyphs the bundled fonts
        // lack. Blocked like everything else; kept apart from `leaks`
        // because it carries no app data.
        this.blockedFontRequests.push(url);
        return route.abort("blockedbyclient");
      }
      this.leaks.push(`${route.request().method()} ${url}`);
      return route.abort("blockedbyclient");
    });
    await context.route(`${FAKE_API_ORIGIN}/**`, (route) =>
      this.handleRoute(route),
    );
  }

  private async handleRoute(route: Route): Promise<void> {
    const request = route.request();
    const cors = {
      "access-control-allow-origin": "*",
      "access-control-allow-headers": "*",
      "access-control-allow-methods": "GET,POST,PUT,DELETE,OPTIONS",
      "access-control-expose-headers": "*",
    };
    if (request.method() === "OPTIONS") {
      return route.fulfill({ status: 204, headers: cors });
    }
    if (this.offline) {
      this.record(request, undefined, 0, "offline: connection aborted");
      return route.abort("internetdisconnected");
    }
    const url = new URL(request.url());
    let body: unknown;
    try {
      body = request.postDataJSON();
    } catch {
      body = request.postData() ?? undefined;
    }
    const caller = this.users.get(
      subOf(request.headers()["authorization"]) ?? "",
    );
    let status = 200;
    let response: unknown;
    try {
      response = this.dispatch(
        request.method(),
        url.pathname,
        url.searchParams,
        body as Record<string, unknown> | undefined,
        caller,
      );
      if (
        response &&
        typeof response === "object" &&
        "__status" in (response as Record<string, unknown>)
      ) {
        const r = response as Record<string, unknown>;
        status = r.__status as number;
        delete r.__status;
      }
    } catch (e) {
      if (e instanceof Refusal) {
        status = e.status;
        response = { error: { code: e.code, message: e.message } };
      } else {
        status = 500;
        response = {
          error: { code: "FAKE_BUG", message: String((e as Error).stack) },
        };
      }
    }
    this.record(request, body, status, response, caller);
    return route.fulfill({
      status,
      headers: { ...cors, "content-type": "application/json" },
      body: JSON.stringify(response ?? {}),
    });
  }

  private record(
    request: Request,
    body: unknown,
    status: number,
    response: unknown,
    caller?: FakeUser,
  ) {
    const url = new URL(request.url());
    this.log.push({
      at: iso(),
      who: caller?.displayName ?? "anonymous",
      role: caller?.role ?? "",
      method: request.method(),
      path: url.pathname,
      query: Object.fromEntries(url.searchParams),
      body,
      status,
      response,
    });
  }

  /** Calls matching `method` and a path prefix, optionally by caller name. */
  calls(method: string, pathPrefix: string, who?: string): LoggedCall[] {
    return this.log.filter(
      (c) =>
        c.method === method &&
        c.path.startsWith(pathPrefix) &&
        (who === undefined || c.who === who),
    );
  }

  /** The /sync operations of one entity type the app sent, with the fake's result. */
  syncOps(entityType: string, who?: string) {
    const out: { op: SyncOp; result: SyncResult; who: string }[] = [];
    for (const call of this.calls("POST", "/sync", who)) {
      const ops =
        ((call.body as Record<string, unknown>)?.operations as SyncOp[]) ?? [];
      const results =
        ((call.response as Record<string, unknown>)?.results as SyncResult[]) ??
        [];
      ops.forEach((op, i) => {
        if (op.entityType === entityType) {
          out.push({ op, result: results[i], who: call.who });
        }
      });
    }
    return out;
  }

  // ───────────────────────── dispatch ─────────────────────────

  private dispatch(
    method: string,
    path: string,
    q: URLSearchParams,
    body: Record<string, unknown> | undefined,
    caller: FakeUser | undefined,
  ): unknown {
    const seg = path.split("/").filter(Boolean);
    const key = `${method} /${seg[0] ?? ""}`;

    if (path === "/health") return { status: "healthy" };

    // Lite: a route that is not deployed is a 404 for anyone, signed in or
    // not, and the app has no business calling it.
    if (this.mode === "lite" && isLiteRemovedRoute(path)) {
      this.unhandled.push(`${method} ${path}`);
      throw new Refusal(404, "NOT_FOUND", "Not found.");
    }

    // Auth routes take no bearer.
    if (seg[0] === "auth") return this.auth(method, seg[1] ?? "", body ?? {});

    // A presigned photo upload target (PUT, no bearer, as S3).
    if (seg[0] === "fake-upload") return {};

    if (!caller) {
      throw new Refusal(401, "UNAUTHORIZED", "Authentication required.");
    }

    switch (key) {
      case "GET /user":
        if (seg[1] === "profile") return { user: this.profileDto(caller) };
        break;
      case "GET /crops":
        return seg[1]
          ? this.getCrop(caller, seg[1])
          : this.listCrops(caller, q);
      case "POST /crops":
        if (seg[2] === "photos") {
          const photos = (body?.photos as { photoId: string }[]) ?? [];
          return {
            uploads: photos.map((p) => ({
              photoId: p.photoId,
              uploadUrl: `${FAKE_API_ORIGIN}/fake-upload/${seg[1]}/${p.photoId}`,
            })),
          };
        }
        break;
      case "GET /trips":
        return seg[1]
          ? this.getTrip(caller, seg[1])
          : this.listTrips(caller, q);
      case "GET /orders":
        return seg[1]
          ? this.getOrder(caller, decodeURIComponent(seg[1]))
          : this.listOrders(caller, q);
      case "GET /deliveries":
        // Lite has no deliveries (section 2).
        if (seg[1]) {
          throw new Refusal(404, "DELIVERY_NOT_FOUND", "Delivery not found.");
        }
        return { deliveries: [] };
      case "GET /messages":
        return this.listMessages(caller, q);
      case "GET /notifications":
        return this.listNotifications(caller, q);
      case "GET /ratings":
        return seg[1]
          ? this.getRating(decodeURIComponent(seg[1]))
          : this.listRatings(q.get("rateeId") ?? "");
      case "GET /intents":
        return {
          intents: [...this.intents.values()].filter(
            (i) => i.buyerId === caller.userId,
          ),
          complete: true,
        };
      case "POST /contact":
        if (seg[1] === "reveal") return this.reveal(caller, body ?? {});
        break;
      case "POST /sync":
        return this.sync(caller, body ?? {});
      case "GET /escrow":
        // Full app only (Lite never gets here: the route is not deployed).
        // An empty history is enough for the payments entry to render.
        return { payments: [], items: [] };
      case "POST /devices":
      case "POST /device-tokens":
      case "DELETE /device-tokens":
        return {};
    }
    this.unhandled.push(`${method} ${path}`);
    throw new Refusal(404, "NOT_FOUND", "Not found.");
  }

  // ───────────────────────── auth ─────────────────────────

  private tokens(user: FakeUser) {
    return {
      accessToken: fakeJwt(user, "access"),
      refreshToken: `refresh-${user.userId}`,
      idToken: fakeJwt(user, "id"),
      expiresIn: 3600,
      tokenType: "Bearer",
    };
  }

  private userDto(u: FakeUser) {
    return {
      userId: u.userId,
      phoneNumber: u.phoneNumber,
      displayName: u.displayName,
      fullName: null,
      role: u.role,
      woreda: u.woreda,
      // User rows keep their Fayda attributes, always empty (section 1).
      faydaId: null,
      faydaVerified: false,
      faydaVerifiedAt: null,
      preferredLanguage: u.preferredLanguage,
      isPhoneVerified: true,
      suspended: false,
      buyerType: u.buyerType ?? null,
      companyName: u.companyName ?? null,
      blockedUserIds: u.blockedUserIds,
    };
  }

  private profileDto(u: FakeUser) {
    return {
      userId: u.userId,
      displayName: u.displayName,
      fullName: null,
      role: u.role,
      woreda: u.woreda,
      preferredLanguage: u.preferredLanguage,
      buyerType: u.buyerType ?? null,
      companyName: u.companyName ?? null,
      version: u.version,
      blockedUserIds: u.blockedUserIds,
    };
  }

  private byPhone(phone: string): FakeUser | undefined {
    return [...this.users.values()].find((u) => u.phoneNumber === phone);
  }

  private auth(
    method: string,
    route: string,
    body: Record<string, unknown>,
  ): unknown {
    if (method !== "POST") {
      throw new Refusal(404, "NOT_FOUND", "Not found.");
    }
    const phone = String(body.phoneNumber ?? "");
    switch (route) {
      case "login": {
        const user = this.byPhone(phone);
        if (!user || user.password !== body.password) {
          throw new Refusal(
            401,
            "AUTH_014",
            "Invalid phone number or password.",
          );
        }
        return {
          tokens: this.tokens(user),
          user: this.userDto(user),
          newDevice: false,
        };
      }
      case "register": {
        if (this.mode === "full" && !body.faydaVerificationToken) {
          // ASSUMPTION: the full app's refusal of a registration with no Fayda token.
          throw new Refusal(
            400,
            "AUTH_021",
            "Fayda verification is required to register.",
          );
        }
        if (this.byPhone(phone)) {
          throw new Refusal(
            409,
            "AUTH_003",
            "This phone number is already registered.",
          );
        }
        const name = String(body.displayName ?? "").trim();
        if (!name) {
          // Section 1: a missing name is a validation error on the name field.
          throw new Refusal(400, "AUTH_001", "displayName is required.");
        }
        const user: FakeUser = {
          userId: randomUUID(),
          phoneNumber: phone,
          password: String(body.password ?? ""),
          displayName: name,
          role: String(body.role) as Role,
          woreda: String(body.woreda ?? ""),
          preferredLanguage: String(body.preferredLanguage ?? "en"),
          buyerType: body.buyerType as string | undefined,
          companyName: body.companyName as string | undefined,
          blockedUserIds: [],
          version: 1,
        };
        this.pendingRegistrations.set(phone, user);
        // Section 1: the phone is always proven by the SMS code.
        return {
          __status: 202,
          userId: user.userId,
          phoneNumber: phone,
          otpRequired: true,
          otpExpiresAt: iso(new Date(Date.now() + 5 * 60 * 1000)),
          user: this.userDto(user),
          message: "Enter the code sent by SMS.",
        };
      }
      case "verify-otp": {
        const pending = this.pendingRegistrations.get(phone);
        if (!pending || body.otpCode !== OTP_CODE) {
          throw new Refusal(400, "AUTH_031", "The code is wrong or expired.");
        }
        this.pendingRegistrations.delete(phone);
        this.users.set(pending.userId, pending);
        return {
          tokens: this.tokens(pending),
          user: this.userDto(pending),
          newDevice: false,
        };
      }
      case "resend-otp":
        return { otpExpiresAt: iso(new Date(Date.now() + 5 * 60 * 1000)) };
      case "refresh": {
        const id = String(body.refreshToken ?? "").replace("refresh-", "");
        const user = this.users.get(id);
        if (!user) {
          throw new Refusal(401, "AUTH_016", "Session expired.");
        }
        return { tokens: this.tokens(user) };
      }
      case "logout":
        return {};
    }
    // An auth route the fake does not know (Lite's /auth/fayda-* never get here).
    this.unhandled.push(`POST /auth/${route}`);
    throw new Refusal(404, "NOT_FOUND", "Not found.");
  }

  // ───────────────────────── crops and trips ─────────────────────────

  /** A crop as lists and detail return it. Never a phone (invariant 3). */
  private cropDto(c: FakeCrop) {
    return {
      cropId: c.cropId,
      farmerId: c.farmerId,
      farmerName: c.farmerName,
      cropType: c.cropType,
      woreda: c.woreda,
      locationName: c.locationName,
      quantityKg: c.quantityKg,
      pricePerKg: c.pricePerKg,
      latitude: c.latitude,
      longitude: c.longitude,
      description: c.description,
      photos: c.photoIds.map((photoId) => ({
        photoId,
        thumbUrl: null,
        fullUrl: null,
      })),
      status: c.status,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
      version: c.version,
    };
  }

  private listCrops(caller: FakeUser, q: URLSearchParams) {
    // Role visibility (CRITICAL): a farmer reads only their own crops, a
    // trucker none, a buyer all available ones.
    if (caller.role === "trucker") {
      throw new Refusal(403, "CROP_FORBIDDEN", "Truckers cannot read crops.");
    }
    const asked = q.get("farmerId");
    if (caller.role === "farmer" && asked && asked !== caller.userId) {
      throw new Refusal(
        403,
        "CROP_FORBIDDEN",
        "You can only read your own listings.",
      );
    }
    let rows = [...this.crops.values()].filter((c) => c.status !== "deleted");
    if (caller.role === "farmer") {
      rows = rows.filter((c) => c.farmerId === caller.userId);
    } else {
      if (asked) rows = rows.filter((c) => c.farmerId === asked);
      // ASSUMPTION: a buyer's list holds available listings only.
      rows = rows.filter((c) => c.status === "available");
    }
    const status = q.get("status");
    if (status) rows = rows.filter((c) => c.status === status);
    const cropType = q.get("cropType");
    if (cropType) rows = rows.filter((c) => c.cropType === cropType);
    rows.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return { crops: rows.map((c) => this.cropDto(c)), nextToken: null };
  }

  private getCrop(caller: FakeUser, id: string) {
    const c = this.crops.get(id);
    if (caller.role === "trucker") {
      throw new Refusal(403, "CROP_FORBIDDEN", "Truckers cannot read crops.");
    }
    if (!c || c.status === "deleted") {
      throw new Refusal(404, "CROP_NOT_FOUND", "Crop listing not found.");
    }
    if (caller.role === "farmer" && c.farmerId !== caller.userId) {
      throw new Refusal(
        403,
        "CROP_FORBIDDEN",
        "You can only read your own listings.",
      );
    }
    return { crop: this.cropDto(c) };
  }

  /** A trip as lists and detail return it. Never a phone (invariant 3). */
  private tripDto(t: FakeTrip) {
    return {
      tripId: t.tripId,
      truckerId: t.truckerId,
      truckerName: t.truckerName,
      vehiclePlate: t.vehiclePlate ?? null,
      vehicleDescription: t.vehicleDescription ?? null,
      fromWoreda: t.fromWoreda,
      toWoreda: t.toWoreda,
      departureDate: t.departureDate,
      capacity: t.capacity,
      bookedQuintals: 0,
      remainingQuintals: t.capacity,
      pricePerQuintal: t.pricePerQuintal,
      status: t.status,
      matchedListings: [],
      createdAt: t.createdAt,
      updatedAt: t.updatedAt,
      version: t.version,
    };
  }

  private listTrips(caller: FakeUser, q: URLSearchParams) {
    // Role visibility (CRITICAL): a trucker reads only their own trips, a
    // farmer none, a buyer all open ones.
    if (caller.role === "farmer") {
      throw new Refusal(403, "TRIP_FORBIDDEN", "Farmers cannot read trips.");
    }
    const asked = q.get("truckerId");
    if (caller.role === "trucker" && asked && asked !== caller.userId) {
      throw new Refusal(
        403,
        "TRIP_FORBIDDEN",
        "You can only read your own trips.",
      );
    }
    let rows = [...this.trips.values()].filter((t) => t.status !== "cancelled");
    if (caller.role === "trucker") {
      rows = rows.filter((t) => t.truckerId === caller.userId);
    } else if (asked) {
      rows = rows.filter((t) => t.truckerId === asked);
    }
    const status = q.get("status");
    if (status) rows = rows.filter((t) => t.status === status);
    const from = q.get("fromWoreda");
    if (from) rows = rows.filter((t) => t.fromWoreda === from);
    const to = q.get("toWoreda");
    if (to) rows = rows.filter((t) => t.toWoreda === to);
    rows.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return { trips: rows.map((t) => this.tripDto(t)), nextToken: null };
  }

  private getTrip(caller: FakeUser, id: string) {
    const t = this.trips.get(id);
    if (caller.role === "farmer") {
      throw new Refusal(403, "TRIP_FORBIDDEN", "Farmers cannot read trips.");
    }
    if (!t) throw new Refusal(404, "TRIP_NOT_FOUND", "Trip not found.");
    if (caller.role === "trucker" && t.truckerId !== caller.userId) {
      throw new Refusal(
        403,
        "TRIP_FORBIDDEN",
        "You can only read your own trips.",
      );
    }
    return { trip: this.tripDto(t) };
  }

  // ───────────────────────── requests (orders) ─────────────────────────

  private blockedEitherWay(a: string, b: string): boolean {
    return (
      (this.users.get(a)?.blockedUserIds.includes(b) ?? false) ||
      (this.users.get(b)?.blockedUserIds.includes(a) ?? false)
    );
  }

  /**
   * Section 3, last bullets (1.1.0): the buyer and the farmer each read the
   * other's phone on the order only while it is accepted or settled, and
   * never when either has blocked the other.
   */
  private orderDto(o: FakeOrder, caller: FakeUser) {
    const party = caller.userId === o.buyerId || caller.userId === o.farmerId;
    const open =
      party &&
      (o.status === "accepted" || o.status === "settled") &&
      !this.blockedEitherWay(o.buyerId, o.farmerId);
    const total = o.quantity * o.pricePerUnit;
    const legacy = !LITE_STATUSES.includes(o.status);
    return {
      orderId: o.orderId,
      listingId: o.listingId,
      buyerId: o.buyerId,
      farmerId: o.farmerId,
      buyerName: o.buyerName,
      farmerName: o.farmerName,
      cropType: o.cropType,
      quantity: o.quantity,
      pricePerUnit: o.pricePerUnit,
      totalPrice: total,
      cropCost: total,
      // Money fields keep the full app's shape, empty or 0 (section 2).
      tripId: null,
      truckerId: null,
      truckerName: null,
      transportCost: null,
      commissionRate: 0,
      commissionAmount: 0,
      orderTotal: total,
      // An order of the full app (1.1.1) keeps what the full app wrote.
      paymentMethod: legacy ? "telebirr" : null,
      cbeTransactionId: null,
      paymentVerifiedAt: legacy ? o.createdAt : null,
      status: o.status,
      createdAt: o.createdAt,
      updatedAt: o.updatedAt,
      version: o.version,
      respondedAt: o.respondedAt ?? null,
      rejectionReason: o.rejectionReason ?? null,
      cancelledAt: o.cancelledAt ?? null,
      cancelReason: o.cancelReason ?? null,
      cancelledBy: o.cancelledBy ?? null,
      settledAt: o.settledAt ?? null,
      farmerResponse: o.farmerResponse ?? null,
      contactOpen: open,
      buyerPhone: open ? this.users.get(o.buyerId)?.phoneNumber : null,
      farmerPhone: open ? this.users.get(o.farmerId)?.phoneNumber : null,
      truckerPhone: null,
    };
  }

  private listOrders(caller: FakeUser, q: URLSearchParams) {
    // A caller reads only requests they are a party of, whatever is asked.
    let rows = [...this.orders.values()].filter(
      (o) => o.buyerId === caller.userId || o.farmerId === caller.userId,
    );
    const status = q.get("status");
    if (status) rows = rows.filter((o) => o.status === status);
    rows.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return { orders: rows.map((o) => this.orderDto(o, caller)), nextToken: null };
  }

  private getOrder(caller: FakeUser, id: string) {
    const o = this.orders.get(id);
    if (!o) throw new Refusal(404, "ORDER_NOT_FOUND", "Order not found.");
    if (o.buyerId !== caller.userId && o.farmerId !== caller.userId) {
      throw new Refusal(
        403,
        "ORDER_FORBIDDEN",
        "You are not a party of this order.",
      );
    }
    return { order: this.orderDto(o, caller) };
  }

  /** Test seeding: a message already in a thread, as if sent earlier. */
  addMessage(m: {
    from: FakeUser;
    to: FakeUser;
    contextType: "order" | "crop" | "trip";
    contextId: string;
    body: string;
  }): FakeMessage {
    const ids = [m.from.userId, m.to.userId].sort();
    const message: FakeMessage = {
      messageId: randomUUID(),
      conversationId: `${m.contextType}:${m.contextId}:${ids[0]}:${ids[1]}`,
      contextType: m.contextType,
      contextId: m.contextId,
      senderId: m.from.userId,
      recipientId: m.to.userId,
      senderName: m.from.displayName,
      recipientName: m.to.displayName,
      body: m.body,
      createdAt: this.nextMessageTime(),
      version: 1,
    };
    this.messages.push(message);
    return message;
  }

  /** Puts an order notification in a user's inbox (also used for seeding). */
  notify(
    userId: string,
    type: string,
    order: FakeOrder,
  ) {
    this.notifications.push({
      notificationId: randomUUID(),
      userId,
      type,
      entity: "order",
      entityId: order.orderId,
      orderId: order.orderId,
      params: {
        buyerName: order.buyerName,
        farmerName: order.farmerName,
        cropType: order.cropType,
        quantityKg: String(order.quantity),
      },
      createdAt: iso(),
    });
  }

  private syncOrder(caller: FakeUser, op: SyncOp): SyncResult {
    const data = op.data ?? {};
    const fail = (message: string): SyncResult => ({
      operationId: op.operationId,
      entityId: op.entityId,
      status: "error",
      message,
    });
    const now = iso();

    if (op.action === "create") {
      if (caller.role !== "buyer") {
        return fail("ORDER_UNAUTHORIZED: Only buyers can create orders.");
      }
      if (!caller.displayName.trim()) {
        return fail("ORDER_VALIDATION: Add your name to your profile first.");
      }
      if (data.tripId) {
        return fail(
          "ORDER_TRIP_NOT_ALLOWED: A request names no trip. Arrange transport with the trucker directly.",
        );
      }
      const crop = this.crops.get(String(data.listingId ?? ""));
      if (!crop || crop.status !== "available") {
        return fail("ORDER_VALIDATION: This listing is no longer available.");
      }
      // 1.1.1: a request cannot ask for more than the listing holds.
      // ASSUMPTION: the request's quantity is in kg and the listing's
      // `quantityKg` is in quintals, as the app sends and shows them.
      if (Number(data.quantity ?? 0) > crop.quantityKg * 100) {
        return fail("ORDER_VALIDATION: The listing does not hold that much.");
      }
      const farmer = this.users.get(crop.farmerId)!;
      if (farmer.blockedUserIds.includes(caller.userId)) {
        return fail(
          "ORDER_BLOCKED: This farmer does not accept requests from you.",
        );
      }
      const today = now.slice(0, 10);
      const sentToday = [...this.orders.values()].filter(
        (o) => o.buyerId === caller.userId && o.createdAt.slice(0, 10) === today,
      ).length;
      if (sentToday >= LIMITS.requestsPerDay) {
        return fail(
          `ORDER_RATE_LIMITED: You can send at most ${LIMITS.requestsPerDay} requests a day. Try again tomorrow.`,
        );
      }
      const order: FakeOrder = {
        orderId: op.entityId,
        listingId: crop.cropId,
        buyerId: caller.userId,
        farmerId: crop.farmerId,
        buyerName: caller.displayName,
        farmerName: farmer.displayName,
        cropType: crop.cropType,
        quantity: Number(data.quantity ?? 0),
        pricePerUnit: Number(data.pricePerUnit ?? crop.pricePerKg),
        status: "created",
        createdAt: now,
        updatedAt: now,
        version: 1,
      };
      this.orders.set(order.orderId, order);
      // Section 6: the farmer is told when a request arrives.
      this.notify(order.farmerId, "order_request", order);
      return {
        operationId: op.operationId,
        entityId: op.entityId,
        status: "success",
        serverVersion: 1,
      };
    }

    const order = this.orders.get(op.entityId);
    if (!order) return fail("ORDER_VALIDATION: Order not found.");
    const isBuyer = caller.userId === order.buyerId;
    const isFarmer = caller.userId === order.farmerId;
    if (!isBuyer && !isFarmer) {
      return fail(
        "ORDER_UNAUTHORIZED: You can only update orders you are a participant in.",
      );
    }
    if (data.version !== undefined && Number(data.version) !== order.version) {
      return {
        operationId: op.operationId,
        entityId: op.entityId,
        status: "conflict",
        message: "ORDER_CONFLICT: The request changed. Reload and try again.",
        serverVersion: order.version,
      };
    }

    // 1.1.1: an order the full app took money for is never moved by Lite.
    if (!LITE_STATUSES.includes(order.status)) {
      return fail(
        "ORDER_STATUS_NOT_AVAILABLE: This order is not available in this version of the app.",
      );
    }

    // `farmerResponse` commands are translated to the plain status write.
    let next = data.status as string | undefined;
    if (data.farmerResponse === "accept") next = "accepted";
    if (data.farmerResponse === "decline") next = "rejected";
    if (data.farmerResponse && !isFarmer) {
      return fail(
        "ORDER_UNAUTHORIZED: Only the farmer can accept or decline the order.",
      );
    }
    if (!next) return fail("ORDER_VALIDATION: Nothing to change.");
    if (!["accepted", "rejected", "cancelled", "settled"].includes(next)) {
      return fail(
        `ORDER_STATUS_NOT_AVAILABLE: The status '${next}' is not available.`,
      );
    }
    const from = order.status;
    const allowed: Record<string, string[]> = {
      created: ["accepted", "rejected", "cancelled"],
      accepted: ["settled", "cancelled"],
    };
    if (!(allowed[from] ?? []).includes(next)) {
      return fail(
        `ORDER_VALIDATION: Invalid status transition from '${from}' to '${next}'.`,
      );
    }
    if ((next === "accepted" || next === "rejected") && !isFarmer) {
      return fail(
        `ORDER_UNAUTHORIZED: Only the farmer can transition to '${next}'.`,
      );
    }
    if (from === "created" && next === "cancelled" && !isBuyer) {
      return fail(
        "ORDER_UNAUTHORIZED: Only the buyer can cancel a request the farmer has not answered.",
      );
    }

    order.status = next;
    order.updatedAt = now;
    order.version += 1;
    const other = isBuyer ? order.farmerId : order.buyerId;
    switch (next) {
      case "accepted":
        order.respondedAt = now;
        order.farmerResponse = "accepted";
        this.notify(order.buyerId, "farmer_accepted", order);
        break;
      case "rejected":
        order.respondedAt = now;
        order.farmerResponse = "declined";
        order.rejectionReason =
          (data.rejectionReason as string) ?? (data.declineReason as string);
        this.notify(order.buyerId, "order_rejected", order);
        break;
      case "cancelled":
        order.cancelledAt = now;
        order.cancelledBy = isBuyer ? "buyer" : "farmer";
        order.cancelReason =
          (data.cancelReason as string) ??
          (from === "created" ? "buyer_withdrew" : undefined);
        this.notify(other, "order_cancelled", order);
        break;
      case "settled":
        order.settledAt = now;
        // Section 6: the buyer is told when the request is completed.
        // ASSUMPTION: the farmer is told too when the buyer completes it.
        this.notify(other, "order_settled", order);
        break;
    }
    return {
      operationId: op.operationId,
      entityId: op.entityId,
      status: "success",
      serverVersion: order.version,
    };
  }

  // ───────────────────────── contact reveal (section 3) ─────────────────────────

  private revealSet(buyerId: string): Set<string> {
    let set = this.reveals.get(buyerId);
    if (!set) {
      set = new Set();
      this.reveals.set(buyerId, set);
    }
    return set;
  }

  private reveal(caller: FakeUser, body: Record<string, unknown>) {
    if (this.mode === "full") {
      // PAYMENTS_ENABLED=true: the route answers as not found.
      throw new Refusal(404, "NOT_FOUND", "Not found.");
    }
    const listingType = String(body.listingType ?? "");
    const listingId = String(body.listingId ?? "");
    if (!["crop", "trip"].includes(listingType) || !listingId) {
      throw new Refusal(
        400,
        "CONTACT_VALIDATION",
        "listingType must be crop or trip and listingId is required.",
      );
    }
    if (caller.role !== "buyer") {
      throw new Refusal(
        403,
        "CONTACT_FORBIDDEN",
        "Only buyers can ask for a listing's phone number.",
      );
    }
    const crop = listingType === "crop" ? this.crops.get(listingId) : undefined;
    const trip = listingType === "trip" ? this.trips.get(listingId) : undefined;
    const active = crop
      ? crop.status === "available"
      : trip
        ? trip.status === "open"
        : false;
    if (!active) {
      throw new Refusal(
        404,
        "CONTACT_NOT_FOUND",
        "This listing is not available.",
      );
    }
    const ownerId = crop ? crop.farmerId : trip!.truckerId;
    const owner = this.users.get(ownerId)!;
    if (owner.blockedUserIds.includes(caller.userId)) {
      throw new Refusal(
        403,
        "CONTACT_BLOCKED",
        "This user does not share their phone number with you.",
      );
    }
    const set = this.revealSet(caller.userId);
    const key = `${listingType}:${listingId}`;
    // Asking again for a listing already revealed today costs no quota.
    if (!set.has(key) && set.size >= LIMITS.revealsPerDay) {
      throw new Refusal(
        429,
        "CONTACT_RATE_LIMITED",
        `You can ask for at most ${LIMITS.revealsPerDay} phone numbers a day. Try again tomorrow.`,
      );
    }
    set.add(key);
    this.audit.push({
      type: "contact_revealed",
      buyerId: caller.userId,
      listingType,
      listingId,
      ownerId,
    });
    return {
      listingType,
      listingId,
      ownerId,
      displayName: owner.displayName,
      phone: owner.phoneNumber,
    };
  }

  // ───────────────────────── chat (section 4) and caps (section 5) ─────────────────────────

  private listMessages(caller: FakeUser, q: URLSearchParams) {
    let rows = this.messages.filter(
      (m) => m.senderId === caller.userId || m.recipientId === caller.userId,
    );
    const conversationId = q.get("conversationId");
    if (conversationId) {
      rows = rows.filter((m) => m.conversationId === conversationId);
    }
    const since = q.get("since");
    if (since) rows = rows.filter((m) => m.createdAt > since);
    return { messages: rows };
  }

  private syncMessage(caller: FakeUser, op: SyncOp): SyncResult {
    const d = op.data ?? {};
    const fail = (message: string): SyncResult => ({
      operationId: op.operationId,
      entityId: op.entityId,
      status: "error",
      message,
    });
    const forbidden =
      "MESSAGE_FORBIDDEN: You are not a participant in this conversation.";
    const contextType = String(d.contextType ?? "");
    const contextId = String(d.contextId ?? "");
    const recipient = this.users.get(String(d.recipientId ?? ""));
    const body = String(d.body ?? "").trim();
    if (d.senderId !== caller.userId) {
      return fail("MESSAGE_UNAUTHORIZED: senderId must match authenticated user.");
    }
    if (!recipient || !body) {
      return fail("MESSAGE_VALIDATION: recipientId and body are required.");
    }
    const ids = [caller.userId, recipient.userId].sort();
    const conversationId = `${contextType}:${contextId}:${ids[0]}:${ids[1]}`;
    const thread = this.messages.filter(
      (m) => m.conversationId === conversationId,
    );
    let opensConversation = false;

    if (contextType === "crop" || contextType === "trip") {
      const crop = contextType === "crop" ? this.crops.get(contextId) : undefined;
      const trip = contextType === "trip" ? this.trips.get(contextId) : undefined;
      if (!crop && !trip) {
        return fail(
          contextType === "crop"
            ? "MESSAGE_VALIDATION: Listing not found."
            : "MESSAGE_VALIDATION: Trip not found.",
        );
      }
      const ownerId = crop ? crop.farmerId : trip!.truckerId;
      const active = crop ? crop.status === "available" : trip!.status === "open";
      if (caller.userId === ownerId) {
        // The owner only replies: the recipient must have written here first.
        if (!thread.some((m) => m.senderId === recipient.userId)) {
          return fail(forbidden);
        }
      } else if (caller.role === "buyer" && recipient.userId === ownerId) {
        // The buyer starts. The first message needs an active listing (1.1.0).
        if (thread.length === 0) {
          if (!active) {
            return fail(
              "MESSAGE_VALIDATION: This listing is no longer available.",
            );
          }
          opensConversation = true;
        }
      } else {
        return fail(forbidden);
      }
    } else if (contextType === "order") {
      const order = this.orders.get(contextId);
      if (!order) return fail("MESSAGE_VALIDATION: Order not found.");
      const parties = [order.buyerId, order.farmerId];
      if (
        !parties.includes(caller.userId) ||
        !parties.includes(recipient.userId) ||
        caller.userId === recipient.userId
      ) {
        return fail(forbidden);
      }
      // Open from created, closed once rejected or cancelled; settled stays open.
      if (order.status === "rejected" || order.status === "cancelled") {
        return fail("MESSAGE_CONTACT_LOCKED: This request is closed.");
      }
    } else if (contextType === "delivery") {
      return fail("MESSAGE_CONTACT_LOCKED: Delivery threads take no new message.");
    } else {
      return fail("MESSAGE_VALIDATION: Unknown contextType.");
    }

    // Section 5: block, then the two day caps.
    if (recipient.blockedUserIds.includes(caller.userId)) {
      return fail("MESSAGE_BLOCKED: This user does not accept messages from you.");
    }
    const today = iso().slice(0, 10);
    const mineToday = this.messages.filter(
      (m) => m.senderId === caller.userId && m.createdAt.slice(0, 10) === today,
    );
    if (opensConversation) {
      const opened = new Set(
        mineToday
          .filter((m) => m.contextType === "crop" || m.contextType === "trip")
          .map((m) => m.conversationId),
      ).size;
      if (opened >= LIMITS.newConversationsPerDay) {
        return fail(
          `MESSAGE_RATE_LIMITED: You can start at most ${LIMITS.newConversationsPerDay} new conversations a day. Try again tomorrow.`,
        );
      }
    }
    if (mineToday.length >= LIMITS.messagesPerDay) {
      return fail(
        `MESSAGE_RATE_LIMITED: You can send at most ${LIMITS.messagesPerDay} messages a day. Try again tomorrow.`,
      );
    }

    // A message that holds a phone number is stored as sent (section 4).
    this.messages.push({
      messageId: op.entityId,
      conversationId,
      contextType,
      contextId,
      senderId: caller.userId,
      recipientId: recipient.userId,
      senderName: caller.displayName,
      recipientName: recipient.displayName,
      body,
      // Server time, strictly increasing, so `since` cursors never skip.
      createdAt: this.nextMessageTime(),
      version: 1,
    });
    return {
      operationId: op.operationId,
      entityId: op.entityId,
      status: "success",
      serverVersion: 1,
    };
  }

  private lastMessageMs = 0;
  private nextMessageTime(): string {
    this.lastMessageMs = Math.max(Date.now(), this.lastMessageMs + 1);
    return iso(new Date(this.lastMessageMs));
  }

  // ───────────────────────── notifications, ratings ─────────────────────────

  private listNotifications(caller: FakeUser, q: URLSearchParams) {
    const since = q.get("since");
    const rows = this.notifications
      .filter((n) => n.userId === caller.userId)
      .filter((n) => !since || n.createdAt > since)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
      .map(({ userId: _userId, ...dto }) => dto);
    return { notifications: rows, nextToken: null, cursor: iso() };
  }

  private getRating(id: string) {
    const rating = this.ratings.get(id);
    if (!rating) throw new Refusal(404, "RATING_NOT_FOUND", "Rating not found.");
    return { rating };
  }

  private listRatings(rateeId: string) {
    const rows = [...this.ratings.values()].filter((r) => r.rateeId === rateeId);
    const sum = rows.reduce((s, r) => s + Number(r.stars), 0);
    return {
      ratings: rows,
      summary: { average: rows.length ? sum / rows.length : 0, count: rows.length },
    };
  }

  private syncRating(caller: FakeUser, op: SyncOp): SyncResult {
    const d = op.data ?? {};
    const fail = (message: string): SyncResult => ({
      operationId: op.operationId,
      entityId: op.entityId,
      status: "error",
      message,
    });
    if (op.action !== "create") {
      return fail(
        `RATING_VALIDATION: Unsupported action '${op.action}'. Ratings are immutable.`,
      );
    }
    if (d.raterId !== caller.userId) {
      return fail("RATING_UNAUTHORIZED: raterId must match authenticated user.");
    }
    const order = this.orders.get(String(d.orderId ?? ""));
    if (!order) return fail("RATING_VALIDATION: Order not found.");
    const parties = [order.buyerId, order.farmerId];
    if (!parties.includes(caller.userId)) {
      return fail("RATING_FORBIDDEN: You can only rate your own orders.");
    }
    if (order.status !== "settled") {
      return fail("RATING_FORBIDDEN: You can only rate a completed request.");
    }
    if (!parties.includes(String(d.rateeId)) || d.rateeId === caller.userId) {
      return fail(
        "RATING_VALIDATION: ratee must be the other party of the request.",
      );
    }
    const ratingId = `${order.orderId}:${d.rateeId}`;
    if (op.entityId !== ratingId) {
      return fail("RATING_VALIDATION: ratingId must equal '{orderId}:{rateeId}'.");
    }
    if (this.ratings.has(ratingId)) {
      return {
        operationId: op.operationId,
        entityId: op.entityId,
        status: "conflict",
        message: "RATING_CONFLICT: Already rated.",
      };
    }
    const now = iso();
    this.ratings.set(ratingId, { ...d, ratingId, createdAt: now, updatedAt: now });
    return {
      operationId: op.operationId,
      entityId: op.entityId,
      status: "success",
      serverVersion: 1,
    };
  }

  // ───────────────────────── /sync ─────────────────────────

  private sync(caller: FakeUser, body: Record<string, unknown>) {
    const ops = (body.operations as SyncOp[]) ?? [];
    const results = ops.map((op) => this.syncOne(caller, op));
    return {
      syncBatchId: body.syncBatchId ?? randomUUID(),
      results,
      serverTime: iso(),
    };
  }

  private syncOne(caller: FakeUser, op: SyncOp): SyncResult {
    const ok = (serverVersion = 1): SyncResult => ({
      operationId: op.operationId,
      entityId: op.entityId,
      status: "success",
      serverVersion,
    });
    const fail = (message: string): SyncResult => ({
      operationId: op.operationId,
      entityId: op.entityId,
      status: "error",
      message,
    });
    if (op.idempotencyKey) {
      if (this.seenKeys.has(op.idempotencyKey)) {
        return { ...ok(), status: "duplicate" };
      }
    }
    const result = ((): SyncResult => {
      const d = op.data ?? {};
      const now = iso();
      switch (op.entityType) {
        case "crop_listing": {
          if (caller.role !== "farmer") {
            return fail("CROP_UNAUTHORIZED: Only farmers can manage crop listings.");
          }
          if (op.action === "create") {
            if (!caller.displayName.trim()) {
              return fail("CROP_VALIDATION: Add your name to your profile first.");
            }
            this.addCrop(caller, {
              cropId: op.entityId,
              cropType: String(d.cropType),
              quantityKg: Number(d.quantity),
              pricePerKg: Number(d.pricePerKg),
              latitude: Number(d.latitude ?? 0),
              longitude: Number(d.longitude ?? 0),
              locationName: String(d.locationName ?? d.woreda ?? caller.woreda),
              woreda: String(d.woreda ?? d.locationName ?? caller.woreda),
              description: String(d.description ?? ""),
              photoIds: (d.photoIds as string[]) ?? [],
            });
            return ok();
          }
          const crop = this.crops.get(op.entityId);
          if (!crop || crop.status === "deleted") {
            return fail("CROP_VALIDATION: Listing not found.");
          }
          if (crop.farmerId !== caller.userId) {
            return fail("CROP_UNAUTHORIZED: You can only change your own listings.");
          }
          if (d.version !== undefined && Number(d.version) !== crop.version) {
            return {
              operationId: op.operationId,
              entityId: op.entityId,
              status: "conflict",
              message: "CROP_CONFLICT: The listing changed.",
              serverVersion: crop.version,
            };
          }
          if (op.action === "delete") {
            // Nothing blocks deleting a listing in Lite (section 2).
            crop.status = "deleted";
          } else {
            if (d.quantity !== undefined) crop.quantityKg = Number(d.quantity);
            if (d.pricePerKg !== undefined) crop.pricePerKg = Number(d.pricePerKg);
            if (d.description !== undefined) crop.description = String(d.description);
            if (d.status !== undefined) crop.status = String(d.status);
          }
          crop.version += 1;
          crop.updatedAt = now;
          return ok(crop.version);
        }
        case "trip": {
          if (caller.role !== "trucker") {
            return fail("TRIP_UNAUTHORIZED: Only truckers can manage trips.");
          }
          if (op.action === "create") {
            if (!caller.displayName.trim()) {
              return fail("TRIP_VALIDATION: Add your name to your profile first.");
            }
            this.addTrip(caller, {
              tripId: op.entityId,
              fromWoreda: String(d.fromWoreda),
              toWoreda: String(d.toWoreda),
              departureDate: String(d.departureDate),
              capacity: Number(d.capacity),
              pricePerQuintal: Number(d.pricePerQuintal),
              vehiclePlate: d.vehiclePlate as string | undefined,
              vehicleDescription: d.vehicleDescription as string | undefined,
            });
            return ok();
          }
          const trip = this.trips.get(op.entityId);
          if (!trip) return fail("TRIP_VALIDATION: Trip not found.");
          if (trip.truckerId !== caller.userId) {
            return fail("TRIP_UNAUTHORIZED: You can only change your own trips.");
          }
          if (d.status !== undefined) trip.status = String(d.status);
          trip.version += 1;
          trip.updatedAt = now;
          return ok(trip.version);
        }
        case "order":
          return this.syncOrder(caller, op);
        case "message":
          return this.syncMessage(caller, op);
        case "rating":
          return this.syncRating(caller, op);
        case "buyer_intent": {
          if (caller.role !== "buyer") {
            return fail("INTENT_UNAUTHORIZED: Only buyers hold purchase intents.");
          }
          if (op.action === "delete") this.intents.delete(op.entityId);
          else {
            this.intents.set(op.entityId, {
              ...d,
              intentId: op.entityId,
              buyerId: caller.userId,
              createdAt: now,
              updatedAt: now,
            });
          }
          return ok();
        }
        case "user_block": {
          // Section 5: entityId is the blocked user's id, create or delete.
          if (op.action !== "create" && op.action !== "delete") {
            return fail(
              `SYNC_VALIDATION: Unsupported action '${op.action}'. A block is created or deleted.`,
            );
          }
          if (op.entityId === caller.userId) {
            return fail("SYNC_VALIDATION: You cannot block yourself.");
          }
          if (!this.users.has(op.entityId)) {
            return fail("SYNC_VALIDATION: entityId must be a user id.");
          }
          const list = caller.blockedUserIds;
          if (op.action === "create") {
            if (!list.includes(op.entityId)) {
              if (list.length >= LIMITS.blockedUsers) {
                return fail(
                  `SYNC_VALIDATION: block limit reached. An account can block at most ${LIMITS.blockedUsers} users.`,
                );
              }
              list.push(op.entityId);
            }
          } else {
            caller.blockedUserIds = list.filter((id) => id !== op.entityId);
          }
          caller.version += 1;
          return ok(caller.version);
        }
        case "listing_report": {
          const listingType = String(d.listingType ?? "");
          const listingId = String(d.listingId ?? "");
          if (listingType === "user") {
            if (listingId === caller.userId) {
              return fail("SYNC_VALIDATION: You cannot report yourself.");
            }
            // Only about a user who has sent the reporter a message or a request.
            const contacted =
              this.messages.some(
                (m) => m.senderId === listingId && m.recipientId === caller.userId,
              ) ||
              [...this.orders.values()].some(
                (o) => o.buyerId === listingId && o.farmerId === caller.userId,
              );
            if (!contacted) {
              return fail(
                "SYNC_VALIDATION: You can only report a user who has sent you a message or a request.",
              );
            }
          } else if (caller.role !== "buyer") {
            return fail("SYNC_VALIDATION: Only buyers report listings.");
          }
          const key = `${caller.userId}:${listingType}:${listingId}`;
          if (this.reports.has(key)) return { ...ok(), status: "duplicate" };
          const today = now.slice(0, 10);
          const sent = [...this.reports.values()].filter(
            (r) => r.reporterId === caller.userId && String(r.createdAt).slice(0, 10) === today,
          ).length;
          if (sent >= LIMITS.reportsPerDay) {
            return fail(
              `SYNC_VALIDATION: report limit reached. You can send at most ${LIMITS.reportsPerDay} reports a day.`,
            );
          }
          this.reports.set(key, { ...d, reporterId: caller.userId, createdAt: now });
          return ok();
        }
        case "user_profile": {
          for (const k of ["displayName", "woreda", "preferredLanguage", "companyName"] as const) {
            if (typeof d[k] === "string") (caller[k] as string) = d[k] as string;
          }
          caller.version += 1;
          return ok(caller.version);
        }
        case "delivery":
        case "delivery_photo":
        case "handoff_check_in":
        case "location_ping":
          if (this.mode === "lite") {
            return fail(
              "DELIVERY_NOT_AVAILABLE: Deliveries are not available in this release.",
            );
          }
          return ok();
      }
      return fail(`SYNC_VALIDATION: Unsupported entity '${op.entityType}'.`);
    })();
    if (op.idempotencyKey && result.status === "success") {
      this.seenKeys.add(op.idempotencyKey);
    }
    return result;
  }
}
