set -e
cd /home/user/Doubao/chats/38456799801226754/_apk
SDK=/home/user/android/sdk
BT=$SDK/build-tools/34.0.0
AJ=$SDK/platforms/android-34/android.jar
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy ALL_PROXY all_proxy || true

cp ../铁记.html assets/index.html
sed -i 's/android:versionCode="3"/android:versionCode="4"/; s/android:versionName="1.2"/android:versionName="1.3"/' AndroidManifest.xml
grep -m1 versionCode AndroidManifest.xml

rm -rf out/gen out/cls out/dex out/base.apk out/app-unsigned.apk out/app-aligned.apk
mkdir -p out/gen out/cls out/dex

$BT/aapt2 compile --dir res -o out/res.zip
$BT/aapt2 link -o out/base.apk -I $AJ --manifest AndroidManifest.xml --java out/gen --min-sdk-version 21 --target-sdk-version 34 out/res.zip

$JAVA_HOME/bin/javac -source 8 -target 8 -bootclasspath $AJ -d out/cls \
  $(find src out/gen -name '*.java') 2>&1 | grep -v "warning:" || true

$BT/d8 --min-api 21 --lib $AJ --output out/dex $(find out/cls -name '*.class')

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
            p=os.path.join(root,fn)
            z.write(p,'sp/'+fn)
            n+=1
    print('sprites packed', n)
print('pkg ok', os.path.getsize(dst))
PY

$BT/zipalign -f 4 out/app-unsigned.apk out/app-aligned.apk
$BT/apksigner sign --ks debug.jks --ks-pass pass:android --key-pass pass:android --out ../铁记.apk out/app-aligned.apk
rm -f ../铁记.apk.idsig
$BT/apksigner verify -v ../铁记.apk | head -4
$BT/aapt2 dump badging ../铁记.apk | head -3
ls -l ../铁记.apk
unzip -p ../铁记.apk assets/index.html | cmp - ../铁记.html && echo "assets 一致"
