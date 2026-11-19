#!/usr/bin/env bash
# Compatibility shim: the upload helper now lives in build/upload.sh.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build/upload.sh" "$@"
