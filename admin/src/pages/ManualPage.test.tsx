import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter, Route, Routes } from "react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { ManualPage } from "./ManualPage";

/* The Manual page: the chapter list and one chapter, both read from the admin API (mocked here).
 * The English strings are real. */

const api = vi.hoisted(() => ({ get: vi.fn() }));
const locale = vi.hoisted(() => ({ current: "en" as "en" | "am" | "om" }));

vi.mock("@/lib/api", () => ({ api }));

vi.mock("@/hooks/useLocale", async () => {
  const { t } = await import("@/lib/i18n");
  return {
    useLocale: () => ({
      locale: locale.current,
      setLocale: vi.fn(),
      t: (key: string) => t(key, locale.current),
    }),
  };
});

const chapters = [
  { slug: "contents", title: "Administrator manual" },
  { slug: "04-orders", title: "04 Orders" },
  { slug: "09-fraud-detection-and-review", title: "09 Fraud detection and review" },
  { slug: "api-endpoints", title: "API endpoints" },
];

const pages: Record<string, string> = {
  contents: [
    "# Administrator manual",
    "",
    "| Chapter | What it covers |",
    "|---|---|",
    "| [04 Orders](./04-orders.md) | Order statuses. |",
    "",
    "The endpoint tables are in the [API reference](../api/).",
  ].join("\n"),
  "04-orders": [
    "# 04 Orders",
    "",
    "See [the risk score](./09-fraud-detection-and-review.md#risk-score), the [deadlines](#deadlines-t1-to-t9),",
    "the [OpenAPI file](../api/openapi.yaml) and [the provider](https://example.com/docs).",
    "",
    "## Deadlines T1 to T9",
    "",
    "A buyer has `24h` to pay. <b>not html</b>",
  ].join("\n"),
  "09-fraud-detection-and-review": "# 09 Fraud detection and review\n\n## Risk score\n\nThe score.",
};

function serve() {
  api.get.mockImplementation((path: string) => {
    if (path === "/admin/manual/index") return Promise.resolve({ chapters });
    const slug = decodeURIComponent(path.replace("/admin/manual/", ""));
    const markdown = pages[slug];
    if (markdown === undefined) {
      return Promise.reject({ status: 404, code: "ADMIN_022", message: "Manual chapter not found." });
    }
    return Promise.resolve({ slug, title: chapters.find((c) => c.slug === slug)?.title ?? slug, markdown });
  });
}

function renderManual(path = "/manual") {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[path]}>
        <Routes>
          <Route path="manual" element={<ManualPage />} />
          <Route path="manual/:slug" element={<ManualPage />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  );
}

const scrollIntoView = vi.fn();

beforeEach(() => {
  api.get.mockReset();
  serve();
  locale.current = "en";
  scrollIntoView.mockReset();
  Element.prototype.scrollIntoView = scrollIntoView;
});

describe("ManualPage", () => {
  it("opens the contents page at /manual and lists every chapter", async () => {
    renderManual();

    expect(await screen.findByRole("heading", { level: 1, name: "Administrator manual" })).toBeTruthy();
    expect(api.get).toHaveBeenCalledWith("/admin/manual/index");
    expect(api.get).toHaveBeenCalledWith("/admin/manual/contents");

    const nav = screen.getByRole("navigation", { name: "Chapters" });
    const links = within(nav).getAllByRole("link");
    expect(links.map((l) => l.getAttribute("href"))).toEqual([
      "/manual/contents",
      "/manual/04-orders",
      "/manual/09-fraud-detection-and-review",
      "/manual/api-endpoints",
    ]);
    expect(within(nav).getByRole("link", { name: "Administrator manual" }).getAttribute("aria-current")).toBe("page");
    expect(within(nav).getByRole("link", { name: "04 Orders" }).getAttribute("aria-current")).toBeNull();
  });

  it("rewrites the links of a page and puts a table in a box that scrolls sideways", async () => {
    renderManual();

    const article = await screen.findByRole("article");
    const chapterLink = await within(article).findByRole("link", { name: "04 Orders" });
    expect(chapterLink.getAttribute("href")).toBe("/manual/04-orders");
    expect(within(article).getByRole("link", { name: "API reference" }).getAttribute("href")).toBe(
      "/manual/api-endpoints",
    );
    expect(within(article).getByRole("table").parentElement?.className).toContain("overflow-x-auto");
  });

  it("opens a chapter by its slug: heading ids, external links in a new tab, no dead links, no raw HTML", async () => {
    renderManual("/manual/04-orders");

    const article = await screen.findByRole("article");
    const section = await within(article).findByRole("heading", { level: 2, name: "Deadlines T1 to T9" });
    expect(section.id).toBe("deadlines-t1-to-t9");
    expect(within(article).getByRole("heading", { level: 1 }).id).toBe("04-orders");

    expect(within(article).getByRole("link", { name: "the risk score" }).getAttribute("href")).toBe(
      "/manual/09-fraud-detection-and-review#risk-score",
    );
    expect(within(article).getByRole("link", { name: "deadlines" }).getAttribute("href")).toBe(
      "/manual/04-orders#deadlines-t1-to-t9",
    );
    const external = within(article).getByRole("link", { name: "the provider" });
    expect(external.getAttribute("href")).toBe("https://example.com/docs");
    expect(external.getAttribute("target")).toBe("_blank");
    expect(external.getAttribute("rel")).toContain("noopener");

    expect(within(article).queryByRole("link", { name: "OpenAPI file" })).toBeNull();
    expect(within(article).getByText("OpenAPI file")).toBeTruthy();
    expect(article.querySelector("b")).toBeNull();
    expect(article.textContent).toContain("<b>not html</b>");

    expect(
      within(screen.getByRole("navigation", { name: "Chapters" }))
        .getByRole("link", { name: "04 Orders" })
        .getAttribute("aria-current"),
    ).toBe("page");
  });

  it("follows a link to another chapter and scrolls to its anchor", async () => {
    renderManual("/manual/04-orders");
    const user = userEvent.setup();

    await user.click(await screen.findByRole("link", { name: "the risk score" }));

    const target = await screen.findByRole("heading", { level: 2, name: "Risk score" });
    expect(target.id).toBe("risk-score");
    expect(api.get).toHaveBeenCalledWith("/admin/manual/09-fraud-detection-and-review");
    await waitFor(() => expect(scrollIntoView.mock.contexts.at(-1)).toBe(target));
  });

  it("scrolls to the anchor of the address once the chapter is on the page", async () => {
    renderManual("/manual/04-orders#deadlines-t1-to-t9");

    const section = await screen.findByRole("heading", { level: 2, name: "Deadlines T1 to T9" });
    await waitFor(() => expect(scrollIntoView.mock.contexts.at(-1)).toBe(section));
  });

  it("says so when the chapter does not exist, and offers the contents", async () => {
    renderManual("/manual/99-missing");

    const alert = await screen.findByText("There is no such chapter in the manual.");
    expect(alert.getAttribute("role")).toBe("alert");
    expect(screen.getByRole("link", { name: "Back to the contents" }).getAttribute("href")).toBe("/manual/contents");
    // The chapter list still works.
    expect(within(screen.getByRole("navigation", { name: "Chapters" })).getAllByRole("link")).toHaveLength(4);
  });

  it("shows the load failures of the list and of the chapter", async () => {
    api.get.mockRejectedValue({ status: 500, code: "ADMIN_500" });
    renderManual("/manual/04-orders");

    expect(await screen.findByText("The manual could not be loaded. Reload the page.")).toBeTruthy();
    // useManualChapter retries a non-404 failure once, after the default 1 s delay: wait past it, or the error
    // lands right at findByText's 1 s default and the test flakes.
    expect(
      await screen.findByText("This chapter could not be loaded. Reload the page.", {}, { timeout: 3000 }),
    ).toBeTruthy();
    expect(screen.queryByRole("link", { name: "Back to the contents" })).toBeNull();
  });

  it("shows Loading while the chapter is read", () => {
    api.get.mockReturnValue(new Promise(() => {}));
    renderManual();

    expect(screen.getAllByText("Loading...").length).toBe(2);
    expect(screen.getByRole("article").getAttribute("aria-busy")).toBe("true");
  });

  it("tells an Amharic or Afan Oromo admin that the manual is in English", async () => {
    locale.current = "om";
    renderManual();

    expect(await screen.findByText("Qajeelfamni kun Afaan Ingiliziitiin barreeffame.")).toBeTruthy();
    expect(screen.getByRole("heading", { level: 2, name: "Qajeelfama Bulchaa" })).toBeTruthy();
  });
});
