// VitePress site for the WeredaConnect manual.
//
// The sidebar is built from the files on disk, so a new chapter only needs a
// numbered file name (NN-title.md) and a `# Title` first line.
//
// This full site holds the administrator manual, which describes fraud rules and
// security limits. Do not publish it on a public host. The admin console and the
// mobile app embed their own parts (see README.md).

import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vitepress";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

function chapters(dir) {
  return readdirSync(join(root, dir))
    .filter((f) => /^\d{2}-.+\.md$/.test(f))
    .sort()
    .map((f) => {
      const firstHeading = readFileSync(join(root, dir, f), "utf8").match(/^#\s+(.+)$/m);
      const number = f.slice(0, 2);
      return {
        text: `${number} ${firstHeading ? firstHeading[1].trim() : f}`,
        link: `/${dir}/${f.replace(/\.md$/, "")}`,
      };
    });
}

export default defineConfig({
  title: "WeredaConnect Manual",
  description: "Administrator manual, user manual and API reference for WeredaConnect.",
  lang: "en",
  cleanUrls: true,
  lastUpdated: false,
  // Parts are merged into api/openapi.yaml; endpoints.md is the readable version.
  srcExclude: ["node_modules/**", "api/parts/**", "README.md", "**/coming-later.md"],
  themeConfig: {
    nav: [
      { text: "Administrator", link: "/admin/" },
      { text: "User manual", link: "/user/" },
      { text: "API", link: "/api/" },
      { text: "Lite", link: "/lite/" },
    ],
    sidebar: {
      "/admin/": [
        { text: "Administrator manual", items: [{ text: "Contents", link: "/admin/" }, ...chapters("admin")] },
      ],
      "/user/": [{ text: "User manual", items: [{ text: "Contents", link: "/user/" }, ...chapters("user")] }],
      "/lite/": [{ text: "Lite manual", items: [{ text: "Contents", link: "/lite/" }, ...chapters("lite")] }],
      "/api/": [
        {
          text: "API reference",
          items: [
            { text: "Overview", link: "/api/" },
            { text: "Endpoint reference", link: "/api/endpoints" },
            { text: "Sync operations", link: "/api/sync-operations" },
            { text: "Swagger UI", link: "/swagger/index.html", target: "_blank" },
          ],
        },
      ],
    },
    outline: { level: [2, 3] },
    search: { provider: "local" },
  },
});
