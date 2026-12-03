/**
 * FUP-317 (user-entity.md 2.3.0 section 14): a user's profile edit history on GET /admin/users/{id}, newest first,
 * 50 edits a page. FUP-420 (2.5.0): an older page is read with `profileHistoryBefore`, the time of the oldest edit
 * shown, until the server says there are no more.
 */

/** One changed field of a profile edit (`from` absent when there was none). */
export interface ProfileFieldChange {
  field: string;
  from?: string;
  to?: string;
}

/** One accepted profile edit. */
export interface ProfileEdit {
  editedAt: string;
  actor: string;
  actorRole?: string;
  changes: ProfileFieldChange[];
}

/** One page of the history: its edits, newest first, and whether older ones exist. */
export interface ProfileHistoryPage {
  edits: ProfileEdit[];
  more: boolean;
}

/** The query parameter of an older page. */
export const PROFILE_HISTORY_BEFORE = "profileHistoryBefore";

/**
 * The history page of a user detail answer, or null when the server left the history out (no audit table, a read
 * that failed, or a deleting or deleted account).
 */
export function profileHistoryPageOf(response: unknown): ProfileHistoryPage | null {
  const body = response as Record<string, unknown> | null | undefined;
  if (!body || !Array.isArray(body.profileHistory)) return null;
  return { edits: body.profileHistory as ProfileEdit[], more: body.profileHistoryMore === true };
}

/**
 * The page read before `cursor`, keeping only the edits older than it. A server that ignores the cursor (one deployed
 * before user-entity.md 2.5.0) answers the first page again: edits, none of them older. That is null, so the caller
 * reports a failed read instead of listing the same edits again or claiming the history ends there. `editedAt` and
 * the cursor are the server's own UTC round-trip strings, so string order is time order.
 */
export function olderPageOf(page: ProfileHistoryPage, cursor: string): ProfileHistoryPage | null {
  const edits = page.edits.filter((edit) => edit.editedAt < cursor);
  if (page.edits.length > 0 && edits.length === 0) return null;
  return edits.length === page.edits.length ? page : { edits, more: page.more };
}

/** The cursor of the page older than this one: the time of its oldest edit, or null when there is nothing older. */
export function olderCursorOf(page: ProfileHistoryPage | null | undefined): string | null {
  if (!page?.more) return null;
  const oldest = page.edits[page.edits.length - 1]?.editedAt;
  return typeof oldest === "string" && oldest !== "" ? oldest : null;
}
