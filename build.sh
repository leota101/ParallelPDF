#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/modules
swiftc -O -target arm64-apple-macosx13.0 -module-cache-path build/modules \
  Engine.swift Typesetting.swift Flow.swift Reading.swift Structure.swift PageLayout.swift -o build/ParallelPDF
codesign -f -s - build/ParallelPDF
codesign --verify --strict build/ParallelPDF
python3 scripts/build.py --target universal "$@"
