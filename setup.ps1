# Prepara o projeto Gaia no Windows (rodar uma vez, na pasta do projeto).
# Requisitos: Flutter SDK no PATH; para Android, Android Studio/SDK.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host '1/4 Gerando pastas das plataformas (android, windows, linux)...'
flutter create --platforms=android,windows,linux --project-name gaia_voz --org br.local.gaia .
if (Test-Path test\widget_test.dart) { Remove-Item test\widget_test.dart }

Write-Host '2/4 Baixando modelo de voz em portugues (Vosk small pt, ~31 MB)...'
New-Item -ItemType Directory -Force assets\models | Out-Null
$model = 'assets\models\vosk-model-small-pt-0.3.zip'
if (-not (Test-Path $model)) {
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest 'https://alphacephei.com/vosk/models/vosk-model-small-pt-0.3.zip' -OutFile $model
}

Write-Host '3/4 Ajustando Android (microfone, HTTP local, minSdk, proguard)...'
$manifest = 'android\app\src\main\AndroidManifest.xml'
$m = Get-Content $manifest -Raw
if ($m -notmatch 'RECORD_AUDIO') {
  $m = $m -replace '<application', "<uses-permission android:name=`"android.permission.RECORD_AUDIO`" />`r`n    <uses-permission android:name=`"android.permission.INTERNET`" />`r`n    <application android:usesCleartextTraffic=`"true`""
  Set-Content $manifest $m -Encoding utf8
}
foreach ($g in 'android\app\build.gradle.kts', 'android\app\build.gradle') {
  if (Test-Path $g) {
    (Get-Content $g -Raw) -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24' `
                          -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24' |
      Set-Content $g -Encoding utf8
  }
}
@'
-keep class com.sun.jna.* { *; }
-keepclassmembers class * extends com.sun.jna.* { public *; }
-dontwarn java.awt.**
'@ | Set-Content android\app\proguard-rules.pro -Encoding utf8

Write-Host 'Baixando nuget.exe (plugins Windows de voz/permissao precisam dele)...'
New-Item -ItemType Directory -Force tools | Out-Null
if (-not (Test-Path tools\nuget.exe)) {
  Invoke-WebRequest 'https://dist.nuget.org/win-x86-commandline/latest/nuget.exe' -OutFile tools\nuget.exe
}
$env:PATH = "$PSScriptRoot\tools;$env:PATH"

Write-Host '4/4 Baixando dependencias e rodando testes...'
flutter pub get
flutter test

Write-Host ''
Write-Host 'Pronto! Neste terminal (o PATH ja inclui tools\nuget.exe) rode:'
Write-Host '  flutter build windows --release   |   flutter build apk --release --split-per-abi'
Write-Host 'Em outro terminal, antes do build do Windows:  $env:PATH = "<projeto>\tools;$env:PATH"'
