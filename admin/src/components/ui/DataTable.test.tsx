import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { LocaleProvider } from "@/hooks/LocaleProvider";
import { DataTable } from "./DataTable";

const rows = [{ name: "First" }, { name: "Second" }];

function renderTable(onRowClick?: (row: { name: string }) => void) {
  const inner = vi.fn();
  render(
    <LocaleProvider>
      <DataTable
        columns={[
          { key: "name", header: "Name" },
          {
            key: "action",
            header: "Action",
            render: () => <button onClick={inner}>Copy</button>,
          },
        ]}
        data={rows}
        onRowClick={onRowClick}
      />
    </LocaleProvider>,
  );
  return within(screen.getByRole("table")).getAllByRole("row").slice(1);
}

describe("DataTable keyboard access", () => {
  it("opens a focused row with Enter", async () => {
    const onRowClick = vi.fn();
    const [, second] = renderTable(onRowClick);
    second.focus();
    expect(document.activeElement).toBe(second);
    await userEvent.keyboard("{Enter}");
    expect(onRowClick).toHaveBeenCalledExactlyOnceWith(rows[1]);
  });

  it("leaves other keys alone", async () => {
    const onRowClick = vi.fn();
    const [first] = renderTable(onRowClick);
    first.focus();
    await userEvent.keyboard("a");
    expect(onRowClick).not.toHaveBeenCalled();
  });

  it("keeps rows without an action out of the tab order", () => {
    const [first] = renderTable();
    expect(first.hasAttribute("tabindex")).toBe(false);
  });
});
