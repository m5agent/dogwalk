#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
NODE_BIN=${STORE_ARTWORK_NODE:-/Users/yunyu/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/bin/node}
if [ ! -x "$NODE_BIN" ]; then
  NODE_BIN=$(command -v node)
fi
cd "$ROOT"
exec "$NODE_BIN" "$ROOT/tools/store-artwork/render.mjs" "$@"
