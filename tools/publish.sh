#!/usr/bin/env bash
# 一键发布：同步前端 → 重写 version.json → 提交推送（推送后 Actions 会刷 jsDelivr 缓存）
# 用法： bash tools/publish.sh [源文件] [这次改了什么]
set -e
cd "$(dirname "$0")/.."

SRC="${1:-../铁记.html}"
NOTE="${2:-}"
[ -f "$SRC" ] || { echo "找不到源文件：$SRC"; exit 1; }

cp "$SRC" index.html

python3 - "$NOTE" <<'PY'
import re, json, hashlib, sys, datetime
h = open('index.html', 'rb').read()
m = re.search(rb"const APP_VER = '([0-9.]+)'", h)
if not m:
    sys.exit('index.html 里找不到 APP_VER')
ver = m.group(1).decode()
d = {
    "ver": ver,
    "size": len(h),
    "md5": hashlib.md5(h).hexdigest(),
    "at": datetime.datetime.now().astimezone().strftime('%Y-%m-%dT%H:%M:%S%z'),
    "note": sys.argv[1] if len(sys.argv) > 1 else "",
}
json.dump(d, open('version.json', 'w'), ensure_ascii=False, indent=2)
open('version.json', 'a').write('\n')
print('version.json ->', d['ver'], d['size'], 'bytes')
PY

git add index.html version.json
if git diff --cached --quiet; then
  echo "内容和上次一样，没有需要提交的改动"
  exit 0
fi
VER=$(python3 -c "import json;print(json.load(open('version.json'))['ver'])")
git commit -q -m "web: v${VER} ${NOTE}"
git push origin main
echo "已推送 v${VER}；Actions 会自动刷新 CDN 缓存"
