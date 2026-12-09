#!/bin/zsh
# 릴리스 빌드 → .app 번들 조립 → 서명. --install 을 주면 ~/Applications 에 설치하고 실행한다.
# 서명 인증서: CODESIGN_IDENTITY 환경변수, 없으면 "ChromeProTab Local Signing", 그것도 없으면 ad-hoc.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release
app="build/ChromeProTab.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp .build/release/ChromeProTab "$app/Contents/MacOS/ChromeProTab"
cp scripts/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns" # 아이콘을 바꾸려면 swift scripts/make-icon.swift

identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]] && security find-identity -v -p codesigning | grep -q '"ChromeProTab Local Signing"'; then
  identity="ChromeProTab Local Signing"
fi
if [[ -n "$identity" ]]; then
  codesign --force --sign "$identity" "$app"
  echo "signed: $identity"
else
  codesign --force --sign - "$app"
  echo "signed: ad-hoc (다시 빌드하면 자동화·손쉬운 사용 권한을 다시 허용해야 한다)"
fi

if [[ "${1:-}" == "--install" ]]; then
  target="$HOME/Applications/ChromeProTab.app"
  pkill -x ChromeProTab || true
  mkdir -p "$HOME/Applications"
  rm -rf "$target"
  cp -R "$app" "$target"
  # 빌드 폴더의 사본이 기본 브라우저 목록에 함께 나오지 않도록 등록을 지운다
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/$app" 2>/dev/null || true
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$target" 2>/dev/null || true
  open "$target"
  echo "installed and launched: $target"
else
  echo "built: $app"
fi
