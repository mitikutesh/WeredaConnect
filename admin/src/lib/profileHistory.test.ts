import { describe, expect, it } from "vitest";

import { olderCursorOf, profileHistoryPageOf } from "./profileHistory";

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

  it("starts the next page at the oldest edit shown, only when there are more", () => {
    const page = { edits: [edit("2026-11-13T09:00:00.0000000Z"), edit("2026-11-01T09:00:00.0000000Z")], more: true };
    expect(olderCursorOf(page)).toBe("2026-11-01T09:00:00.0000000Z");
    expect(olderCursorOf({ ...page, more: false })).toBeNull();
    expect(olderCursorOf({ edits: [], more: true })).toBeNull();
    expect(olderCursorOf(null)).toBeNull();
  });
});
