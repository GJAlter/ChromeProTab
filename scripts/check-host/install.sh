#!/bin/zsh
# 검사용 네이티브 메시징 호스트 매니페스트를 설치한다. 제거: install.sh --uninstall
set -euo pipefail
dir="${0:A:h}"
name="local.chromeprotab.check"
target="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/$name.json"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -f "$target"
  echo "removed: $target"
  exit 0
fi

chmod 755 "$dir/host.py"
cat > "$target" <<EOF
{
  "name": "$name",
  "description": "ChromeProTab check host",
  "path": "$dir/host.py",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://pcabhefllchadbcpaehdmgkjfnbpalgl/"]
}
EOF
chmod 644 "$target"
echo "installed: $target"
