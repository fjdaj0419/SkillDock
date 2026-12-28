#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
EXPECTED="9561244f85187e19a497e475741fa6dba0d33fb04e43c3f517718551c40c9efb"
if [[ ! -d .deps/Yams-6.1.0 ]]; then
    mkdir -p .deps
    curl -fsSL --retry 3 --retry-all-errors --connect-timeout 10 \
        -o .deps/Yams.tar.gz 'https://codeload.github.com/jpsim/Yams/tar.gz/refs/tags/6.1.0'
    if command -v shasum >/dev/null 2>&1; then
        printf '%s  .deps/Yams.tar.gz\n' "$EXPECTED" | shasum -a 256 --check
    elif command -v sha256sum >/dev/null 2>&1; then
        printf '%s  .deps/Yams.tar.gz\n' "$EXPECTED" | sha256sum --check
    else
        echo "Error: neither shasum nor sha256sum is available." >&2
        exit 1
    fi
    tar -xzf .deps/Yams.tar.gz -C .deps
fi
