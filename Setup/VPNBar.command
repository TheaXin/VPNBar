#!/bin/bash
# VPNBar 0.5.1 · local setup, no system proxy changes.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")"
version=0.5.1
sha=f2777c289ca9eb39ec7544ec6a4156968077117ab70cfcd3b81de997ec17e642
archive=VPNBar-v$version-macOS-universal.zip
dest="$HOME/Applications"
check=0
case "${1:-}" in
  --check) check=1 ;;
  "") ;;
  *) echo "Usage: bash VPNBar.command [--check]";exit 2;;
esac
[[ $(uname -s) == Darwin && $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || { echo '需要 macOS 14 或以上版本。'; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/vpnbar.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
if [[ -f "$archive" ]]; then
 cp "$archive" "$tmp/$archive"
else
 curl -q -fsSL --proto '=https' --proto-redir '=https' --max-time 90 --max-filesize 5000000 "https://github.com/TheaXin/VPNBar/releases/download/v$version/$archive" -o "$tmp/$archive"
fi
(cd "$tmp"; printf '%s  %s\n' "$sha" "$archive" | shasum -a 256 -c -)
ditto -x -k "$tmp/$archive" "$tmp"
app="$tmp/VPNBar.app"
codesign --verify --strict "$app"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == io.github.theaxin.vpnbar ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") == "$version" ]]
echo "VPNBar v$version · 已核对安装包及临时签名。未经 Apple 公证。"
found=()
for port in 9090 9091 9097 9099;do
 if curl -q -fs --noproxy '*' --max-time 1 --max-filesize 16384 "http://127.0.0.1:$port/version" | plutil -extract version raw - >/dev/null 2>&1;then
  found+=("$port")
 fi
done
if [[ ${#found[@]} == 1 ]];then
 echo "检测到本机控制器候选端口 ${found[0]}，应用会自行验证连接。"
else
 echo '未找到唯一可读控制器。可先查看套餐，或在「代理流量」里手动连接。'
fi
if ((check)); then echo '检查完成，未安装、未写入配置。';exit 0; fi
for path in "$dest/VPNBar.app" /Applications/VPNBar.app;do
 if [[ -e "$path" || -L "$path" ]];then
  echo "已有应用 ${path}，保留原安装与设置。请在原应用中打开面板。";exit 0
 fi
done
mkdir -p "$dest"
mkdir "$dest/VPNBar.app"
ditto "$app" "$dest/VPNBar.app"
codesign --verify --strict "$dest/VPNBar.app"
echo '已安装。请在应用内添加订阅并确认重置日。控制密钥仅在应用中输入。'
echo '自动分流默认关闭。使用时请选择普通流量组，确认固定代理规则独立后再启用。'
open "$dest/VPNBar.app" --args --dashboard
