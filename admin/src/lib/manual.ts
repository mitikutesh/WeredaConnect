/* The administrator manual (GET /admin/manual/{slug}). The console is a public site, so the manual
 * text is never imported here: it is read from the admin API by a signed-in admin. This file holds
 * the response types and the two pure helpers the Manual page needs: where a link written in the
 * markdown goes, and the id a heading gets so an anchor can reach it. */

export interface ManualChapterSummary {
  slug: string;
  title: string;
}

/** GET /admin/manual/index */
export interface ManualChapterList {
  chapters: ManualChapterSummary[];
}

/** GET /admin/manual/{slug} */
export interface ManualChapter extends ManualChapterSummary {
  markdown: string;
}

/** The slug that answers the chapter list. */
export const MANUAL_INDEX_SLUG = "index";
/** The page shown at /manual: the manual's own contents page. */
export const MANUAL_DEFAULT_SLUG = "contents";
export const MANUAL_API_ENDPOINTS_SLUG = "api-endpoints";
export const MANUAL_API_SYNC_SLUG = "api-sync-operations";

export const manualPath = (slug: string, anchor = "") =>
  `/manual/${encodeURIComponent(slug)}${anchor ? `#${anchor}` : ""}`;

export type ManualLink =
  /** Another page of the manual, or an anchor on this one (`to` starts with `#`). */
  | { kind: "internal"; to: string }
  /** A web address: opens in a new tab. */
  | { kind: "external"; href: string }
  /** A file the console does not serve (source code, the OpenAPI file): shown as plain text. */
  | { kind: "none" };

/**
 * Where a link written in a manual page goes.
 *
 * - `#anchor` stays on the page.
 * - `./NN-name.md#anchor` and `NN-name.md` open `/manual/NN-name` (with the anchor); `index.md`
 *   of the admin folder is the contents page.
 * - `../api/`, `../api/endpoints.md` and, from an API page, `./endpoints.md` open the endpoint
 *   tables; `sync-operations.md` in either form opens the sync operations.
 * - `http(s)://` and `mailto:` are external.
 * - Anything else points outside the manual and is not a link here.
 */
export function resolveManualLink(href: string | undefined, currentSlug: string): ManualLink {
  const raw = (href ?? "").trim();
  if (!raw) return { kind: "none" };
  if (/^(https?:)?\/\//i.test(raw) || /^mailto:/i.test(raw)) return { kind: "external", href: raw };
  if (/^[a-z][a-z0-9+.-]*:/i.test(raw)) return { kind: "none" };

  const hashAt = raw.indexOf("#");
  const path = hashAt === -1 ? raw : raw.slice(0, hashAt);
  const anchor = hashAt === -1 ? "" : raw.slice(hashAt + 1);
  if (!path) return anchor ? { kind: "internal", to: `#${anchor}` } : { kind: "none" };

  const fromApiPage = currentSlug === MANUAL_API_ENDPOINTS_SLUG || currentSlug === MANUAL_API_SYNC_SLUG;
  const api = path.match(/^(?:\.\/)?\.\.\/api\/(.*)$/);
  const admin = path.match(/^(?:\.\/)?\.\.\/admin\/(.*)$/);
  const local = path.match(/^(?:\.\/)?([^/]*)$/);

  let folder: "admin" | "api";
  let file: string;
  if (api) {
    folder = "api";
    file = api[1];
  } else if (admin) {
    folder = "admin";
    file = admin[1];
  } else if (local) {
    folder = fromApiPage ? "api" : "admin";
    file = local[1];
  } else {
    return { kind: "none" };
  }

  const slug = folder === "api" ? apiSlug(file) : adminSlug(file);
  return slug ? { kind: "internal", to: manualPath(slug, anchor) } : { kind: "none" };
}

function apiSlug(file: string): string | null {
  if (file === "" || file === "index.md" || file === "endpoints.md") return MANUAL_API_ENDPOINTS_SLUG;
  if (file === "sync-operations.md") return MANUAL_API_SYNC_SLUG;
  return null;
}

function adminSlug(file: string): string | null {
  if (file === "" || file === "index.md") return MANUAL_DEFAULT_SLUG;
  const chapter = file.match(/^(\d{2}-[^/]+)\.md$/);
  return chapter ? chapter[1] : null;
}

/**
 * The id GitHub gives a heading: lower case, punctuation dropped, each space a hyphen.
 * `seen` counts the ids already used on the page, so a repeated heading gets `-1`, `-2`.
 */
export function headingSlug(text: string, seen?: Map<string, number>): string {
  const base = text
    .trim()
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}\p{Pc}\s-]/gu, "")
    .replace(/\s/g, "-");
  if (!seen) return base;
  const count = seen.get(base) ?? 0;
  seen.set(base, count + 1);
  return count === 0 ? base : `${base}-${count}`;
}

/** As much of the rendered tree (hast) as the heading ids need. */
interface TreeNode {
  type: string;
  tagName?: string;
  value?: string;
  properties?: Record<string, unknown>;
  children?: TreeNode[];
}

const textOf = (node: TreeNode): string =>
  node.type === "text" ? (node.value ?? "") : (node.children ?? []).map(textOf).join("");

/** A rehype plugin: every heading gets its GitHub-style id, so `#anchor` links can reach it. */
export function rehypeHeadingIds() {
  return (tree: TreeNode) => {
    const seen = new Map<string, number>();
    const visit = (node: TreeNode) => {
      if (node.type === "element" && /^h[1-6]$/.test(node.tagName ?? "")) {
        const id = headingSlug(textOf(node), seen);
        if (id) node.properties = { ...node.properties, id };
      }
      (node.children ?? []).forEach(visit);
    };
    visit(tree);
  };
}
