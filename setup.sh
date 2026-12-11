#!/usr/bin/env bash
# Prepara o projeto Gaia no Linux (rodar uma vez, na pasta do projeto).
# Requisitos (Debian/Ubuntu):
#   sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev \
#        liblzma-dev pulseaudio-utils unzip curl
set -euo pipefail
cd "$(dirname "$0")"

echo '1/4 Gerando pastas das plataformas...'
flutter create --platforms=android,windows,linux --project-name gaia_voz --org br.local.gaia .
rm -f test/widget_test.dart

echo '2/4 Baixando modelo de voz em português (~31 MB)...'
mkdir -p assets/models
MODEL=assets/models/vosk-model-small-pt-0.3.zip
[ -f "$MODEL" ] || curl -L -o "$MODEL" https://alphacephei.com/vosk/models/vosk-model-small-pt-0.3.zip

echo '3/4 Ajustando Android...'
MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q RECORD_AUDIO "$MANIFEST"; then
  sed -i 's#<application#<uses-permission android:name="android.permission.RECORD_AUDIO" />\n    <uses-permission android:name="android.permission.INTERNET" />\n    <application android:usesCleartextTraffic="true"#' "$MANIFEST"
fi
for g in android/app/build.gradle.kts android/app/build.gradle; do
  [ -f "$g" ] && sed -i -E 's/minSdk\s*=\s*flutter\.minSdkVersion/minSdk = 24/; s/minSdkVersion\s+flutter\.minSdkVersion/minSdkVersion 24/' "$g"
done
cat > android/app/proguard-rules.pro <<'EOF'
-keep class com.sun.jna.* { *; }
-keepclassmembers class * extends com.sun.jna.* { public *; }
-dontwarn java.awt.**
EOF

echo '4/4 Dependências e testes...'
flutter pub get
flutter test

echo
echo 'Pronto! Rode com:  flutter run -d linux   |   flutter build linux --release'
