#!/usr/bin/env bash
# Compatibility shim: the build entrypoint now lives in build/run.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/run.sh" "$@"
