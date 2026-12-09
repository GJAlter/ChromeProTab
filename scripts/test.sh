#!/bin/zsh
# Xcode 없이 Command Line Tools 만으로 Swift Testing 을 돌리기 위한 경로 지정.
set -euo pipefail
cd "${0:A:h}/.."
clt=/Library/Developer/CommandLineTools
frameworks="$clt/Library/Developer/Frameworks"
swift test \
  -Xswiftc -F -Xswiftc "$frameworks" \
  -Xswiftc -plugin-path -Xswiftc "$clt/usr/lib/swift/host/plugins/testing" \
  -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
  -Xlinker -F -Xlinker "$frameworks" \
  -Xlinker -rpath -Xlinker "$frameworks" \
  "$@"
