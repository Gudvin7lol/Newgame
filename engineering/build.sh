set -eu
B=$(find "$ANDROID_HOME/build-tools" -name aapt2 | sort -V | tail -1 | xargs dirname)
A=$(find "$ANDROID_HOME/platforms" -name android.jar | sort -V | tail -1)
mkdir -p out
javac --release 8 -classpath "$A" -d out Main.java
"$B/d8" --min-api 26 --lib "$A" --output . out/ru/zamer/engineering/lab/*.class
"$B/aapt2" link -I "$A" --manifest AndroidManifest.xml -A assets -o tmp.apk
zip -q tmp.apk classes.dex
"$B/zipalign" -f 4 tmp.apk aligned.apk
keytool -genkeypair -keystore lab.jks -alias lab -keyalg RSA -keysize 2048 -validity 3650 -storepass android -keypass android -dname CN=ZamerLab
F=Zamer-Engineering-Lab-P27.apk
"$B/apksigner" sign --ks lab.jks --ks-pass pass:android --out "$F" aligned.apk
"$B/apksigner" verify --verbose "$F"
unzip -t "$F" assets/index.html assets/lab.js
sha256sum "$F" > "$F.sha256"
