import { describe, expect, it } from "vitest";

import { headingSlug, rehypeHeadingIds, resolveManualLink } from "./manual";

/* Where a link written in the manual's markdown goes inside the console. */
describe("resolveManualLink", () => {
  const internal = (to: string) => ({ kind: "internal", to });

  it("opens a chapter link on its manual page, with or without ./ and with the anchor", () => {
    expect(resolveManualLink("./04-orders.md", "contents")).toEqual(internal("/manual/04-orders"));
    expect(resolveManualLink("04-orders.md", "01-system-overview")).toEqual(internal("/manual/04-orders"));
    expect(resolveManualLink("./09-fraud-detection-and-review.md#risk-score", "04-orders")).toEqual(
      internal("/manual/09-fraud-detection-and-review#risk-score"),
    );
    expect(resolveManualLink("../admin/04-orders.md#deadlines", "api-endpoints")).toEqual(
      internal("/manual/04-orders#deadlines"),
    );
  });

  it("opens the admin index as the contents page", () => {
    expect(resolveManualLink("./index.md", "04-orders")).toEqual(internal("/manual/contents"));
    expect(resolveManualLink("../admin/", "api-endpoints")).toEqual(internal("/manual/contents"));
  });

  it("opens the API folder and its pages on the two API slugs", () => {
    expect(resolveManualLink("../api/", "contents")).toEqual(internal("/manual/api-endpoints"));
    expect(resolveManualLink("../api/index.md", "contents")).toEqual(internal("/manual/api-endpoints"));
    expect(resolveManualLink("../api/endpoints.md#sync", "11-offline-and-sync")).toEqual(
      internal("/manual/api-endpoints#sync"),
    );
    expect(resolveManualLink("../api/sync-operations.md", "11-offline-and-sync")).toEqual(
      internal("/manual/api-sync-operations"),
    );
  });

  it("reads a bare file name against the folder of the open page", () => {
    expect(resolveManualLink("./sync-operations.md", "api-endpoints")).toEqual(internal("/manual/api-sync-operations"));
    expect(resolveManualLink("endpoints.md", "api-sync-operations")).toEqual(internal("/manual/api-endpoints"));
    // The admin folder has no such file.
    expect(resolveManualLink("./sync-operations.md", "04-orders")).toEqual({ kind: "none" });
  });

  it("keeps an anchor on the open page", () => {
    expect(resolveManualLink("#deadlines-t1-to-t9", "04-orders")).toEqual(internal("#deadlines-t1-to-t9"));
  });

  it("sends a web address outside", () => {
    expect(resolveManualLink("https://example.com/a?b=1#c", "04-orders")).toEqual({
      kind: "external",
      href: "https://example.com/a?b=1#c",
    });
    expect(resolveManualLink("mailto:ops@example.com", "04-orders")).toEqual({
      kind: "external",
      href: "mailto:ops@example.com",
    });
  });

  it("makes no link of a file the console does not serve, or of a script address", () => {
    expect(resolveManualLink("../api/openapi.yaml", "contents")).toEqual({ kind: "none" });
    expect(resolveManualLink("../../server/src/Functions/AdminFunction.cs", "04-orders")).toEqual({ kind: "none" });
    expect(resolveManualLink("../user/index.md", "contents")).toEqual({ kind: "none" });
    expect(resolveManualLink("javascript:alert(1)", "contents")).toEqual({ kind: "none" });
    expect(resolveManualLink("", "contents")).toEqual({ kind: "none" });
    expect(resolveManualLink(undefined, "contents")).toEqual({ kind: "none" });
  });
});

describe("headingSlug", () => {
  it("writes the id GitHub gives a heading", () => {
    expect(headingSlug("Deadlines T1 to T9")).toBe("deadlines-t1-to-t9");
    expect(headingSlug("What the buyer pays (and when)")).toBe("what-the-buyer-pays-and-when");
    expect(headingSlug("GET /admin/manual/{slug}")).toBe("get-adminmanualslug");
    expect(headingSlug("Payments, escrow & commission")).toBe("payments-escrow--commission");
    expect(headingSlug("snake_case stays")).toBe("snake_case-stays");
  });

  it("numbers a heading that repeats on the page", () => {
    const seen = new Map<string, number>();
    expect(headingSlug("Sources", seen)).toBe("sources");
    expect(headingSlug("Sources", seen)).toBe("sources-1");
    expect(headingSlug("Sources", seen)).toBe("sources-2");
  });
});

describe("rehypeHeadingIds", () => {
  it("gives every heading its id from its text, code spans included", () => {
    const text = (value: string) => ({ type: "text", value });
    const h2 = {
      type: "element",
      tagName: "h2",
      properties: {} as Record<string, unknown>,
      children: [text("The "), { type: "element", tagName: "code", children: [text("held")] }, text(" status")],
    };
    const again = { type: "element", tagName: "h3", children: [text("The held status")] } as {
      type: string;
      tagName: string;
      properties?: Record<string, unknown>;
      children: unknown[];
    };
    const paragraph = { type: "element", tagName: "p", properties: {} as Record<string, unknown>, children: [text("Body")] };

    rehypeHeadingIds()({ type: "root", children: [h2, paragraph, { type: "element", tagName: "div", children: [again] }] } as never);

    expect(h2.properties.id).toBe("the-held-status");
    expect(again.properties?.id).toBe("the-held-status-1");
    expect(paragraph.properties.id).toBeUndefined();
  });
});
