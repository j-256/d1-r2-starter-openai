#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ "${SITES_ENV_READY:-}" != "1" ]]; then
  exec "${script_dir}/sites-env.sh" -- "$0" "$@"
fi

command -v timeout || {
  echo "build-verified.sh requires GNU timeout." >&2
  exit 69
}

vinext="${SITES_PROJECT_ROOT}/node_modules/.bin/vinext"
if [[ ! -x "${vinext}" ]]; then
  echo "vinext is unavailable. Run npm run install:ci and wait for it to finish before building." >&2
  exit 69
fi

# Clear the prior Sites entry and assets without touching generated templates
node --input-type=module - "${SITES_PROJECT_ROOT}" <<'NODE'
import { rm } from "node:fs/promises";
import { join } from "node:path";
for (const directory of ["server", "client"]) {
  await rm(join(process.argv[2], "dist", directory), { recursive: true, force: true });
}
NODE

echo "Running bounded vinext build..."
timeout \
  --signal=TERM \
  --kill-after="${SITES_BUILD_KILL_AFTER:-10s}" \
  "${SITES_BUILD_TIMEOUT:-3m}" \
  "${vinext}" build

# Cloudflare Vite v2 emits separate bundle and asset trees outside the Sites artifact
# Keep the build metadata vinext writes directly to dist/server
node --input-type=module - "${SITES_PROJECT_ROOT}" <<'NODE'
import { cp } from "node:fs/promises";
import { join } from "node:path";
const root = process.argv[2];
const worker = join(root, ".cloudflare/output/v1/workers/default");
for (const [source, target] of [["bundle", "server"], ["assets", "client"]]) {
  await cp(join(worker, source), join(root, "dist", target), { recursive: true });
}
NODE

"${script_dir}/validate-artifact.sh"
