#!/bin/bash
# Builds the two web bundles the Lite simulation drives (WC-281):
#   mobile/build/web-lite   the Lite app (LITE=true)
#   mobile/build/web-full   the same code without the define (journey 14)
# Both point at http://localhost:8787, an origin that only exists inside the
# tests: helpers/lite-fake-api.ts answers it in the browser, nothing listens.
#
# FLUTTER picks the SDK (default: the one on PATH). CI uses Flutter 3.47.9.
set -euo pipefail
FLUTTER="${FLUTTER:-flutter}"
cd "$(dirname "$0")/../../mobile"
"$FLUTTER" pub get
DEFINES=(
  --dart-define=ENVIRONMENT=dev
  --dart-define=API_BASE_URL=http://localhost:8787
  --dart-define=COGNITO_USER_POOL_ID=local_fake
  --dart-define=COGNITO_CLIENT_ID=localfakeclient
  --dart-define=COGNITO_REGION=eu-north-1
)
COMMON=(--release --no-tree-shake-icons --no-web-resources-cdn --target lib/main_web.dart)
"$FLUTTER" build web "${COMMON[@]}" "${DEFINES[@]}" --dart-define=LITE=true -o build/web-lite
"$FLUTTER" build web "${COMMON[@]}" "${DEFINES[@]}" -o build/web-full
echo "Built mobile/build/web-lite and mobile/build/web-full"
