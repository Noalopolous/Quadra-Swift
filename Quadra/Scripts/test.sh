#!/bin/zsh
# Runs the engine's unit tests.
# With full Xcode installed, `swift test` works directly. With only the Command Line Tools,
# SwiftPM builds the tests but its runner prints nothing, so this compiles a small runner instead.
set -e
cd "$(dirname "$0")/.."
if xcode-select -p | grep -q "Xcode.app"; then
  exec swift test
fi
CLT=/Library/Developer/CommandLineTools
F=$CLT/Library/Developer/Frameworks
L=$CLT/Library/Developer/usr/lib
OUT=.build/engine-tests
mkdir -p $OUT
cat Tests/CalcEngineTests/*.swift | sed 's/@testable import CalcEngine//' > $OUT/Tests.swift
cat > $OUT/main.swift <<'SWIFT'
import Testing
import Foundation
@main struct Runner { static func main() async { exit(await Testing.__swiftPMEntryPoint()) } }
SWIFT
swiftc -parse-as-library -Onone -module-name EngineTestRunner \
  -plugin-path $CLT/usr/lib/swift/host/plugins/testing \
  -F $F -L $L -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L \
  Sources/CalcEngine/*.swift $OUT/Tests.swift $OUT/main.swift -o $OUT/runner
exec $OUT/runner "$@"
