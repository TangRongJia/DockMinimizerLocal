#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache
xcrun swiftc -swift-version 6 -module-cache-path "$PWD/.build/ModuleCache" \
    Sources/Policy.swift Tests/main.swift -o .build/PolicyTests
.build/PolicyTests
