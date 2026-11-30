// Copies Swagger UI and the merged OpenAPI file into public/swagger so the site
// serves an offline Swagger page (no CDN). Run after build:api.

import { copyFileSync, mkdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(root, "public", "swagger");
const swaggerDir = dirname(createRequire(import.meta.url).resolve("swagger-ui-dist/package.json"));

mkdirSync(out, { recursive: true });
for (const file of ["swagger-ui.css", "swagger-ui-bundle.js"]) {
  copyFileSync(join(swaggerDir, file), join(out, file));
}
copyFileSync(join(root, "api", "openapi.yaml"), join(out, "openapi.yaml"));

writeFileSync(
  join(out, "index.html"),
  `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>WeredaConnect API</title>
  <link rel="stylesheet" href="./swagger-ui.css">
  <style>body { margin: 0; background: #fff; }</style>
</head>
<body>
  <div id="swagger"></div>
  <script src="./swagger-ui-bundle.js"></script>
  <script>
    window.ui = SwaggerUIBundle({
      url: "./openapi.yaml",
      dom_id: "#swagger",
      deepLinking: true,
      docExpansion: "none",
      defaultModelsExpandDepth: 0,
      tryItOutEnabled: false,
    });
  </script>
</body>
</html>
`,
);
console.log(`Swagger UI written to ${out}`);
