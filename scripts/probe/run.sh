#!/bin/zsh
# 프로필 2개 이상의 창을 띄운 상태에서 실행한다. 페이지 제목과 URL은 출력하지 않는다.
set -euo pipefail
cd "${0:A:h}"
out=$(mktemp -t chromeprotab-probe)
trap 'rm -f "$out"' EXIT
osascript chrome-windows.applescript > "$out"
swift ax-titles.swift "$out"
