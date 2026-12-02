#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

developer_dir="${DEVELOPER_DIR:-$(xcode-select -p)}"
macro="$developer_dir/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$macro" ]]; then
    # Some standalone Command Line Tools releases don't discover their Testing macro.
    swift test --disable-xctest -Xswiftc -load-plugin-library -Xswiftc "$macro" "$@"
else
    swift test "$@"
fi
