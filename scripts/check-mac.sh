#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
pkg="build/ParallelPDF-$(python3 -c 'import json;print(json.load(open("plugin/manifest.json"))["version"])').xpi"
for test in parallel queue format bridge; do node "tests/$test.cjs" "$pkg"; done
if test -f /Applications/Zotero.app/Contents/Resources/omni.ja; then node tests/manifest.cjs "$pkg"; fi
for job in citations:cite continuation:break typography:tall; do
  swiftc -module-cache-path build/modules "tests/${job%:*}.swift" -o build/fixture
  build/fixture "build/${job#*:}.pdf"
done
node tests/check.cjs build/break.pdf "$pkg"
for test in citations flow typography; do python3 "tests/$test.py"; done
sed '/^@main struct ParallelPDF/d' Engine.swift > build/TestEngine.swift
swiftc -module-cache-path build/modules build/TestEngine.swift Typesetting.swift Flow.swift Reading.swift Structure.swift PageLayout.swift tests/StructureChecks.swift -o build/check-structure
build/check-structure
