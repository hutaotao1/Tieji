#!/usr/bin/env bash
# 打包 APK：本地和 GitHub Actions 都能跑
# 用法： bash tools/build.sh
# 依赖：JDK17、Android SDK（build-tools 34.0.0 + platform android-34）
set -e
cd "$(dirname "$0")/.."
ROOT=$(pwd)

SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-/home/user/android/sdk}}"
BT="$SDK/build-tools/34.0.0"
AJ="$SDK/platforms/android-34/android.jar"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
KS="${KEYSTORE_PATH:-$ROOT/app/debug.jks}"
KSP="${KEYSTORE_PASS:-android}"
KP="${KEY_PASS:-android}"

[ -x "$BT/aapt2" ] || { echo "找不到 build-tools 34：$BT"; exit 1; }
[ -f "$AJ" ] || { echo "找不到 android.jar：$AJ"; exit 1; }
[ -f "$KS" ] || { echo "找不到签名文件：$KS"; exit 1; }

cd "$ROOT/app"
P=$ROOT/app

# 精灵图（动作缩略图）压缩存档，第一次构建时解出来
if [ ! -d "$P/assets/sp" ]; then
  [ -f "$P/assets-sp.zip" ] || { echo "缺少 assets-sp.zip"; exit 1; }
  mkdir -p "$P/assets"
  unzip -q -o "$P/assets-sp.zip" -d "$P/assets"
  echo "已解压精灵图：$(ls "$P/assets/sp" | wc -l) 个"
fi

cp "$ROOT/index.html" "$P/assets/index.html"

rm -rf out/gen out/cls out/dex out/base.apk out/app-unsigned.apk out/app-aligned.apk
mkdir -p out/gen out/cls out/dex "$ROOT/dist"

"$BT/aapt2" compile --dir res -o out/res.zip
"$BT/aapt2" link -o out/base.apk -I "$AJ" --manifest AndroidManifest.xml \
  --java out/gen --min-sdk-version 21 --target-sdk-version 34 out/res.zip

"$JAVA_HOME/bin/javac" -source 8 -target 8 -bootclasspath "$AJ" -d out/cls \
  $(find src out/gen -name '*.java') 2>&1 | grep -v "warning:" || true

"$BT/d8" --min-api 21 --lib "$AJ" --output out/dex $(find out/cls -name '*.class')

python3 - <<'PY'
import zipfile, shutil, os
src='out/base.apk'; dst='out/app-unsigned.apk'
shutil.copy(src,dst)
with zipfile.ZipFile(dst,'a',zipfile.ZIP_DEFLATED) as z:
    z.write('assets/index.html','assets/index.html')
    z.write('out/dex/classes.dex','classes.dex')
    n=0
    for root,_,files in os.walk('assets/sp'):
        for fn in files:
            z.write(os.path.join(root,fn),'sp/'+fn); n+=1
    print('sprites packed', n)
print('pkg ok', os.path.getsize(dst))
PY

"$BT/zipalign" -f 4 out/app-unsigned.apk out/app-aligned.apk
"$BT/apksigner" sign --ks "$KS" --ks-pass "pass:$KSP" --key-pass "pass:$KP" \
  --out "$ROOT/dist/tieji.apk" out/app-aligned.apk
rm -f "$ROOT/dist/tieji.apk.idsig"

"$BT/apksigner" verify -v "$ROOT/dist/tieji.apk" | head -4
"$BT/aapt2" dump badging "$ROOT/dist/tieji.apk" | head -1
ls -l "$ROOT/dist/tieji.apk"
unzip -p "$ROOT/dist/tieji.apk" assets/index.html | cmp - "$ROOT/index.html" && echo "assets 一致"
