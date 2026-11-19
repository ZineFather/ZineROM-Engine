#!/usr/bin/env bash
# Compatibility shim: the release entrypoint now lives in build/release.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/release.sh" "$@"
