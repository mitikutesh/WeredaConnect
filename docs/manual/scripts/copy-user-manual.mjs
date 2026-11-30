// Copies the user manual's numbered chapters (user/NN-*.md) into the mobile
// app's bundled help assets (mobile/assets/help/en/), so farmers, truckers
// and buyers can read them offline from Profile > Help. A copy whose source
// chapter is gone is deleted. user/index.md and user/coming-later.md are
// pages of the manual site, not chapters, and are never copied.
//
// Run from docs/manual: npm run build:user-manual
// The mobile test test/features/help/help_assets_drift_test.dart fails when
// the copies and the chapters differ, so run this after editing a chapter.

import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readdirSync,
  rmSync,
} from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const manualRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const source = join(manualRoot, "user");
const target = join(manualRoot, "..", "..", "mobile", "assets", "help", "en");

// The same rule as the mobile drift test: two digits, a dash, a name.
const chapterName = /^\d{2}-.+\.md$/;

const chapters = existsSync(source)
  ? readdirSync(source)
      .filter((name) => chapterName.test(name))
      .sort()
  : [];

mkdirSync(target, { recursive: true });

const stale = readdirSync(target).filter(
  (name) => name.endsWith(".md") && !chapters.includes(name),
);
for (const name of stale) {
  rmSync(join(target, name));
}
for (const name of chapters) {
  copyFileSync(join(source, name), join(target, name));
}

const where = relative(process.cwd(), target) || target;
console.log(
  `Copied ${chapters.length} chapter(s) to ${where}, removed ${stale.length} stale copy(ies).`,
);
