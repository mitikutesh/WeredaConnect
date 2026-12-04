import { describe, expect, it } from "vitest";

import { olderCursorOf, olderPageOf, profileHistoryPageOf } from "./profileHistory";

/* FUP-420 (user-entity.md 2.5.0): which page of a user detail answer is the history, and where the next one starts. */
describe("profile history pages", () => {
  const edit = (editedAt: string) => ({ editedAt, actor: "user-1", changes: [] });

  it("reads the page and whether older edits exist", () => {
    expect(profileHistoryPageOf({ profileHistory: [edit("2026-11-13T09:00:00.0000000Z")], profileHistoryMore: true })).toEqual({
      edits: [edit("2026-11-13T09:00:00.0000000Z")],
      more: true,
    });
    expect(profileHistoryPageOf({ profileHistory: [] })).toEqual({ edits: [], more: false });
  });

  it("has no page when the server left the history out", () => {
    expect(profileHistoryPageOf({ user: {} })).toBeNull();
    expect(profileHistoryPageOf({ user: {}, profileHistoryHidden: true })).toBeNull();
    expect(profileHistoryPageOf(undefined)).toBeNull();
  });

  it("keeps only the edits older than the cursor, and takes a page with none older as a server that ignored it", () => {
    const cursor = "2026-11-13T09:00:00.0000000Z";
    const older = { edits: [edit("2026-11-12T09:00:00.0000000Z"), edit("2026-11-11T09:00:00.0000000Z")], more: true };
    expect(olderPageOf(older, cursor)).toEqual(older);
    // An empty older page is the first edit reached, not a server that ignored the cursor.
    expect(olderPageOf({ edits: [], more: false }, cursor)).toEqual({ edits: [], more: false });
    // A server deployed before 2.5.0 answers the first page again: the same edits, none older.
    const firstAgain = { edits: [edit("2026-11-20T09:00:00.0000000Z"), edit(cursor)], more: true };
    expect(olderPageOf(firstAgain, cursor)).toBeNull();
    // An edit at or after the cursor is never listed twice.
    expect(olderPageOf({ edits: [edit(cursor), edit("2026-11-12T09:00:00.0000000Z")], more: false }, cursor)).toEqual({
      edits: [edit("2026-11-12T09:00:00.0000000Z")],
      more: false,
    });
  });

  it("starts the next page at the oldest edit shown, only when there are more", () => {
    const page = { edits: [edit("2026-11-13T09:00:00.0000000Z"), edit("2026-11-01T09:00:00.0000000Z")], more: true };
    expect(olderCursorOf(page)).toBe("2026-11-01T09:00:00.0000000Z");
    expect(olderCursorOf({ ...page, more: false })).toBeNull();
    expect(olderCursorOf({ edits: [], more: true })).toBeNull();
    expect(olderCursorOf(null)).toBeNull();
  });
});
